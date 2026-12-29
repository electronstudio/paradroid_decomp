#!/usr/bin/env bash
# Reproducible export, assemble, golden-payload, roundtrip and packaging checks for Paradroid.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PROJECT="paradroid_unpacked.regen2000proj"
ASM="build/paradroid.asm"
PRG="build/paradroid.prg"
GOLDEN="reference/paradroid_golden_0801_B301.bin"
LOADER_ASM="loader/game_loader.asm"
BOOT_ASM="loader/boot_loader.asm"
LOADER_BIN="build/paradroid_loader_c000.bin"
BOOT_PRG="build/paradroid_boot.prg"
D64="build/paradroid_unpacked.d64"
OUTPUT_DIR="output"
KRILL_DIR="third_party/krill-loader"
KRILL_CFG="$ROOT/loader/krill"
KRILL_INSTALL_BIN="build/krill_install_c64.bin"
KRILL_RESIDENT_BIN="build/krill_resident_c64.bin"
CC1541_SRC="third_party/cc1541/cc1541.c"
CC1541_BIN="build/cc1541"

export_asm() {
  mkdir -p build
  rm -f build/paradroid_*.bin
  regenerator2000 --headless --assembler 64tass --export-asm "$ASM" "$PROJECT"
}

assemble() {
  if [[ ! -f "$ASM" ]]; then
    export_asm
  fi
  64tass -C -o "$PRG" "$ASM"
}

check_payload() {
  cmp <(tail -c +3 "$PRG") "$GOLDEN"
  echo "OK: $PRG payload matches $GOLDEN byte-for-byte"
}

build_krill_loader() {
  local log="build/krill_build.log"
  rm -rf "$KRILL_DIR/loader/build"
  if ! make -C "$KRILL_DIR/loader/src" \
      EXTCONFIGPATH="$KRILL_CFG" PLATFORM=c64 \
      INSTALL=c060 RESIDENT=ccf7 ZP=e0 prg >"$log" 2>&1; then
    cat "$log"
    rm -f "$log"
    return 1
  fi
  rm -f "$log"
  # Output PRGs have a 2-byte load-address header; 64tass embeds them at
  # their configured runtime addresses ($C060 install, $CCF7 resident).
  tail -c +3 "$KRILL_DIR/loader/build/install-c64.prg" > "$KRILL_INSTALL_BIN"
  tail -c +3 "$KRILL_DIR/loader/build/loader-c64.prg" > "$KRILL_RESIDENT_BIN"
  rm -rf "$KRILL_DIR/loader/build"
  echo "OK: built Krill loader binaries ($KRILL_INSTALL_BIN, $KRILL_RESIDENT_BIN)"
}

build_cc1541() {
  if [[ ! -x "$CC1541_BIN" || "$CC1541_SRC" -nt "$CC1541_BIN" ]]; then
    "${CC:-cc}" -std=c99 -O2 -o "$CC1541_BIN" "$CC1541_SRC"
  fi
}

package_d64() {
  if [[ ! -f "$PRG" ]]; then
    assemble
  fi
  build_krill_loader
  64tass -C -b -o "$LOADER_BIN" "$LOADER_ASM"
  64tass -C -o "$BOOT_PRG" "$BOOT_ASM"
  build_cc1541
  rm -f "$D64"
  # cc1541 writes standard PETSCII uppercase directory names and an optimised
  # Krill layout: PARADROID on track 18 (stock KERNAL boot), GAME starting on
  # track 19 using interleave 3 (Krill raw loader's fastest tested interleave).
  local log="build/cc1541.log"
  if ! "$CC1541_BIN" -q -M 16 -n "paradroid unpk" -i 01 \
      -t -u 2 -S 3 \
      -r 18 -f "paradroid" -s 10 -w "$BOOT_PRG" \
      -r 19 -f "game" -s 3 -w "$PRG" \
      "$D64" >"$log" 2>&1; then
    cat "$log"
    rm -f "$log"
    return 1
  fi
  rm -f "$log"
  echo "OK: built $LOADER_BIN, $BOOT_PRG, $D64 (Krill fastloader)"
}

verify_roundtrip() {
  regenerator2000 --verify "$PROJECT"
}

lint_project() {
  python3 tools/lint_project.py
}

output_bundle() {
  if [[ ! -f "$ASM" ]]; then
    export_asm
  fi
  if [[ ! -f "$D64" ]]; then
    package_d64
  fi
  mkdir -p "$OUTPUT_DIR"
  cp -f "$ASM" "$OUTPUT_DIR/paradroid.asm"
  cp -f "$D64" "$OUTPUT_DIR/paradroid.d64"
  regenerator2000 --headless --assembler 64tass \
    --export-html "$OUTPUT_DIR/paradroid.html" "$PROJECT"
  echo "OK: built $OUTPUT_DIR/paradroid.asm, $OUTPUT_DIR/paradroid.d64, $OUTPUT_DIR/paradroid.html"
}

clean_build() {
  rm -f "$ASM" "$PRG" build/paradroid_*.bin build/paradroid_boot.prg \
    build/paradroid_loader_c000.bin build/paradroid_unpacked.d64 \
    "$KRILL_INSTALL_BIN" "$KRILL_RESIDENT_BIN" build/krill_build.log \
    "$CC1541_BIN" build/cc1541.log
  rm -f "$OUTPUT_DIR"/paradroid*.html "$OUTPUT_DIR/paradroid.asm" \
    "$OUTPUT_DIR/paradroid.d64"
  rmdir "$OUTPUT_DIR" 2>/dev/null || true
  rm -rf "$KRILL_DIR/loader/build"
}

case "${1:-check}" in
  export)   export_asm ;;
  assemble) assemble ;;
  golden)   check_payload ;;
  package)  package_d64 ;;
  verify)   verify_roundtrip ;;
  lint)     lint_project ;;
  output)   output_bundle ;;
  clean)    clean_build ;;
  check)
    export_asm
    assemble
    check_payload
    package_d64
    verify_roundtrip
    lint_project
    output_bundle
    ;;
  all)
    export_asm
    assemble
    check_payload
    package_d64
    verify_roundtrip
    lint_project
    output_bundle
    ;;
  *)
    echo "Usage: $0 [check|export|assemble|golden|package|verify|lint|output|clean]" >&2
    exit 2
    ;;
esac
