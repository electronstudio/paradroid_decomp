# PLAN.md — Paradroid Reassemblable Source and Runnable Build

## Goal

Use Regenerator 2000 to turn Paradroid into a form of **reassemblable 6502 source code**
that can be rebuilt into a **runnable, unpacked** C64 game.

Definition of done:

1. `paradroid_unpacked.regen2000proj` contains a complete, commented,
   labeled analysis of the unpacked runtime image.
2. Exporting it to 64tass and assembling produces a game image **byte-identical to**
   `reference/paradroid_golden_0801_B301.bin` (43,777 bytes at `$0801–$B301`).
3. The rebuilt image can be packaged into a runnable game (no RLE compression required)
   and reaches the title screen / playable state in VICE.
4. The original packed project `paradroid.regen2000proj` and golden reference files
   remain untouched/preserved.

Explicitly **not** required:

- Byte-identical reproduction of the packed original `.d64`/`.prg`.
- Reimplementing the RLE packer or matching the packed file.
- Recovering original C source; the practical deliverable is annotated assembly source.

## Key decisions and why

| Decision | Why |
|---|---|
| Use R2000's built-in **Generic** unpacker as primary source of the unpacked image | Tested on a temp copy: it produced `$0801–$B301`, entry `$1000`, 43,777 bytes, byte-identical to the VICE golden image. It understands C64 PLA banking and actual 6502 decrunch execution. |
| Keep VICE golden RAM dump as independent source of truth | Guarantees extracted image matches actual runtime state, including restored 31 bytes and all four `$ED` sentinel patches. Captured at first `$1000` exec before game mutates memory. |
| Separate project for unpacked image | R2000 requires an image matching runtime addresses for meaningful analysis/export; original packed project must stay intact as loader documentation. |
| Primary assembler **64tass**, optional second **cc65/ca65** via `--verify` | Both installed. R2000's first-class exporters support both with scopes; 64tass is simple and outputs PRG directly. `--verify` can validate both and catch scoping/syntax bugs. ACME lacks scopes; KickAssembler needs JRE and adds no benefit. |
| Use R2000 VICE live debugger + VICE MCP | R2000 already supports VICE binary monitor for live PC/watchpoints/registers. VICE MCP adds scripted RAM dumps, snapshots, screenshots, coverage, input and headless validation. |
| Rebuild iteratively with early byte-exact roundtrip | R2000 `--verify` makes export→assemble→diff automatic. Keeping parity green from the start prevents label/table/branch errors accumulating during analysis. |
| Build decrunched runnable via a small loader/D64 packaging | User explicitly wants an unpacked build. The raw image spans `$0801–$B301` (uses RAM under BASIC ROM) and begins with non-BASIC data, so it is not directly `LOAD`/`RUN`-able as a one-file BASIC PRG. A small loader or two-file D64 avoids re-packing. |

## Completed work

### 1. Original packed loader analysis — complete

`paradroid.regen2000proj` documents the BASIC stub, boot stub, loader, and relocated
RLE decruncher completely:

- 5 routines: `boot_entry` `$0811`, `decrunch_bootstrap` `$A4CB`, and in R1
  `$0353 decrunch_rle_handler`, `$0384 decrunch_literal_loop`, `$039A decrunch_finish`.
- Region 1 `decrunch_stub_overlay` maps file `[40171,40306)` (`$A4EC–$A572`) to runtime
  `$0334–$03BA`, pre-label `decrunch_stub_src`.
- Packed stream `$081D–$A4CA`; decrunch output `$0820–$B301` (43,746 bytes) descending
  from `$B301`, then 31 bytes restored `$0334–$0352` → `$0801–$081F`, four `$ED`
  sentinels planted at `$33C6`, `$8977`, `$8F21`, `$B07C`, `$01=$37`, `CLI`, `JMP $1000`.
- 33 user labels, no Auto labels remaining, 29 line + 61 side comments.
- See `AGENTS.md` for full symbol/routine details.

### 2. Golden reference capture — complete

Captured original program via VICE MCP after replaying D64 from hard reset and stopping
on first `$1000` execution (checkpoint, then deleted). Saved:

