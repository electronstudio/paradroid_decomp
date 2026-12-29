#!/usr/bin/env bash
# Reproducible export, assemble, golden-payload and roundtrip checks for Paradroid.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PROJECT="bin/paradroid_unpacked.regen2000proj"
ASM="build/paradroid.asm"
PRG="build/paradroid.prg"
GOLDEN="reference/paradroid_golden_0801_B301.bin"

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

verify_roundtrip() {
  regenerator2000 --verify "$PROJECT"
}

lint_project() {
  python3 tools/lint_project.py
}

clean_build() {
  rm -f "$ASM" "$PRG" build/paradroid_*.bin
}

case "${1:-check}" in
  export)   export_asm ;;
  assemble) assemble ;;
  golden)   check_payload ;;
  verify)   verify_roundtrip ;;
  lint)     lint_project ;;
  clean)    clean_build ;;
  check)
    export_asm
    assemble
    check_payload
    verify_roundtrip
    lint_project
    ;;
  all)
    export_asm
    assemble
    check_payload
    verify_roundtrip
    lint_project
    ;;
  *)
    echo "Usage: $0 [check|export|assemble|golden|verify|lint|clean]" >&2
    exit 2
    ;;
esac
