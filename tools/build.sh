#!/usr/bin/env bash
# Reproducible export, assemble, golden-payload, roundtrip and packaging checks for Paradroid.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PROJECT="bin/paradroid_unpacked.regen2000proj"
ASM="build/paradroid.asm"
PRG="build/paradroid.prg"
GOLDEN="reference/paradroid_golden_0801_B301.bin"
LOADER_ASM="loader/game_loader.asm"
BOOT_ASM="loader/boot_loader.asm"
LOADER_BIN="build/paradroid_loader_c000.bin"
BOOT_PRG="build/paradroid_boot.prg"
D64="build/paradroid_unpacked.d64"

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

package_d64() {
  if [[ ! -f "$PRG" ]]; then
    assemble
  fi
  64tass -C -b -o "$LOADER_BIN" "$LOADER_ASM"
  64tass -C -o "$BOOT_PRG" "$BOOT_ASM"
  rm -f "$D64"
  # c1541 maps lowercase command-line names to standard PETSCII uppercase
  # directory names ($41-$5A); uppercase input becomes shifted PETSCII and
  # would not match KERNAL filenames like LOAD"GAME",8,1.
  c1541 -format "paradroid unpk,01" d64 "$D64" \
    -attach "$D64" \
    -write "$BOOT_PRG" paradroid \
    -write "$PRG" game >/dev/null
  echo "OK: built $LOADER_BIN, $BOOT_PRG, $D64"
}

verify_roundtrip() {
  regenerator2000 --verify "$PROJECT"
}

lint_project() {
  python3 tools/lint_project.py
}

clean_build() {
  rm -f "$ASM" "$PRG" build/paradroid_*.bin build/paradroid_boot.prg \
    build/paradroid_loader_c000.bin build/paradroid_unpacked.d64
}

case "${1:-check}" in
  export)   export_asm ;;
  assemble) assemble ;;
  golden)   check_payload ;;
  package)  package_d64 ;;
  verify)   verify_roundtrip ;;
  lint)     lint_project ;;
  clean)    clean_build ;;
  check)
    export_asm
    assemble
    check_payload
    package_d64
    verify_roundtrip
    lint_project
    ;;
  all)
    export_asm
    assemble
    check_payload
    package_d64
    verify_roundtrip
    lint_project
    ;;
  *)
    echo "Usage: $0 [check|export|assemble|golden|package|verify|lint|clean]" >&2
    exit 2
    ;;
esac