- `reference/paradroid_golden_0801_B301.bin` (43,777 bytes,
  SHA-256 `9fa5ba19da8d158f9320c0372f79b98bef325ae50daffc6b52d74da9c3bba43c`)
- `reference/paradroid_golden_zero_page_stack.bin` (`$0000–$01FF`)
- VICE snapshot `paradroid_post_decrunch_1000` (`.vsf`, local copy in `reference/`)
- metadata JSON + screenshot at entry
- Verified sentinels at `$33C6`, `$8977`, `$8F21`, `$B07C` = `$ED`
- Entry registers: `PC=$1000 A=$37 X=$00 Y=$53 SP=$F6`, `I=0`

**Crucial:** game mutates `$0801+`, sentinels, zero page and code after entry. Never
recapture the golden image from title/Briefing/later state.

### 3. R2000 Generic unpacker test — complete

On a temporary copy of the packed project, `r2000_unpack_binary` auto mode produced:

```text
Unpacked [Generic]: $0801-$B301 (43777 bytes), entry=$1000, dep=$0384,
exit=written_code($1000), bounds=(start=write_diff, end=write_diff, entry=exit_pc),
427509 instructions
```

Extracted payload (`binary://main` minus `01 08` PRG header) was byte-identical to the
golden image: 0 differences, same SHA-256, all sentinels `$ED`. Report:
`reference/paradroid_unpacker_test_report.json`; PRG copy:
`reference/paradroid_r2000_generic_unpacked.prg`.

### 4. New unpacked project — full analysis complete

`paradroid_unpacked.regen2000proj` (SHA-256
`5dcdea6d0f17a5017eb7527310ada2cef9dd9054bec7555d79e2d367d11a2820`):

- Origin `$0801`, size 43,777, C64, entropy 6.5228791; raw image matches golden.
- Phase 1 block classification complete: 102 blocks, 0 `Undefined`; 3 relocated
  Address Regions (`kernal_overlay_src` `$8000–$9FFF`→`$E000–$FFFF`,
  `data_bank_C000` `$A000–$AFFF`→`$C000–$CFFF`, `sound_overlay_0500`
  `$B000–$B7FF`→`$0500–$07FF`).
- Phase 2 routine analysis complete: 7 Wave-2A anchors + 188 Wave-2B routine entry
  points documented with structured headers/side comments; `start`→`game_entry`,
  IRQ stages `irq_raster_stage{0..3}_*`, overlay/console/entity/UI helpers named.
- Phase 3 symbol analysis complete: zero page, sprite/robot arrays, VRAM/RAM bases,
  tables, external pointers, and SMC operands named/commented; split-table comment
  artifacts fixed (`deck_map_ptr_lo/hi`, `screen_row_base_hi/lo`) and xrefs rebuilt.
- Phase 4 audit complete: 1,454 symbols (884 User, 570 Auto all allowed
  `b_`/`j_`/`r_` after Step 5 artifact-label cleanup), 5,141 comments (695 line,
  4,446 side), **0 analyzable Auto labels remaining**, 0 Auto Subroutine labels.
- Step 4 baseline complete: `build/paradroid.asm` → `build/paradroid.prg` payload
  byte-identical to golden; `regenerator2000 --verify` passes 64tass + ca65.
- Step 5 complete: 170/195 routines scoped (remaining 25 have external references to
  internal labels and are left unscoped to keep 64tass+ca65 `--verify` green), 6 project
  enums (`PlayerMode`, `SoundCommand`, `SoundEvent`, `VicLayout`, `ConsoleState`,
  `KeyCode`) with 87 immediate usages, all pre-rename Auto names in comments replaced
  with current labels, 5 synthetic split-table artifact labels removed, key headers
  and sound comments polished, and 3 large graphics assets converted to External File
  includes (`$4C00-$50FF`, `$5400-$68FF`, merged charset `$7000-$7FFF`).
  `build/paradroid.asm` is 12,920 lines; generated includes live in
  `build/paradroid_*_*.bin`; payload SHA-256 remains golden. `make check` /
  `tools/build.sh` and `tools/lint_project.py` automate build, verification and lint.

