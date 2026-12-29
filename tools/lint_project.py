#!/usr/bin/env python3
"""Offline integrity/readability checks for the Paradroid R2000 project and build."""
from __future__ import annotations

import base64
import collections
import gzip
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

PACKED_PROJECT = ROOT / "bin" / "paradroid.regen2000proj"
UNPACKED_PROJECT = ROOT / "bin" / "paradroid_unpacked.regen2000proj"
GOLDEN = ROOT / "reference" / "paradroid_golden_0801_B301.bin"
BUILD_ASM = ROOT / "build" / "paradroid.asm"
BUILD_PRG = ROOT / "build" / "paradroid.prg"
LOADER_ASM = ROOT / "loader" / "game_loader.asm"
BOOT_ASM = ROOT / "loader" / "boot_loader.asm"
BUILD_LOADER_BIN = ROOT / "build" / "paradroid_loader_c000.bin"
BUILD_BOOT_PRG = ROOT / "build" / "paradroid_boot.prg"
BUILD_D64 = ROOT / "build" / "paradroid_unpacked.d64"
BUILD_KRILL_INSTALL = ROOT / "build" / "krill_install_c64.bin"
BUILD_KRILL_RESIDENT = ROOT / "build" / "krill_resident_c64.bin"
KRILL_CFG = ROOT / "loader" / "krill" / "loaderconfig.inc"
KRILL_LICENSE = ROOT / "third_party" / "krill-loader" / "README"
KRILL_SOURCE_NOTE = ROOT / "third_party" / "krill-loader" / "SOURCE.md"
CC1541_SRC = ROOT / "third_party" / "cc1541" / "cc1541.c"
CC1541_LICENSE = ROOT / "third_party" / "cc1541" / "LICENSE.txt"

PACKED_PROJECT_SHA256 = "053d1ee96f87b962ad1d7bbf30de054b05e5413f759e364a3f39e7fa07030601"
GOLDEN_SHA256 = "9fa5ba19da8d158f9320c0372f79b98bef325ae50daffc6b52d74da9c3bba43c"
GOLDEN_LEN = 43777
EXPECTED_ENUMS = {"ConsoleState", "KeyCode", "PlayerMode", "SoundCommand", "SoundEvent", "VicLayout"}
MIN_ANNOTATION_COUNTS = {
    "scope": 170,
    "enum_usage": 87,
    "immediate_format": 278,
    "operand_offset": 10,
}
MIN_LINE_COMMENTS = 650
MIN_SIDE_COMMENTS = 4300
# Comments at the midpoint of the split tables break R2000's auto-pairing.
# Base screen_row_base_hi/lo midpoint $0D14 = file offset 0x0513;
# Region 1 deck_map_ptr_lo/hi midpoint $F110 = file offset 0x890F.
FORBIDDEN_COMMENT_OFFSETS = {
    0x0513: "screen_row_base_hi/lo midpoint ($0D14)",
    0x890F: "deck_map_ptr_lo/hi midpoint ($F110)",
}
EXPECTED_EXTERNAL = [
    (17407, 18686, 0x4C00, 0x50FF),
    (19455, 24830, 0x5400, 0x68FF),
    (26623, 30718, 0x7000, 0x7FFF),
]
OLD_AUTO_NAME_RE = re.compile(r"\b(?:zpa|zpf|zpp|a|f|p|s|L)_[0-9A-Fa-f]{2,4}\b")
SYNTHETIC_ARTIFACT_LABELS = {
    "robot_class_23_offset10",
    "deck_map_stream_8_byte_171",
    "deck_map_stream_10_byte_19",
    "deck_map_stream_10_byte_125",
    "data_CB0D_byte6B",
}

errors: list[str] = []


def check(condition: bool, message: str) -> None:
    if condition:
        print(f"  PASS  {message}")
    else:
        print(f"  FAIL  {message}")
        errors.append(message)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def d64_sector_offset(track: int, sector: int) -> int:
    """Byte offset of a sector on a standard 35-track C64 D64 image."""
    offset = 0
    for t in range(1, track):
        if t <= 17:
            offset += 21 * 256
        elif t <= 24:
            offset += 19 * 256
        elif t <= 30:
            offset += 18 * 256
        else:
            offset += 17 * 256
    return offset + sector * 256


def d64_sector(data: bytes, track: int, sector: int) -> bytes:
    offset = d64_sector_offset(track, sector)
    return data[offset : offset + 256]


