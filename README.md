# Paradroid (C64) — Unpacked Disassembly & Reassemblable Source

This workspace documents the Commodore 64 game **Paradroid** using Regenerator 2000
(R2000). The goal is reassemblable, annotated 6502 source for the **unpacked** runtime
image and a runnable unpacked build.

## Quick start

```bash
make check          # export -> assemble -> golden compare -> R2000 verify -> lint
tools/build.sh check
```

Individual `tools/build.sh` targets: `export`, `assemble`, `golden`, `package`,
`verify`, `lint`, `clean`. `make` targets mirror those names.

Canonical build outputs:

| Path | Description |
|---|---|
| `bin/paradroid_unpacked.regen2000proj` | R2000 project — source of truth for the unpacked analysis |
| `build/paradroid.asm` | Canonical 64tass export (generated) |
| `build/paradroid.prg` | Assembled PRG: 2-byte load header `$0801` + 43,777-byte payload |
| `build/paradroid_4c00_50ff.bin` | External File include: 20 sprites at `$4C00-$50FF` |
| `build/paradroid_5400_68ff.bin` | External File include: sprite bank at `$5400-$68FF` |
| `build/paradroid_7000_7fff.bin` | External File include: both 2 KB charsets at `$7000-$7FFF` |
| `build/paradroid_loader_c000.bin` | Relocated game loader (78 bytes, assembled for `$C000`) |
| `build/paradroid_boot.prg` | BASIC `SYS 2064` stub that copies the loader to `$C000` |
| `build/paradroid_unpacked.d64` | Bootable two-file disk: `PARADROID` (boot stub) + `GAME` (unpacked PRG) |
| `reference/paradroid_golden_0801_B301.bin` | Immutable golden RAM image (`$0801-$B301`, 43,777 bytes) |

Loader sources live in `loader/game_loader.asm` and `loader/boot_loader.asm`.

Payload SHA-256 must equal
`9fa5ba19da8d158f9320c0372f79b98bef325ae50daffc6b52d74da9c3bba43c`.
R2000 `--verify` checks byte-identical roundtrip with 64tass and ca65.

## Runnable unpacked build

`make package` builds the two-file D64. Boot `build/paradroid_unpacked.d64` (VICE
autostart loads directory entry 0, `PARADROID`):

1. `PARADROID` is a BASIC program (line 10: `SYS 2064`) at `$0801`. Its machine-code
   part copies a 78-byte loader payload to `$C000` and jumps there.
2. The relocated loader calls KERNAL `SETLFS`/`SETNAM`/`LOAD` for `GAME` on device 8,
   loading the unpacked PRG at `$0801-$B301` (KERNAL writes to RAM under BASIC ROM
   for `$A000-$B301` while the default `$01=$37` mapping is active).
3. It sets `$01=$37`, `SP=$F6`, `X=$00`, `Y=$53`, `A=$37`, `V=0`, `C=1`, `I=0`,
   then `JMP $1000` — matching the golden entry registers/flags. The game's own
   `game_entry` immediately switches `$01=$24`, clears zero page, and copies the
   relocated overlays, overwriting the temporary loader at `$C000`.

Verified via VICE MCP with a clean hard reset + autostart: the `$1000` breakpoint shows
RAM `$0801-$B301` byte-identical to the golden image and the same register/flag state;
continuing reaches the title screen (`PARADROID — BY ANDREW BRAYBROOK`) and Briefing
screen, and fire input advances into the game intro.

Note: `c1541 -write` in this VICE build maps lowercase command-line filenames to
standard PETSCII uppercase (`$41-$5A`); uppercase input becomes shifted PETSCII names
that KERNAL `LOAD"GAME"` will not match. `tools/build.sh` uses lowercase names for
that reason.

## Runtime image layout

- Load origin **`$0801`**, size **43,777 bytes** (`$0801-$B301`), entry **`$1000`**.
- Primary entry labels:
  - `game_entry` `$1000` — bank switch, ZP clear, copy screen-text bank + overlays.
  - `game_reset_entry` `$1078` — bank/VIC/vector/IRQ setup, falls into attract loop.
  - `attract_game_state_machine` `$10D3` — title/attract/new-game state machine.
  - `game_loop_frame_sync` `$142E` — main gameplay frame loop.
  - `run_influence_transfer_sequence` `$229D` — robot transfer duel.
  - `console_state_dispatch` `$2C04` — deck console state machine.
  - IRQ chain: `irq_raster_stage0_5b` `$6EC0`, `irq_raster_stage1_76` `$6F04`,
    `irq_raster_stage2_f6` `$6F4C`, `irq_raster_stage3_fe` `$6FC0`,
    `nmi_rti_stub` `$6FE9`.
  - `sound_driver_entry` `$0500` (relocated region 3).

### Relocated Address Regions

The image contains code/data copied into RAM after startup:

| Region | File offsets | Runtime address | Notes |
|---|---|---|---|
| 1 `kernal_overlay_src` | `30719..38910` | `$E000-$FFFF` | physical `$8000-$9FFF`; overlay/animation/high-score code and tables |
| 2 `data_bank_C000` | `38911..43006` | `$C000-$CFFF` | physical `$A000-$AFFF`; text/sound/table data bank |
| 3 `sound_overlay_0500` | `43007..43774` | `$0500-$07FF` | physical `$B000-$B7FF`; SID sound driver |

The main code also uses RAM under BASIC/I/O; `$4C00-$50FF` and `$5400-$68FF` are
sprite assets, and `$7000-$7FFF` holds the console/gameplay charsets.

## Project conventions / enums

- **Scopes:** 170 of 195 documented routines have lexical scopes (`.block/.bend` in
  64tass, `.proc/.endproc` in ca65). The remaining 25 stay unscoped because other
  routines reference labels inside them; R2000's current scope export cannot preserve
  those cross-scope local references in a form both assemblers accept.
- **Enums:** `PlayerMode`, `SoundCommand`, `SoundEvent`, `VicLayout`, `ConsoleState`,
  `KeyCode` (applied at 87 immediate operands in the project).
- **External assets:** R2000 `External File` blocks emit `.binary "..."` includes and
  move their labels to the external-label constant table; keep the generated `.bin`
  files beside `build/paradroid.asm`.
- **Split-table caveat:** do not add comments at split-table midpoints
  `$0D14` (`screen_row_base_hi/lo`) or `$F110` (`deck_map_ptr_lo/hi`); R2000 can
  mispair the two halves and emit bogus cross-references. `tools/lint_project.py`
  guards both offsets.

## Verification / safety

- `bin/paradroid.regen2000proj` (packed loader project) and
  `reference/paradroid_golden_0801_B301.bin` are immutable; `tools/lint_project.py`
  checks their SHA-256 hashes and that the unpacked project's embedded raw image
  matches golden byte-for-byte.
- `bin/paradroid.d64` is the original disk image; the packed game is not modified.
- Full workflow notes and next steps live in `AGENTS.md` and `PLAN.md`.