## Next steps

### Step 3 — Full analysis of the unpacked project (COMPLETE)

Completed via Phase 1B block classification, Phase 2 routine analysis (7 anchors +
188 leaf-first entries), Phase 3 symbol clustering/naming, and Phase 4 audit.

Objective: turn the raw 43.7 KB runtime image into classified code/data, documented
routines, named symbols, and structured tables.

Recommended approach:

1. Work on `paradroid_unpacked.regen2000proj` (keep original untouched). Use a
   separate headless R2000 MCP server on port 3001 or open this project in the R2000
   TUI if the user wants live interaction; do not overwrite original project.
2. Inventory current state: `r2000_get_binary_info`, `r2000_get_blocks`,
   `r2000_get_symbols`, `r2000_get_regions`, `r2000_get_comments`.
   - No Phase 1A BASIC decode: origin `$0801` here is game data, not BASIC.
   - Entry `start` at `$1000`.
3. Phase 1B-style block classification on remaining `Undefined` blocks in 4 KB slices
   with up to 4 workers. Distinguish:
   - code reachable from `start` and indirect entries,
   - jump/address/split tables,
   - byte/word data, graphics, charsets/sprites, screen/map data, text,
   - external data blobs for large assets (candidate `External File` blocks).
4. Use VICE dynamic help while analyzing:
   - original running program + VICE MCP for coverage/breakpoints/watchpoints,
   - watchpoints on code regions to find self-modifying code,
   - breakpoints/step on entry `$1000` and init routines to understand state and zero
     page; note entry code at `$1000` immediately sets `$01=$24` and clears ZP `$02–$FF`.
   - For R2000's built-in live debugger on the unpacked project, VICE must run a
     matching decrunched memory image (e.g. generated PRG loaded at `$0801`, jumped at
     `$1000`) or use the golden state snapshot/RAM inject; otherwise PC alignment only
     works with matching original project.
5. Phase 2 routine analysis in leaf-first call-graph order (wave 2A anchors first, then
   lowest out-degree helpers first; rolling window max 4 general subagents using the
   R2000 skills).
   - Rename entry labels; leave system labels intact; add structured header comments.
   - Document inputs/outputs/side effects, zero-page/I/O, KERNAL calls.
   - Handle `PHA/PHA/RTS` dispatch tables (address type + symbolic offset -1, scope
     operand), split tables/splitters, indirect jumps, self-modified operands.
6. Phase 3 symbol analysis:
   - Cluster adjacent ZP/RAM 16-bit pair candidates into one worker task (`_lo`/`_hi`),
     pair `zpp_XX` + companion high byte where needed; independent bytes separately.
   - Name zero-page variables/pointers, RAM fields, tables, hardware/KERNAL externals.
   - Analyze uncommented Auto `p_`/`a_`/`f_` inside code (SMC operands) rather than
     blindly skipping.
   - Optionally create project **enums** for repeated constants / hardware values.
7. Phase 4 audit: ensure no analyzable Auto routine/symbol labels remain (exclude
   `b_`, internal `j_`, `r_` return stubs, region pre-labels), save project, update
   `AGENTS.md` with current state.

Important analysis constraints:

- Do not alter golden reference or original packed project.
- Do not save/overwrite user comments/labels with guesses; verify from cross-refs and
  runtime behavior.
- R2000 MCP contracts (range pairs, region_id/offset, batch >=5, save errors) are in
  `AGENTS.md`.

### Step 4 — Early 64tass export + roundtrip baseline (COMPLETE)

Completed baseline: `build/paradroid.asm` assembles with 64tass to
`build/paradroid.prg`; payload matches golden byte-for-byte. `--verify` passes with
both 64tass and ca65. Commands used:

```bash
regenerator2000 --headless --assembler 64tass \
  --export-asm build/paradroid.asm \
  paradroid_unpacked.regen2000proj

64tass -C -o build/paradroid.prg build/paradroid.asm
# Strip 2-byte load header from PRG and compare to golden
cmp <(tail -c +3 build/paradroid.prg) reference/paradroid_golden_0801_B301.bin
```