def d64_entries(data: bytes) -> list[dict]:
    """Parse directory entries from the standard track-18 directory chain."""
    entries = []
    track, sector = 18, 1
    while track:
        sec = d64_sector(data, track, sector)
        for k in range(8):
            base = 2 + 32 * k
            if base + 21 > 256:
                break
            file_type = sec[base]
            if file_type == 0:
                continue
            entries.append(
                {
                    "type": file_type,
                    "name": sec[base + 3 : base + 19].rstrip(b"\xa0"),
                    "track": sec[base + 1],
                    "sector": sec[base + 2],
                    "blocks": int.from_bytes(sec[base + 28 : base + 30], "little"),
                }
            )
        track, sector = sec[0], sec[1]
    return entries


def d64_extract(data: bytes, track: int, sector: int) -> bytes:
    out = bytearray()
    while True:
        sec = d64_sector(data, track, sector)
        next_track, next_sector = sec[0], sec[1]
        if next_track == 0:
            # Final sector: byte 1 is one past the last used data byte.
            out += sec[2 : 2 + next_sector - 1]
            break
        out += sec[2:256]
        track, sector = next_track, next_sector
    return bytes(out)


def main() -> int:
    print("Paradroid project/build lint")
    print(f"Root: {ROOT}")

    for path in (PACKED_PROJECT, UNPACKED_PROJECT, GOLDEN, LOADER_ASM, BOOT_ASM,
                 KRILL_CFG, KRILL_LICENSE, KRILL_SOURCE_NOTE,
                 CC1541_SRC, CC1541_LICENSE):
        check(path.exists(), f"required file exists: {path.relative_to(ROOT)}")
    if errors:
        return 1

    krill_readme = KRILL_LICENSE.read_text(errors="ignore")
    check("Loader by Krill" in krill_readme
          and "Copyright 2022 Gunnar Ruthenberg" in krill_readme
          and "Redistribution and use in source and binary forms" in krill_readme,
          "Krill's Loader README/license retained (attribution + BSD terms)")
    krill_cfg = KRILL_CFG.read_text()
    check(re.search(r"DECOMPRESSOR\s*=\s*DECOMPRESSORS::NONE\b", krill_cfg) is not None,
          "Krill config: no decompressor")
    for symbol, value in (
        ("LOAD_COMPD_API", "0"),
        ("LOAD_RAW_API", "1"),
        ("ONLY_1541_AND_COMPATIBLE", "1"),
        ("NTSC_COMPATIBILITY", "0"),
    ):
        check(re.search(rf"^\.define\s+{symbol}\s+{value}\b", krill_cfg, re.MULTILINE)
              is not None,
              f"Krill config: {symbol}={value}")

    check(
        sha256_file(PACKED_PROJECT) == PACKED_PROJECT_SHA256,
        "original packed project hash unchanged",
    )
    golden = GOLDEN.read_bytes()
    check(len(golden) == GOLDEN_LEN, f"golden image length = {GOLDEN_LEN}")
    check(sha256_file(GOLDEN) == GOLDEN_SHA256, "golden image SHA-256 unchanged")

    project = json.loads(UNPACKED_PROJECT.read_text())
    check(project.get("version") == 2, "project format version 2")
    check(project.get("origin") == 2049, "project origin = $0801")
    description = project.get("settings", {}).get("description", "")
    check(bool(description.strip()) and "Paradroid" in description,
          "project settings description is populated")
    check(len(gzip.decompress(base64.b64decode(project["raw_data_base64"]))) == GOLDEN_LEN,
          "project raw_data length = 43777")
    project_raw = gzip.decompress(base64.b64decode(project["raw_data_base64"]))
    check(project_raw == golden, "project embedded raw image matches golden byte-for-byte")

    blocks = project.get("blocks", [])
    block_types = collections.Counter(b.get("type_") for b in blocks)
    check(block_types.get("Undefined", 0) == 0, "no Undefined blocks remain")
    external_ranges = sorted(
        (b["start"], b["end"]) for b in blocks if b.get("type_") == "ExternalFile"
    )
    check(
        external_ranges == [(s, e) for s, e, _, _ in EXPECTED_EXTERNAL],
        f"expected External File ranges: {external_ranges}",
    )

    regions = project.get("address_regions", [])
    region_info = sorted((r["id"], r["file_start"], r["file_end"], r["name"]) for r in regions)
    expected_regions = [
        (1, 30719, 38911, "kernal_overlay_src"),
        (2, 38911, 43007, "data_bank_C000"),
        (3, 43007, 43775, "sound_overlay_0500"),
    ]
    check(region_info == expected_regions, "3 relocated Address Regions unchanged")

    enums = set(project.get("enums", {}))
    check(enums == EXPECTED_ENUMS, f"project enums: {sorted(enums)}")

    annotations = project.get("annotations", {})
    counts = collections.Counter()
    stale_tokens = collections.Counter()
    line_comments = 0
    side_comments = 0
    for ann_key, ann in annotations.items():
        if not isinstance(ann, dict):
            continue
        for key, value in ann.items():
            counts[key] += 1
            if key.endswith("_comment") and isinstance(value, str):
                if key == "user_line_comment":
                    line_comments += 1
                elif key == "user_side_comment":
                    side_comments += 1
                for m in OLD_AUTO_NAME_RE.findall(value):
                    stale_tokens[m] += 1
    for key, minimum in MIN_ANNOTATION_COUNTS.items():
        actual = counts.get(key, 0)
        check(actual >= minimum, f"{key} annotations = {actual} (minimum {minimum})")
    check(line_comments >= MIN_LINE_COMMENTS,
          f"line comments = {line_comments} (minimum {MIN_LINE_COMMENTS})")
    check(side_comments >= MIN_SIDE_COMMENTS,
          f"side comments = {side_comments} (minimum {MIN_SIDE_COMMENTS})")
    check(not stale_tokens,
          f"no stale pre-rename Auto tokens in comments ({dict(stale_tokens)})")
    for offset, label in FORBIDDEN_COMMENT_OFFSETS.items():
        ann = annotations.get(f"@{offset:04x}", {})
        has_comment = any(
            isinstance(ann.get(k), str) and ann.get(k)
            for k in ("user_line_comment", "user_side_comment")
        )
        check(not has_comment, f"no comment at split-table midpoint: {label}")

    labels = project.get("labels", {})
    label_names = {
        lbl["name"] for entries in labels.values() for lbl in entries if isinstance(lbl, dict)
    }
    leftover_artifacts = sorted(name for name in SYNTHETIC_ARTIFACT_LABELS if name in label_names)
    check(not leftover_artifacts, f"no synthetic split-table artifact labels remain: {leftover_artifacts}")

    # Build artifacts (tracked in repo) are checked if present.
    if BUILD_ASM.exists():
        asm = BUILD_ASM.read_text()
        binaries = re.findall(r'^\.binary "([^"]+)"', asm, flags=re.MULTILINE)
        expected_bins = [f"paradroid_{s:04x}_{e:04x}.bin" for _, _, s, e in EXPECTED_EXTERNAL]
        check(binaries == expected_bins, f"ASM .binary includes match expected assets: {binaries}")
        for name, (_, _, start_addr, end_addr) in zip(binaries, EXPECTED_EXTERNAL):
            inc = BUILD_ASM.parent / name
            check(inc.exists(), f"external include exists: {inc.relative_to(ROOT)}")
            if inc.exists():
                start_off = start_addr - 0x801
                end_off = end_addr - 0x801
                check(inc.read_bytes() == golden[start_off:end_off + 1],
                      f"external include matches golden range: {name}")
        check("PlayerMode .block" in asm and "SoundEvent .block" in asm and "VicLayout .block" in asm,
              "ASM contains expected enum definitions")
    else:
        print("  SKIP  build/paradroid.asm not present (run tools/build.sh)")

    if BUILD_PRG.exists():
        prg = BUILD_PRG.read_bytes()
        check(len(prg) == GOLDEN_LEN + 2 and prg[:2] == b"\x01\x08",
              "build/paradroid.prg has $0801 load header and 43,777-byte payload")
        check(prg[2:] == golden, "build/paradroid.prg payload matches golden byte-for-byte")
    else:
        print("  SKIP  build/paradroid.prg not present (run tools/build.sh)")

    krill_install = krill_resident = None
    if BUILD_KRILL_INSTALL.exists() and BUILD_KRILL_RESIDENT.exists():
        krill_install = BUILD_KRILL_INSTALL.read_bytes()
        krill_resident = BUILD_KRILL_RESIDENT.read_bytes()
        check(len(krill_install) == 3223,
              f"Krill install binary is 3223 bytes (got {len(krill_install)})")
        check(len(krill_resident) == 224,
              f"Krill resident loadraw binary is 224 bytes (got {len(krill_resident)})")
    else:
        print("  SKIP  Krill loader binaries not present (run tools/build.sh package)")

    loader = None
    if BUILD_LOADER_BIN.exists():
        loader = BUILD_LOADER_BIN.read_bytes()
        check(len(loader) == 0xED9,
              f"stage2 loader blob is 0xED9 bytes at $C000-$CED8 (got {len(loader)})")
        check(b"GAME" in loader[:0x60], "stage2 wrapper includes GAME filename")
        if krill_install is not None and krill_resident is not None:
            install_off = 0xC060 - 0xC000
            resident_off = 0xCCF7 - 0xC000
            check(loader[install_off : install_off + len(krill_install)] == krill_install,
                  "stage2 embeds Krill install at $C060")
            check(loader[resident_off : resident_off + len(krill_resident)] == krill_resident,
                  "stage2 embeds Krill resident loadraw at $CCF7")
            check(resident_off + len(krill_resident) == 0xDD7,
                  "Krill resident ends at $CDD6; raster effect follows at $CDD7")
        check(loader[0xDD7] == 0x78, "stage2 includes border raster effect (SEI at $CDD7)")
        check(loader.endswith(bytes((2, 8, 7, 5, 13, 3, 14, 4, 2, 8, 7, 5, 13, 3, 14, 4))),
              "stage2 includes expected border raster colour palette")
    else:
        print("  SKIP  build/paradroid_loader_c000.bin not present (run tools/build.sh package)")

    boot_data = None
    if BUILD_BOOT_PRG.exists():
        boot_data = BUILD_BOOT_PRG.read_bytes()
        check(boot_data[:2] == b"\x01\x08" and len(boot_data) > 2,
              "boot stub PRG has $0801 load header")
        check(boot_data[2:12] == b"\x0b\x08\x0a\x00\x9e2064\x00",
              "boot stub BASIC line 10 is SYS 2064 (@ $0810)")
        if loader is not None:
            # $0801-$08FF = BASIC stub + page copy loop; loader image starts @ $0900.
            check(len(boot_data) == 2 + 0xFF + len(loader),
                  f"boot stub length = 2-byte header + $0801-$08FF + loader ({len(loader)} bytes; 16 blocks)")
            check(len(boot_data) == 4058,
                  f"boot stub PRG is 4058 bytes / 16 blocks (got {len(boot_data)})")
            check(boot_data[2 + 0xFF :] == loader,
                  "boot stub embeds exact $C000 stage2 loader image at $0900")
    else:
        print("  SKIP  build/paradroid_boot.prg not present (run tools/build.sh package)")

    if BUILD_D64.exists():
        d64 = BUILD_D64.read_bytes()
        check(len(d64) == 174848, "build/paradroid_unpacked.d64 is a 35-track D64")
        disk_name = d64_sector(d64, 18, 0)[0x90:0xA0].rstrip(b"\xa0")
        check(disk_name == b"PARADROID UNPK", f"D64 disk name = {disk_name!r}")
        entries = d64_entries(d64)
        check([e["name"] for e in entries] == [b"PARADROID", b"GAME"],
              f"D64 directory files = {[e['name'] for e in entries]}")
        check(all((e["type"] & 0x07) == 0x02 for e in entries),
              "D64 files are closed PRG entries")
        # Krill's Loader expects the final directory block to start with 00 ff.
        check(d64_sector(d64, 18, 1)[:2] == b"\x00\xff",
              "D64 final directory block starts with 00 ff (Krill requirement)")
        if len(entries) >= 2:
            # cc1541 layout: boot file on track 18, GAME starts track 19.
            check(entries[0]["track"] == 18 and entries[0]["sector"] == 2,
                  f"D64 PARADROID starts on track 18 sector 2 ({entries[0]['track']}:{entries[0]['sector']})")
            check(entries[1]["track"] == 19,
                  f"D64 GAME starts on track 19 ({entries[1]['track']}:{entries[1]['sector']})")
            if boot_data is not None:
                check(d64_extract(d64, entries[0]["track"], entries[0]["sector"]) == boot_data,
                      "D64 PARADROID file matches boot stub PRG")
                check(entries[0]["blocks"] == 16,
                      f"D64 PARADROID block count = 16 (got {entries[0]['blocks']})")
            expected_game = BUILD_PRG.read_bytes() if BUILD_PRG.exists() else b"\x01\x08" + golden
            check(d64_extract(d64, entries[1]["track"], entries[1]["sector"]) == expected_game,
                  "D64 GAME file matches build/paradroid.prg (golden payload)")
            check(entries[1]["blocks"] == 173,
                  f"D64 GAME block count = 173 (got {entries[1]['blocks']})")
    else:
        print("  SKIP  build/paradroid_unpacked.d64 not present (run tools/build.sh package)")

    if errors:
        print(f"\nFAILED: {len(errors)} check(s) failed")
        return 1
    print("\nALL CHECKS PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