R2000's own check:

```bash
regenerator2000 --verify paradroid_unpacked.regen2000proj
```

`--verify` runs installed assemblers (64tass + ca65 here) and compares byte parity
against the project's raw image (up to 64 KB). It should pass at every milestone.
If a failure occurs, fix labels/scopes/branch bounds/BRK handling before continuing.
Use `--export-html` for browseable disassembly and `--export-lbl` to feed VICE symbols.

### Step 5 — Source structuring and readability (COMPLETE)

Completed on `paradroid_unpacked.regen2000proj` (new SHA-256
`5dcdea6d0f17a5017eb7527310ada2cef9dd9054bec7555d79e2d367d11a2820`):

- 170 of 195 documented routines wrapped in scopes (`scope` annotations → 64tass
  `.block/.bend`, ca65 `.proc/.endproc`). The other 25 are intentionally left unscoped
  because external code references labels inside them; R2000's scope export cannot
  emit those cross-scope local references in a form both assemblers accept.
- 6 project enums created and applied at 87 immediate operands (`enum_usage`
  annotations): `PlayerMode`, `SoundCommand`, `SoundEvent`, `VicLayout`,
  `ConsoleState`, `KeyCode`.
- 3,576 stale pre-rename Auto label tokens in 1,403 comment fields replaced with the
  current user/system label names (or `$addr` literals for renamed auto branch labels);
  zero old-style Auto tokens remain in comments. 5 synthetic split-table artifact
  labels were removed (leaving 1,454 symbols: 884 User + 570 Auto), artifact-only
  comment clauses trimmed, and key routine headers + sound-trigger comments reviewed.
- Sprite workspace review: `sprite_pattern_workspace` at `$5200` is documented as a
  runtime alias inside `screen_text_bank_part2` (`$5100-$53FF` copied at startup to
  `$DC00-$DEFF`, then `$5200-$53FF` zero-filled and reused as VIC bank 1 workspace);
  no block split needed.
- 3 large asset blocks converted to External File: `$4C00-$50FF` (20 sprites),
  `$5400-$68FF` (sprite bank), and `$7000-$7FFF` (both 2 KB charsets merged).
  Canonical export emits `.binary` includes `build/paradroid_4c00_50ff.bin`,
  `build/paradroid_5400_68ff.bin`, `build/paradroid_7000_7fff.bin`.
- Block stats after conversion: 102 blocks (Code 9, Byte 61, Screencode Text 22,
  Address 3, Lo/Hi Address 2, Hi/Lo Address 1, PETSCII Text 1, External File 3);
  symbol count after artifact cleanup: 1,454 (884 User + 570 Auto);
  5,141 comments (695 line, 4,446 side) retained.
- Build tooling added: `Makefile` + `tools/build.sh` (`make check` runs export,
  64tass assemble, golden payload compare, packaging, R2000 `--verify`, lint, and
  the final `output/` bundle);
  `tools/lint_project.py` checks hashes, embedded raw image, regions, external ranges,
  enums, annotation counts, stale names/artifacts, and build payload/includes.
- Final refinement pass (before Step 6): populated the project settings description;
  normalized 40 SoundEvent side comments (and cleared 21 duplicate STA comments),
  replaced 38 stale `symbol/$hex` pairs with named labels where available, and pruned
  21 tautological side comments. Added `README.md` (source map/conventions/quick
  start), `.gitignore`, and split-table midpoint guards at `$0D14`/`$F110`; lint now
  uses minimum annotation/comment thresholds rather than exact counts.
- `build/paradroid.asm` regenerated (12,920 lines, 925,237 bytes); assembled
  `build/paradroid.prg` payload remains byte-identical to golden
  (`9fa5ba19...3bba43c`); `regenerator2000 --verify` passes 64tass + ca65.

### Step 6 — Runnable decrunched build (packaging + Krill fastloader) (COMPLETE)

Implemented and verified the runnable unpacked packaging, then upgraded the game load
from stock KERNAL `LOAD` to Krill's Loader v194:

- `loader/krill/loaderconfig.inc` + vendored `third_party/krill-loader/` (BSD-3-clause,
  "Loader by Krill", Copyright 2022 Gunnar Ruthenberg): configured for 64 target,
  `DECOMPRESSOR=NONE`, raw `LOAD_RAW_API=1`, `ONLY_1541_AND_COMPATIBLE=1`,
  `NTSC_COMPATIBILITY=0` (PAL), all optional save/uninstall/fileexists/memdecomp/
  loadto/endaddr/close APIs off. Builds at `INSTALL=$C060`, `RESIDENT=$CCF7`, `ZP=$E0`
  into `build/krill_install_c64.bin` (3,223 bytes) and
  `build/krill_resident_c64.bin` (224 bytes).
- `loader/game_loader.asm` → `build/paradroid_loader_c000.bin` (3,801 bytes at
  `$C000-$CED8`): wrapper sets `$01=$37`, `$BA=8`, calls Krill install, then enables
  a border raster effect and sets `$BA=8` and calls resident `loadraw` with X/Y ->
  zero-terminated `"GAME"`, loading `GAME` into `$0801-$B301`. Raster effect flips
  CIA1/VIC state via two raster IRQs per frame (top line 24, bottom line 256),
  drawing six 3-scanline rainbow bars per border with scrolling palette; stops and
  restores all saved VIC/CIA/IRQ state after loadraw. Restores exact golden entry
  state using `LDA #$25; PHA; PLP` for flags, `LDX #$F6; TXS`, `LDA #$37; LDX #0;
  LDY #$53`, `CLI`, `JMP $1000` (`PC=$1000 A=$37 X=0 Y=$53 SP=$F6`,
  `N=0 V=0 B=0 D=0 I=0 Z=0 C=1`).
- `loader/boot_loader.asm` → `build/paradroid_boot.prg` (4,058 bytes / 16 blocks):
  BASIC line 10 `SYS 2064` at `$0801`; copy loop at `$0810` copies 16 pages from
  `$0900` (embedded stage-2 blob) to `$C000`, `JMP $C000`. Loading `GAME` overwrites
  `$0801-$B301` including this stub; `game_entry` later overwrites the temporary
  loader at `$C000` via `data_bank_C000_src`.
- `tools/build.sh package` builds Krill with ca65/ld65, compiles vendored
  `third_party/cc1541/cc1541.c` (MIT) into `build/cc1541`, and builds the two-file D64
  `build/paradroid_unpacked.d64`: `PARADROID` at track 18 sector 2 (16 blocks,
  interleave 10 for stock KERNAL), `GAME` on track 19 (sector 1 with 16-block boot,
  173 blocks, interleave 3 for Krill's native raw loader). Final directory block
  starts `00 ff` and there are two directory entries (Krill requirements). cc1541
  writes standard PETSCII uppercase names.
- VICE MCP verification (clean hard reset + autostart of the D64):
  - screenshots during loadraw show animated rainbow raster bars in top/bottom
    borders; `$0314/$0315` restored to `$EA31` and VIC state restored before entry;
  - breakpoint at `$1000`; RAM `$0801-$B301` byte-identical to golden
    (SHA-256 `9fa5ba19...3bba43c`);
  - entry registers/flags match golden exactly as above (B flag verified false via
    PLP status shadow);
  - continuing reached title screen (`PARADROID — BY ANDREW BRAYBROOK`) and Briefing
    screen; joystick port 2 fire started the game intro (`Game on!`);
  - stage 2 from `$C000` to `$1000` measured 10,810,935 PAL cycles (~11.0 s at 1×
    with raster effect; 8,673,217 cycles / ~8.8 s without it), vs ~110 s stock KERNAL
    for the 173-block game; stage 1 boot PRG (16 blocks) still uses stock KERNAL.
  - VICE restored afterward to golden snapshot `paradroid_post_decrunch_1000`
    (original packed disk, `WarpMode=0`).
- `tools/lint_project.py` validates immutable hashes, project invariants, Krill
  config/licence/source presence, Krill binary sizes/addresses, boot stub size and
  embedded blob, D64 layout/names/directory requirements, and byte-exact D64 file
  extraction (`PARADROID`, `GAME`).

### Step 7 — Final verification and handoff (COMPLETE)

- `regenerator2000 --verify` passes for both installed assemblers (64tass and ca65).
- Assembled payload SHA-256 == golden
  `9fa5ba19da8d158f9320c0372f79b98bef325ae50daffc6b52d74da9c3bba43c`.
- Runnable D64 loads/plays in VICE from clean reset; entry parity and title/Briefing/
  fire intro verified with Krill fastloader active.
- `AGENTS.md`, `PLAN.md`, and `README.md` updated with final build paths, commands,
  Krill attribution/license, and status; original packed/reference files intact.

### Optional follow-up (non-blocking) — Characterize unknown data blobs

Not required for the runnable unpacked build; can be done after Step 7 if desired.
Use VICE coverage/watchpoints and targeted runtime inspection to identify the
remaining unreferenced/unknown blobs: `gfx_0F0B`, `gfx_3EF4`, `overlay_data_e75d`,
`data_C60D`, and `$CB0D-$CBFF`. Update their labels/comments/block types only if
identified with confidence, keeping `make check` green.

## Acceptance checks / commands

- Golden payload check:
  ```bash
  sha256sum reference/paradroid_golden_0801_B301.bin
  # expect 9fa5ba19da8d158f9320c0372f79b98bef325ae50daffc6b52d74da9c3bba43c
  ```
- New project raw data check: decompress `raw_data_base64` from project JSON and compare
  to golden byte-for-byte.
- Roundtrip check: `regenerator2000 --verify paradroid_unpacked.regen2000proj`.
- VICE smoke check via MCP screenshot + `vice_ping`/`vice_registers_get`.
- Original project hash remains
  `053d1ee96f87b962ad1d7bbf30de054b05e5413f759e364a3f39e7fa07030601`.

## Risks and pitfalls

- **Mutating runtime state:** title/Briefing RAM is not the source image. Only entry
  `$1000` snapshot is golden. Game applies SMC/self-modifications after entry.
- **Sentinels `$ED`**: They are part of golden image at entry; later overwritten and
  become real code/data. Rebuilding source must match golden entry image (bake `$ED`
  values in data or patch at loader/entry as chosen, but preserve golden bytes).
- **Packed vs unpacked project confusion:** don't run unpacker or packed-project label
  operations on new project; don't modify original.
- **R2000 headless server isolation:** port 3000 TUI is on original; use 3001 for new
  project and kill temp process afterward. R2000 MCP requires session handshake/SSE.
- **VICE MCP stop/run behavior:** after reset/autostart, call `vice_execution_run` and
  poll; checkpoint at `$1000` catches exact entry. `vice_ping` may report state before
  execution catches up; use `vice_cycles_stopwatch` or repeated ping/reg to confirm.
- **R2000 live debug alignment:** R2000 must have the same binary memory layout as VICE.
  For unpacked live debug, VICE must run matching decrunched image or snapshot, not the
  packed original.
- **Self-modifying code/jump tables:** static flow can miss targets; dynamic traces,
  watchpoints, address table classification, and R2000 symbolic offsets needed.
- **`--verify` failures:** check local label scopes, branch range expansion, BRK
  padding, and long-byte preservation.

## Open decisions / next action

- Steps 3–7 are complete; `make check` rebuilds/verifies/packages the runnable D64
  with Krill's Loader and lint checks. Keep the R2000 export single-file 64tass
  canonical unless multi-file structure later required.
- Handoff details (live services, helper client `tools/r2000_client.py`, project
  stats, split-table pitfalls, build/package commands, Krill fastloader notes) are in
  `AGENTS.md` section "Step 6 completion + Krill fastloader / Step 7 handoff".
- Optional non-blocking follow-up documented above: characterize unknown data blobs
  with VICE coverage/watchpoints after the runnable build is verified.
