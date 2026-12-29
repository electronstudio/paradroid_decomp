# AGENTS.md — Paradroid Decompilation Workspace

This file is the persistent handoff for agents working in `/home/pi/paradroid-decomp`.
Read it fully, then read `PLAN.md`, before making changes.

## Mission and current state

The ultimate goal is to produce **reassemblable source code** for Paradroid (C64) using
Regenerator 2000 (R2000), then rebuild a **runnable, unpacked** game. It does **not**
need to reproduce the original packed file byte-for-byte.

Current state as of 2026-12-29:

- The original packed loader/unpacker has been fully analyzed in
  `paradroid.regen2000proj`. That project is **complete and must be preserved**.
- A byte-exact golden unpacked runtime image was captured from VICE at the first
  execution of `$1000`, immediately after `decrunch_finish` and before any game
  instruction executes.
- R2000's built-in **Generic** unpacker was tested on a temporary copy and produced
  an image byte-identical to the VICE golden image.
- A separate unpacked project has been analyzed and saved at
  `paradroid_unpacked.regen2000proj` (SHA-256
  `5dcdea6d0f17a5017eb7527310ada2cef9dd9054bec7555d79e2d367d11a2820`).
- **Step 3 (full analysis) is complete:** 0 `Undefined` blocks, classified blocks,
  3 relocated Address Regions, 884 User labels after Step 5 cleanup, 5,141 comments (695 line, 4,446 side),
  and **0 analyzable Auto labels remaining** (only allowed `b_`/`j_`/`r_` auto labels
  remain). All 188 Wave-2B routine entry points plus 7 Wave-2A anchors are documented.
- **Step 4 baseline is complete:** `build/paradroid.asm` exports and assembles to
  `build/paradroid.prg`; payload is byte-identical to the golden image, and
  `regenerator2000 --verify` passes with both 64tass and ca65 (43,777 bytes).
- **Step 5 (source structuring/readability) is complete:** 170/195 routines wrapped
  in lexical scopes, 6 project enums with 87 immediate-usage annotations
  (`PlayerMode`, `SoundCommand`, `SoundEvent`, `VicLayout`, `ConsoleState`,
  `KeyCode`), all 3,576 stale pre-rename Auto names in comments replaced with current
  labels, 5 synthetic split-table artifact labels removed, key headers and sound
  comments polished, and 3 large graphics assets converted to External File includes
  (sprites `$4C00-$50FF`, `$5400-$68FF`; merged charset `$7000-$7FFF`).
  `make check` / `tools/build.sh` and `tools/lint_project.py` provide reproducible
  build + verification + integrity lint. The project settings description is
  populated, SoundEvent side comments and stale `symbol/$hex` pairs were normalized,
  tautological side comments were pruned, README.md was added, and lint now uses
  minimum annotation/comment thresholds plus split-table midpoint guards. Roundtrip
  parity and golden SHA-256 still hold. 25 routines remain unscoped because other
  routines reference labels inside them (R2000's 64tass/ca65 scope export cannot keep
  those cross-scope refs assembling).
- **Step 6 (runnable unpacked packaging) is complete, with Krill fastloader + border
  raster effect:** `loader/game_loader.asm` (`$C000`, 3,801 bytes) embeds Krill's
  Loader v194 install/resident (`$C060`/`$CCF7`), a border raster effect at
  `$CDD7-$CED8` (two VIC raster IRQs/frame drawing six 3-line rainbow bars in top and
  bottom borders with saved/restored VIC/CIA/IRQ state), and `loader/boot_loader.asm`
  (BASIC `SYS 2064` stub, 16 blocks / 4,058 bytes) copies the stage-2 blob to `$C000`
  and jumps there. Krill `loadraw` fast-loads `GAME` into `$0801-$B301` from the
  1541-compatible raw-load config in `loader/krill/loaderconfig.inc` (no decompressor,
  PAL timing). `make package` builds Krill via ca65/ld65, compiles vendored cc1541,
  and builds `build/paradroid_unpacked.d64` (`PARADROID` track 18 + `GAME` track 19+,
  interleave 3; final dir block `00 ff`). `make check` includes packaging + lint
  validation. Verified in VICE from clean reset: border raster bars visible during
  `loadraw`; `$1000` entry RAM `$0801-$B301` matches golden byte-for-byte, entry
  registers/flags match golden (`PC=$1000 A=$37 X=0 Y=$53 SP=$F6`,
  `I=0 C=1 V=0 N=Z=D=B=0`), title/Briefing screens render, and fire starts game intro.
  Stage 2 takes ~11.0 s at 1× PAL (~10.81M cycles with effect; ~8.8 s without it),
  versus ~110 s for stock KERNAL loading `GAME`; boot PRG stage 1 is still stock
  KERNAL (16 blocks). Vendored sources/licences: `third_party/krill-loader/`
  (BSD-3-clause, "Loader by Krill") and `third_party/cc1541/` (MIT).
- Remaining work: Step 7 final verification/handoff. Optional non-blocking follow-up:
  characterize the remaining unknown data blobs (`gfx_0F0B`, `gfx_3EF4`,
  `overlay_data_e75d`, `data_C60D`, `$CB0D-$CBFF`) with VICE coverage/watchpoints
  (documented in `PLAN.md`).

## Critical rules

1. **Never modify or unpack over `paradroid.regen2000proj`.** It contains the
   completed packed loader analysis (labels, comments, region 1).
2. **Keep the golden image immutable.**
   `reference/paradroid_golden_0801_B301.bin` is the source-of-truth runtime image
   (`$0801–$B301`, 43,777 bytes). Do not regenerate it from a later game state.
3. The game **mutates memory after entering `$1000`** (it overwrites `$0801+`, the
   four `$ED` sentinels, zero page, and code/data). Only RAM captured at the first
   `$1000` breakpoint is the golden post-decrunch image. Captures taken at the title
   or Briefing screen are invalid.
4. `r2000_unpack_binary` **clears comments, labels, blocks, and regions** in the
   active project. Only run it on a fresh temporary copy, never on an annotated project.
5. VICE and R2000's live debugger must run the **same binary/memory layout** for PC
   tracking and breakpoints to align. The R2000 TUI currently has the packed original
   project loaded while VICE runs the original packed D64.
6. Avoid dumping large hex/base64 memory blobs through agent tool results. Use direct
   HTTP/JSON-RPC scripts from Bash for bulk reads/writes (see below).
7. R2000 MCP range contract: never pass `start_address` without `end_address`, or
   `start_offset` without `end_offset` (omit both or pass both). Key symbol/block
   operations in overlays by `(region_id, address)` / `offset`.
8. `r2000_batch_execute` is only for **>= 5 independent calls**; inspect every item's
   `status` and inner `error`.
9. `r2000_save_project` can return `-32603 "No active project path"` when a raw file
   is loaded without a `.regen2000proj`. Treat as non-fatal; current permanent
   projects do have active paths and save successfully.
10. Keep temporary/experimental R2000 servers on ports other than 3000 and kill them
    when done.

## Workspace files

| Path | Purpose / status |
|---|---|
| `bin/paradroid.d64` | Original 174,848-byte C64 disk image. Contains one PRG: `paradroid (nb)`, 159 blocks. |
| `paradroid.regen2000proj` | **Original packed project**, fully analyzed. SHA-256 `053d1ee96f87b962ad1d7bbf30de054b05e5413f759e364a3f39e7fa07030601`. Do not alter. |
| `paradroid_unpacked.regen2000proj` | **Analyzed unpacked project** (Steps 3–5 complete: analyzed, scoped, 6 enums, cleaned comments, external assets). SHA-256 `5dcdea6d0f17a5017eb7527310ada2cef9dd9054bec7555d79e2d367d11a2820`. |
| `Makefile`, `tools/build.sh` | Reproducible export → assemble → golden compare → build Krill/cc1541 → package loader/D64 → R2000 `--verify` → lint → output bundle (`make check`). Targets include `export`, `assemble`, `golden`, `package`, `verify`, `lint`, `output`, `clean`. `output/` receives `paradroid.asm`, `paradroid.d64` (copy of `build/paradroid_unpacked.d64`), and R2000 HTML disassembly (`paradroid.html` plus external-asset HTML files). |
| `loader/game_loader.asm` | Relocated `$C000` stage-2 wrapper: Krill install `$C060` + resident `loadraw` `$CCF7`, loads `GAME` to `$0801-$B301`, runs border raster effect `$CDD7-$CED8` during `loadraw`, restores exact golden entry flags (`PLP` status `$25`, final `CLI`) and registers; assembles flat with `64tass -C -b` to `build/paradroid_loader_c000.bin` (3,801 bytes, `$C000-$CED8`). |
| `loader/boot_loader.asm` | BASIC `SYS 2064` boot stub at `$0801` (16 blocks, 4,058 bytes); copies 16 pages from `$0900` to `$C000` and jumps there. |
| `loader/krill/loaderconfig.inc` | Krill's Loader v194 config: 64 target, raw `loadraw` only, no decompressor, 1541-compatible drives only, no NTSC compatibility, small host APIs disabled. |
| `third_party/krill-loader/` | Vendored Krill's Loader v194 source/headers/shared files + full `README` (BSD-3-clause, "Loader by Krill", Copyright 2022 Gunnar Ruthenberg) and `SOURCE.md`. |
| `third_party/cc1541/` | Vendored cc1541 source/licence (MIT) used to create optimized D64 layout; `SOURCE.md` notes origin. |
| `tools/lint_project.py` | Offline integrity/readability checks (hashes, raw image, regions, enums, minimum annotation/comment counts, stale names/artifacts, split-table midpoint guards, build payload/includes, Krill config/licence, loader/Krill binary sizes/embeddings, boot PRG, D64 layout/directory/file byte parity). |
| `README.md` | Concise source map, runtime/region layout, conventions, Krill/cc1541 credit, build/verify/package quick start. |
| `.gitignore` | Ignores Python `__pycache__/`, `*.pyc`, Krill build dir, `build/cc1541`. |
| `reference/paradroid_golden_0801_B301.bin` | Golden VICE RAM dump `$0801–$B301`; 43,777 bytes; SHA-256 `9fa5ba19da8d158f9320c0372f79b98bef325ae50daffc6b52d74da9c3bba43c`. |
| `reference/paradroid_golden_zero_page_stack.bin` | `$0000–$01FF` (512 bytes) at first `$1000` execution. |
| `reference/paradroid_golden_metadata.json` | Capture metadata, entry registers, snapshot info, machine config, sentinels. |
| `reference/paradroid_post_decrunch_1000.vsf` | Copy of VICE MCP snapshot at first `$1000` execution. Original lives at `/root/.config/vice/mcp_snapshots/paradroid_post_decrunch_1000.vsf`. Includes ROMs and disk state. |
| `reference/paradroid_post_decrunch_1000.json` | VICE snapshot metadata. |
| `reference/paradroid_post_decrunch_1000.png` | Headless VICE screenshot at entry (shows BASIC LOAD/RUN sequence). |
| `reference/paradroid_r2000_generic_unpacked.prg` | R2000 Generic unpacker output; 43,779 bytes = 2-byte PRG header `01 08` + 43,777-byte golden payload. |
| `reference/paradroid_unpacker_test_report.json` | R2000 unpacker test result and byte-comparison proof. |
| `opencode.json` | OpenCode MCP config: `regenerator2000` at `http://127.0.0.1:3000/mcp`, `vice` at `http://127.0.0.1:6520/mcp`. |
| `.agents/skills/` | R2000 skills. Actual path is `.agents/skills`, not `.agent/skills` as some docs say. |
| `AGENTS.md`, `PLAN.md` | Persistent context and plan. |

Tool availability verified at handoff:

- Installed: `regenerator2000` `/usr/bin/regenerator2000` (v1.0.0-rc2), `64tass`,
  `cl65`/`ca65`/`ld65` (cc65), `x64sc`/`x64`, `c1541`, `cartconv`, `python3`,
  `gcc`/`cc`, `make`, `perl`.
- Not installed: `acme`. Java/KickAssembler not needed.
- R2000 project default assembler setting is **64tass** (`Tass64`).

## Running services and MCP access

### Regenerator 2000 TUI

- Process seen at handoff: `regenerator2000 --mcp-server bin/paradroid.d64`
  (PID 80007, parent likely the user's terminal). It has the annotated **packed**
  project state loaded despite the launch argument.
- HTTP MCP endpoint: `http://127.0.0.1:3000/mcp` (already configured in `opencode.json`;
  call via `tools.regenerator2000.r2000_*`).
- It is connected to VICE over VICE's binary monitor on `127.0.0.1:6502`.
- Its current cursor/symbols reflect the packed project (`boot_entry`,
  `decrunch_bootstrap`, etc.). `r2000_get_disassembly_cursor` is just the editor cursor,
  not VICE PC.

### VICE

- Command seen at handoff:
  `x64sc -binarymonitor -mcpserver /home/pi/paradroid-decomp/bin/paradroid.d64`.
- Binary monitor: `127.0.0.1:6502` (R2000 and VICE MCP connect here/alongside).
- VICE MCP HTTP: `http://127.0.0.1:6520/mcp` (configured in `opencode.json`; call via
  `tools.vice.vice_*`).
- VICE MCP is a stateless JSON MCP server: a single `POST` with
  `{"jsonrpc":"2.0","id":N,"method":"tools/call","params":{"name":"vice_ping","arguments":{}}}`
  works without a session header. Result JSON is in `result.content[0].text` (a JSON
  string). This makes direct Python/curl calls easy for binary dumps.
- At the end of Step 1, VICE was paused at **PC `$1000`** (first game instruction after
  decrunch) with the temporary checkpoint deleted. Re-check with `vice_ping` and
  `vice_registers_get` before assuming state; the user may have resumed it.
- Snapshot directory: `/root/.config/vice/mcp_snapshots/`.

### Using a separate headless R2000 MCP server

The TUI on port 3000 must stay on the original project while we work on the new one.
Start a fresh headless server on another port (e.g. 3001) against a `.regen2000proj`
copy or the new project:

```bash
regenerator2000 --headless --mcp-server --mcp-port 3001 \
  /home/pi/paradroid-decomp/paradroid_unpacked.regen2000proj \
  >/tmp/opencode/r2000_server.log 2>&1 &
echo $! >/tmp/opencode/r2000_server.pid
```

- `--headless` accepts `.regen2000proj` input only.
- R2000 MCP is streamable HTTP with SSE responses. In Python:
  1. POST `initialize` with `Accept: application/json, text/event-stream`,
     capture `mcp-session-id` response header.
  2. POST `notifications/initialized` with `Mcp-Session-Id`.
  3. POST `tools/call` with `Mcp-Session-Id`; parse lines starting with `data:` from the
     SSE body; each tool result's text is `result.content[0].text` (often a JSON string).
- Kill the temporary server when finished. Do not touch port 3000's TUI process unless
  intentionally switching projects.

### Handy VICE MCP calls / quirks

Tool names in direct HTTP are `vice_ping`, `vice_registers_get`, `vice_memory_read`,
`vice_checkpoint_add`, `vice_autostart`, etc.

- `vice_ping` → `{status,version,build,machine,execution}` (`execution` may be
  `paused` or `running`).
- `vice_memory_read({address:"$0801", size:0xAB01, bank:"ram", encoding:"hex"})`
  - **Always use `bank:"ram"`** to read RAM under BASIC/KERNAL ROM (required for
    `$A000–$BFFF`; use it for all full-image dumps).
  - `size` max is 65,535 bytes.
- `vice_memory_write`, `vice_memory_search`, `vice_memory_compare`, `vice_memory_banks`
  are available.
- `vice_display_screenshot({path:"/abs/path.png", format:"png"})` saves a PNG we can
  inspect with the `read` tool; use this to verify headless VICE screen state.
- `vice_checkpoint_add({start:"$1000", exec:true, stop:true})` → checkpoint number.
  Delete with `vice_checkpoint_delete({checkpoint_num:N})` when done.
- `vice_machine_reset({mode:"hard", run_after:false})` power cycles.
- `vice_autostart({path:"...d64", run:true})` attaches/boots a disk image.
- After a reset/autostart while R2000 is attached, VICE may remain paused; call
  `vice_execution_run()` to actually resume. Poll `vice_ping` + `vice_registers_get`
  every ~0.25s when waiting for a breakpoint.
- `vice_execution_run()` can return OK while the UI is still catching up; a short
  real sleep then re-check is more reliable than assuming one call means running.
- `vice_frame_advance` requires the emulator to be in a state the MCP server considers
  stopped; it can fail with `"Emulator is not stopped. Stop it first..."` even if ping
  recently said paused. Prefer `vice_execution_run` + sleep for resuming.
- `vice_cycles_stopwatch({action:"reset"|"read"|"reset_and_read"})` can prove execution
  actually advanced.
- `vice_snapshot_save({name, description, include_roms:true, include_disks:true})`
  stores `/root/.config/vice/mcp_snapshots/<name>.vsf`.
- `vice_snapshot_load`, `vice_snapshot_list`, `vice_snapshot_delete` exist. The tool has
  no rename; delete and re-save to rename.
- `vice_registers_get` returns `{PC,A,X,Y,SP,N,V,B,D,I,Z,C}` (decimal values).
- VICE MCP also has coverage (`vice_coverage_start/stop/read`), watchpoints
  (`vice_watch_add`), run-until (`vice_run_until`), disassemble, backtrace, keyboard,
  joystick, disk, sprite, VIC-II/CIA/SID tools.

### Reading `.regen2000proj` files directly

Project Format v2 is JSON. Important keys: `origin`, `raw_data_base64`, `blocks`,
`labels`, `annotations`, `enums`, `settings`, `cursor_address`, `version`.
`raw_data_base64` is **gzip-compressed**. To get the raw binary:

```python
raw = gzip.decompress(base64.b64decode(proj["raw_data_base64"]))
```

`labels` in the file stores persisted/user labels keyed by `@<offset hex>` or `$<zp hex>`;
auto labels are regenerated on load and are not stored there.

## R2000 documentation cheat sheet

Docs root: **`/home/pi/regenerator2000/docs/`**.

Most relevant files already reviewed:

- `unpacker.md` — built-in 6502 sandbox unpacker
- `assemblers.md` — supported assemblers, directives, `--verify`
- `install.md` — formats, CLI flags
- `mcp.md` — MCP transport, tools, resources
- `debugger.md` — native VICE binary-monitor debugger
- `blocks.md` — block types, scopes, splitters, address regions, addressing quirks
- `analysis.md` — auto-analyzer, label prefixes, cross-ref badges
- `settings.md` — program/document settings
- `faq.md` — common failures (`--verify`, VICE monitor, unpacker, etc.)
- `presentation/transmission64_2026.md` — end-to-end workflow summary/examples

### CLI

```text
regenerator2000 [OPTIONS] [FILE]

--headless                 no TUI; input must be .regen2000proj
--export-asm <PATH>        export assembly source (headless accepts .regen2000proj only)
--export-html <PATH>       interactive HTML disassembly
--export-lbl <PATH>        export VICE .lbl symbols
--import-lbl <PATH>        import VICE .lbl symbols
--assembler <NAME>         64tass | acme | ca65 | kick
--verify                   implies --headless; export + assemble + byte-compare for all
                           available assemblers in PATH
--mcp-server               HTTP MCP server (default port 3000)
--mcp-port <PORT>
--mcp-server-stdio         headless stdio MCP
--vice <HOST:PORT>         auto-connect to VICE binary monitor (e.g. localhost:6502)
```

`--verify` example:

```bash
regenerator2000 --verify paradroid_unpacked.regen2000proj
```

It skips assemblers missing from `PATH` as long as at least one runs. `64tass` and
`cl65`/`ca65` are installed here, so `--verify` should exercise both.

### Supported assembler commands/directives

| Assembler | Build command | Notes |
|---|---|---|
| 64tass | `64tass -C -o output.prg input.asm` | Recommended primary. Case-sensitive, `.block`/`.bend` scopes. |
| ACME | `acme -f cbm -o output.prg input.asm` | Not installed; **does not support scopes** (omitted on export). |
| KickAssembler | `java -jar KickAss.jar input.asm` | Needs JRE; `KICKASS_JAR` for verify. Not needed. |
| ca65 (cc65) | `cl65 -t c64 -C c64-asm.cfg -o output.prg input.asm` | Installed; `.proc`/`.endproc` scopes. Stock `c64-asm.cfg` works for origin `$0801`; custom cfg needed for other origins. |

Other syntax facts if needed:

- 64tass `.fill`, `.byte`, `.word`, `.binary`, `.logical/.endlogical`;
  local labels use `_`; forced absolute width `@w`.
- ca65 `.res`, `.byte`, `.word`, `.incbin`, `.org`/`.reloc`; local labels `@`;
  forced abs `a:`, forced zp `z:`; escode requires `.macpack cbm`.
- 64tass `.encode`/`.enc "none"` for PETSCII, `.enc "screen"` for screencode.
- KickAssembler uses `//` comments; ACME uses `!byte`/`!word`/`!fill`/`!binary`.

### `--verify` failure causes

- Symbol scoping: local labels resolving under a different global scope.
- Relative branch out of range (-128/+127) expanding to a long jump.
- 2-byte BRK padding: set Document Settings **BRK single byte** / **Patch BRK** as needed.
- Any mismatch after edits: inspect first byte diff; do not proceed without restoring
  byte-exact parity.

### Unpacker facts (`unpacker.md`)

- UI: File → Unpack Binary...; MCP: `r2000_unpack_binary`.
- Arguments: `entry_point`, `return_address` (default C64 `$0800`),
  `depacker_address`, `max_instructions` (default 50,000,000).
- Emulates C64 PLA `$00/$01` banking exposing RAM under `$A000`, `$D000`, `$E000`.
- Tracks RAM writes; stops when execution jumps into newly written code.
- 26 built-in packer families plus Generic fallback for unknown packers.
- On our temporary copy the result was:
  ```text
  Unpacked [Generic]: $0801-$B301 (43777 bytes), entry=$1000, dep=$0384,
  exit=written_code($1000), bounds=(start=write_diff, end=write_diff, entry=exit_pc),
  427509 instructions
  ```
- Post-unpack entropy: `6.522879123687744`.
- The unpacker left a user label `start` at `$1000`; all previous packed-project
  annotations were cleared.

### Native VICE debugger (`debugger.md`)

- R2000 speaks VICE's **Binary Monitor Protocol** (default port 6502), not the plain
  text monitor (port 6510).
- Start `x64sc -binarymonitor ...`; connect with `regenerator2000 --vice localhost:6502 <same file>`.
- Features: live PC disassembly, CPU regs + stack, vectors + VIC-II/CIA/6510 chips,
  breakpoints (F2), watchpoints (F6, cycle W/R/RW), run-to-cursor (F4), step (F7/F8),
  continue (F9), memory dump (`m`), change highlighting.
- R2000 **and VICE must run the identical binary** for PC alignment.
- A separate VICE MCP is optional (it is what we have now) and adds scripted RAM
  dump/snapshot/input/coverage automation.

### File formats (`install.md`)

- `.prg`, `.d64/.d71/.d81` (PRG picker), `.t64`, `.crt`, `.dis65`.
- `.vsf`: C64 VICE snapshot; R2000 extracts full 64 KB `C64MEM` RAM (+ `$8000` generic
  cartridge ROM if present) and sets PC as entry point. Useful for validation, though
  the clean raw image at `$0801–$B301` is better for source export.
- `.bin`/`.raw`: raw headerless binary; on import asks System, Format, Origin, Entry Point.
- `.regen2000proj`: Project Format v2 (binary, blocks, labels, comments, regions,
  scopes, enums, bookmarks, settings).

### Block types / organization (`blocks.md`, `analysis.md`, `settings.md`)

- Block types: `Code` (fixed) / flow-disassemble (`d`), `Byte`, `Word` (numeric only),
  `Address` (16-bit pointers/jump tables, creates labels/xrefs), `PETSCII`,
  `Screencode`, split `Lo/Hi Address` (`<`), `Hi/Lo Address` (`>`), `Lo/Hi Word` (`,`),
  `Hi/Lo Word` (`.`), `External File` (`shift+e`, emits separate `.bin` include),
  `Undefined`.
- Never use `Word`/`Lo/Hi Word`/`Hi/Lo Word` for pointer/jump/RTS tables; use
  `Address`/`Lo/Hi Address`/`Hi/Lo Address` and symbolic offset as needed.
- Split `Lo/Hi` / `Hi/Lo` tables: always insert a **splitter** (`|`) between adjacent
  split tables; otherwise auto-merge corrupts midpoint pairing. Adding a line comment
  inside an Address/Word table also splits it.
- `PHA/PHA/RTS` (target-1) dispatch tables: classify as address table type, then apply
  `r2000_set_symbolic_offset(offset:-1, scope:"operand")`.
- Scopes (`r`) wrap blocks in native scope directives for local labels (64tass/ca65/kick;
  not ACME). External references use `scope.label` (64tass/kick) or `scope::label`
  (ca65). ca65 is single-pass: external jumps into a scope require the target label
  defined before jump.
- Immediate pointer loads `#<`/`#>` linked via `r2000_set_immediate_format`; preserves
  3-byte absolute instructions targeting ZP via **Preserve long bytes** setting
  (`@w`/`a:`/`.abs`/etc.).
- Address Regions (relocated/non-addressable) map file offsets to a different runtime
  origin, emit pseudo-PC directives, optional pre-label, isolation flags, target pins.
  Base+offset vs runtime address keying required in MCP calls.
- System labels (`KERNAL_*`, hardware names) are built in for C64; system side comments
  show hardware descriptions. Analyzer never overwrites user labels/comments.
- Auto-label prefixes: `s_` subroutine, `j_` jump, `b_` branch, `r_` return stub
  (lands on RTS/RTI), `e_` external jump, `a_` absolute, `f_` indexed field, `p_`
  indirect pointer, `zpa_`/`zpf_`/`zpp_` zero-page. Xref badges: `[R]`, `[W]`,
  `[R/W]`, `[C]` call, `[J]` jump/branch, `[O]` offset immediate/address-table.
- `r2000_toggle_splitter`, `r2000_disassemble` (flow), `r2000_set_data_type`,
  `r2000_set_comment`, `r2000_set_label_name`, `r2000_set_symbolic_offset`,
  `r2000_add_scope`, enum tools, region tools, search/navigation tools.
- Document settings include assembler target, target system, Auto-generate
  Labels & Cross-refs, Preserve long bytes, BRK single byte/Patch BRK, illegal opcodes,
  text limits, bytes/words per line, fill run threshold (default 8).
- `External File` blocks can peel large graphics/sprite/charset/screen blobs out of
  assembly into separate `.bin` includes—useful later for keeping source readable.

## Paradroid technical facts learned

### Packed-file layout

Filename loaded by R2000: `paradroid.d64`; C64; origin `$0801`; packed size 40,308
bytes (`$0801–$A574`); entropy 6.83365.

| File offsets | Physical addresses | Meaning |
|---|---|---|
| 0–15 | `$0801–$0810` | BASIC line 1999 `SYS 2065 NB`, next-line ptr `$080F`, line num 1999, tokenized text, `$0000` end marker. Side comment `1999 SYS 2065 NB` at `$0801`. |
| 16–27 | `$0811–$081C` | Boot stub `boot_entry`: 5 NOPs (`$0811–$0815`), `LDA #$36` (`$0816`), `STA $01` (`$0818`), `JMP $A4CB` (`$081A`). `$01=$36` banks out BASIC ROM, KERNAL+I/O on. |
| 28–40137 | `$081D–$A4CA` | Packed stream `packed_game_payload` (40,110 bytes), RLE marker `$ED`, read backwards from `$A4CA`. Starts with `ED ED ED`. Last byte `$A4CA` = `rle_stream_end` (`p` target; initial source cursor). |
| 40138–40170 | `$A4CB–$A4EB` | Base loader `decrunch_bootstrap` (old `j_A4CB`), 33 bytes; internal loop `copy_stub_loop` at `$A4E0`. |
| 40171–40305 | `$A4EC–$A572` | Relocated stub source `decrunch_stub_src` (R1 pre-label), 135 bytes: 31-byte restore data `$0334–$0352` (`restore_0801_data`) + decrunch code `$0353–$03BA`. |
| 40306–40307 | `$A573–$A574` | 2 trailing unreferenced bytes `$33 $59`, overwritten during unpack. |

### Decrunch process (exact behavior)

1. Boot stub sets `$01=$36` and jumps `$A4CB`.
2. Loader at `$A4CB`:
   - `SEI`
   - sets ZP `$14/$15 = $7080` (initial value for shared game work pointer; likely dead
     because game entry clears ZP `$02–$FF` before use)
   - sets `$FC/$FD = $A4CA` (compressed stream end pointer)
   - `Y=0`, `X=$87` (135), copies `$A4EC–$A572` → `$0334–$03BA` via 1-based indexed loop
     (`LDA decrunch_stub_src-1,X`, `STA restore_0801_data-1,X`)
   - `JMP $0384`
3. Relocated stub at runtime `$0334–$03BA`:
   - Region 1 `decrunch_stub_overlay` in packed project: file `[40171, 40306)`, physical
     `$A4EC–$A572`, runtime origin `$0334`, kind `relocated`, pre-label
     `decrunch_stub_src`, `disallow_inward=false`, `disallow_outward=false`.
   - `$0353 decrunch_rle_handler` (old `decrunch_rle`): on `$ED`, read repeat count
     (`rle_read_count` `$035A`; stored in ZP `$FF zp_rle_repeat_count`) and value
     (`rle_read_value` `$0365`); value `$ED` jumps `$039A` finish; else writes value
     count times (`rle_write_loop` `$036B`, decrement `rle_dec_count` `$0379`).
   - `$0384 decrunch_literal_loop` (old `decrunch_loop`): reads literal from
     `(zp_ptr_decrunch_src_lo),Y` (`$FC/$FD`) and stores descending from `$B301`;
     `$ED` marker branches to `$0353`; ZP `$FD` borrows on Y wrap; shared tail at
     `$037D decrunch_next_byte`.
   - Output destination is self-modified: base `$B301` (`DECRUNCH_OUTPUT_BASE`), low byte
     in `X`, high byte in operand at `$036D` (`smc_rle_write_dst_hi`) and `$038C`
     (`smc_literal_sta_dst_hi`), decremented at `$0373/$0376/$0392/$0395` on X wrap.
   - Decoded RLE output fills **`$0820–$B301` = 43,746 bytes**, first written at `$B301`,
     descending to `$0820`; end sequence terminates so `$0801–$081F` is not written by
     RLE (or overwritten afterward).
   - `$039A decrunch_finish` (old `decrunch_done`): `LDX #$1F`; loop `restore_0801_loop`
     (`$039C`) copies 31 bytes from `$0333,X` (`restore_0801_data-1,X` = `$0334-$0352`)
     to `$0800,X` (`RESTORE_0801_BASE`, anchor `$0800`; X=1..31 writes `$0801–$081F`).
     Loads `A=#$ED` and writes four sentinels:
     `$33C6`, `$8977`, `$8F21`, `$B07C` (`decrunch_sentinel_33C6`, `_8977`, `_8F21`,
     `_B07C`). Then `LDA #$37; STA $01` (default memory map), `CLI`, `JMP $1000`
     (`game_entry_1000` in packed project).
4. Final runtime image: `$0801–$B301`, 43,777 bytes. Entry `$1000`.

### Packed-project analysis record

`paradroid.regen2000proj` final state (from r2000-analyze-program workflow):

- Blocks (10): Address 1, Word 2, Byte 4, Code 3.
- Region: ID 1 `decrunch_stub_overlay` (details above).
- Routines (5):
  - `$0811` `start` → `boot_entry`
  - `$A4CB` `j_A4CB` → `decrunch_bootstrap`
  - `$0353` R1 `decrunch_rle` → `decrunch_rle_handler`
  - `$0384` R1 `decrunch_loop` → `decrunch_literal_loop`
  - `$039A` R1 `decrunch_done` → `decrunch_finish`
- Internal branch labels: `copy_stub_loop` `$A4E0`, `rle_read_count` `$035A`,
  `rle_read_value` `$0365`, `rle_write_loop` `$036B`, `rle_dec_count` `$0379`,
  `decrunch_next_byte` `$037D`, `restore_0801_loop` `$039C`.
- Data/SMC/external labels:
  - ZP: `zp_cpu_port` `$0001`, `zp_ptr_work_lo/hi` `$0014/$0015`,
    `zp_ptr_decrunch_src_lo/hi` `$00FC/$00FD`, `zp_rle_repeat_count` `$00FF`.
  - R1 SMC: `smc_rle_write_dst_hi` `$036D`, `smc_literal_sta_dst_hi` `$038C`.
  - Base: `RESTORE_0801_BASE` `$0800`, `basic_program_end` `$080F`,
    `game_entry_1000` `$1000`, `decrunch_sentinel_33C6` `$33C6`,
    `ptr_decompressed_game_7080` `$7080`, `decrunch_sentinel_8977` `$8977`,
    `decrunch_sentinel_8F21` `$8F21`, `rle_stream_end` `$A4CA`,
    `decrunch_sentinel_B07C` `$B07C`, `DECRUNCH_OUTPUT_BASE` `$B301`.
  - `packed_game_payload` `$081D`; R1 pre-label `decrunch_stub_src` `$0334`
    (physical `$A4EC`); restore data label `restore_0801_data` R1 `$0334`.
- 33 user labels total, zero Auto labels remaining at completion; 29 line comments,
  61 side comments; saved successfully.
- Early attempts to save before an active project path existed returned `-32603
  No active project path`; final saves succeeded. Not an issue now.

### Golden runtime state (from VICE, first `$1000` execution)

- Captured by hard-reset original D64 + exec checkpoint `$1000`; stopped before any
  game instruction executes. Temporary checkpoint deleted.
- Entry registers: `PC=$1000`, `A=$37`, `X=$00`, `Y=$53`, `SP=$F6`, flags:
  `N=0,V=0,B=0,D=0,I=0,Z=0,C=1`.
- Sentinels at `$33C6`, `$8977`, `$8F21`, `$B07C` all `$ED` at this point.
- Golden first bytes:
  - `$0801`: `28 08 80 70 70 70 70 70 70 70 70 70 70 70 a0 a0 a0 a0 10 10 e0 70 10 10 70 70 10 10 10 00 04 43 ...`
  - `$1000`: `78 a9 24 85 01 a0 fe a9 00 99 01 00 88 d0 f8 a2 00 a0 40 86 b2 84 b3 ...`
    (`SEI; LDA #$24; STA $01; LDY #$FE; LDA #$00; STA $0001,Y; DEY; BNE ...` — clears ZP `$02–$FF` before use; `$01=$24` here).
- Later runtime states are mutated by the game: title screen appears with
  `PARADROID — BY ANDREW BRAYBROOK`; without input it advances to Briefing screen
  (game changed `$0801`, `$1000`, sentinels, etc.). Do not use post-entry RAM as the
  unpacked source image.

### R2000 Generic unpacker test (Step 2)

On a temporary copy of original project, `r2000_unpack_binary` (auto args) succeeded:

- `Unpacked [Generic]: $0801-$B301 (43777 bytes), entry=$1000, dep=$0384,
  exit=written_code($1000), bounds=(start=write_diff, end=write_diff, entry=exit_pc),
  427509 instructions`
- Binary CRCs/hash matched golden payload:
  - `raw_data` after unpack = 43,777 bytes; SHA-256 `9fa5ba19...3bba43c` identical.
  - `binary://main` resource = 43,779 bytes: header `01 08` + golden payload.
  - All four sentinels `$ED`.
- The fresh project after unpack had 23 base blocks, 1 user label `start` at `$1000`,
  0 comments, 0 regions; 1,016 symbols visible via MCP after load (auto labels + `start`).
  `cursor_address=0x1000`, `settings.assembler="Tass64"`, `auto_analyze=true`,
  `raw_data_base64` gzip-compressed in project JSON.

### New unpacked project

`paradroid_unpacked.regen2000proj` is saved and fully analyzed (Step 3 complete):

- origin 2049 (`$0801`), size 43,777, entropy 6.5228791, C64.
- Embedded raw image exactly equals golden reference.
- Entry point renamed `start` → `game_entry` at `$1000`; RESET alternate entry
  `game_reset_entry` at `$1078`; main loops `attract_game_state_machine` `$10D3` and
  `game_loop_frame_sync` `$142E`.
- 102 classified blocks (after Step 5 asset conversion): Code 9, Byte 61,
  Screencode Text 22, Address 3, Lo/Hi Address 2, Hi/Lo Address 1, PETSCII Text 1,
  External File 3; 0 Undefined.
- 3 relocated Address Regions: id 1 `kernal_overlay_src` `[30719,38911)` `$8000–$9FFF`
  → runtime `$E000–$FFFF`; id 2 `data_bank_C000` `[38911,43007)` `$A000–$AFFF`
  → runtime `$C000–$CFFF`; id 3 `sound_overlay_0500` `[43007,43775)` `$B000–$B7FF`
  → runtime `$0500–$07FF`.
- 1,454 symbols on load: 884 User, 570 Auto (all allowed `b_`/`j_`/`r_`); 0 Auto
  Subroutine and 0 analyzable Auto data labels remain. (5 synthetic artifact labels
  were removed during Step 5 polish.)
- 5,141 comments (695 line, 4,446 side); all stale pre-rename Auto names updated.
- Step 5 structuring: 170 routine scopes (`scope` annotations), 6 enums
  (`PlayerMode`, `SoundCommand`, `SoundEvent`, `VicLayout`, `ConsoleState`,
  `KeyCode`) with 87 immediate `enum_usage` sites, External File assets at
  `$4C00-$50FF` (20 sprites), `$5400-$68FF` (sprite bank), and merged charset
  `$7000-$7FFF`; key routine headers and sound/artifact comments reviewed. Final
  polish normalized 40 SoundEvent side comments (clearing 21 duplicate STA
  comments), replaced 38 stale `symbol/$hex` pairs with named labels where available,
  and removed 21 tautological side comments; project description populated.
- SHA-256 `5dcdea6d0f17a5017eb7527310ada2cef9dd9054bec7555d79e2d367d11a2820`.
- Do not run `r2000_unpack_binary` on it (would clear analysis).
- `build/paradroid.asm` / `build/paradroid.prg` 64tass export/assembly baseline:
  payload byte-identical to golden; both 64tass and ca65 `--verify` pass. Export
  generates `build/paradroid_4c00_50ff.bin`, `build/paradroid_5400_68ff.bin`, and
  `build/paradroid_7000_7fff.bin` alongside the asm; keep them with the asm.
- Split-table xref cache can be rebuilt with `r2000_set_data_type` using the same
  type if comments are moved; avoid comments at split-table midpoints.

## Skills and subagent notes from prior session

- Workspace has `.agents/skills/r2000-analyze-{program,basic,blocks,routine,symbol}/SKILL.md`.
- Docs mention `.agent/skills` and persona `.agent/agents/r2000_cbm_principal_swe.md`,
  but actual directory is `.agents/skills/`; the persona file does not exist.
- The available harness subagent type was `general` (plus `explore`). Prior session
  invoked `general` with the instruction:
  > You are already running as the `r2000-cbm-principal-swe` subagent; do NOT read
  > `.agent/agents/r2000_cbm_principal_swe.md`.
  and redirected them to `.agents/skills/<skill>/SKILL.md`.
- The orchestrator skill says the main agent should only call metadata/persistence
  tools and delegate raw disassembly/byte inspection to workers. This was followed
  for the packed workflow; workers can use R2000 MCP and shell for independent checks
  when needed.
- Prior analysis waves used 4 parallel workers for block slices (inclusive byte offsets;
  >4 KB threshold), Wave 2A entry anchors, Wave 2B leaf-first routine order, and Phase 3
  symbol pair clustering. Save after phases; audit remaining auto labels.
- For the unpacked project, remember its image already has `start` at `$1000`,
  auto blocks/symbols from R2000 unpack pass, no BASIC stub (first bytes are game data).
  Phase 1A BASIC decoding does not apply; full routine/symbol/block analysis still does.

## Step 6 completion + Krill fastloader / Step 7 handoff

Steps 3–7 are complete: full R2000 analysis, 64tass roundtrip baseline, source
structuring/readability, runnable unpacked loader/packaging, and the Krill's Loader
fast-disk-loader integration with VICE verification. `paradroid_unpacked.regen2000proj`
remains the source of truth. Do not re-run the unpacker or touch the
packed/original reference files. Optional non-blocking follow-up remains the unknown
data-blob characterization noted in `PLAN.md`.

### Current live state at handoff

- Headless R2000 MCP on port `3001` is running (PID 61191) with
  `paradroid_unpacked.regen2000proj` loaded and saved. Helper client is saved
  permanently at `tools/r2000_client.py`:
  ```bash
  python3 tools/r2000_client.py --port 3001 call r2000_get_binary_info '{}'
  python3 tools/r2000_client.py --port 3001 call r2000_save_project '{}'
  ```
- VICE is running as `x64sc -binarymonitor -mcpserver bin/paradroid.d64`
  (binary monitor `6502`, MCP `6520`). At handoff it has been restored to the golden
  snapshot `paradroid_post_decrunch_1000` (PC `$1000`, original packed disk attached,
  `WarpMode=0`, no checkpoints). To test the unpacked D64 use
  `vice_machine_reset({"mode":"hard","run_after":false})` +
  `vice_autostart({path:"build/paradroid_unpacked.d64", run:true})`; set
  `vice_machine_config_set({"resources":{"WarpMode":1}})` during load tests for
  faster wall-clock testing (stage 2 is ~11.0 s at 1× PAL with raster effect), then
  restore `WarpMode=0`.
  Use `vice_snapshot_load({name:"paradroid_post_decrunch_1000"})` to return to the
  golden state afterward (snapshot includes original disk state).
- Port `3000` TUI is not running; it was not needed for the headless workflow.
- If the server must be restarted:
  ```bash
  nohup regenerator2000 --headless --mcp-server --mcp-port 3001 \
    /home/pi/paradroid-decomp/paradroid_unpacked.regen2000proj \
    >/tmp/opencode/r2000_server.log 2>&1 &
  ```
- Build files exist: `build/paradroid.asm` (925,237 bytes, 12,920 lines),
  external include binaries `paradroid_4c00_50ff.bin`, `paradroid_5400_68ff.bin`,
  `paradroid_7000_7fff.bin`, `build/paradroid.prg` (43,779 bytes incl. load header,
  SHA-256 `bbac3338ad6f8255642bb211df8bad3dc452591d8407b423c9cf637443de59ef`),
  `build/krill_install_c64.bin` (3,223 bytes), `build/krill_resident_c64.bin`
  (224 bytes), `build/paradroid_loader_c000.bin` (3,801 bytes at `$C000-$CED8`),
  `build/paradroid_boot.prg` (4,058 bytes / 16 blocks incl. load header), and
  `build/paradroid_unpacked.d64` (174,848 bytes, two-file disk `PARADROID` +
  `GAME`). `build/cc1541` is a rebuilt helper binary (ignored by git).
  Regenerate/verify/package everything with:
  ```bash
  make check          # or: tools/build.sh check
  make package        # or: tools/build.sh package
  ```
  Individual `tools/build.sh` targets: `export`, `assemble`, `golden`, `package`,
  `verify`, `lint`, `output`, `clean`. `--verify` passes byte-identically for both
  installed assemblers (64tass and ca65), 43,777 bytes. Keep this green at every
  milestone.

### Krill fastloader packaging notes / verification record

- `loader/game_loader.asm` → `build/paradroid_loader_c000.bin` (`64tass -C -b`):
  wrapper at `$C000` sets `$01=$37`, `$BA=8`, calls Krill install at `$C060`, then
  sets `$BA=8` and calls resident `loadraw` at `$CCF7` with X/Y -> zero-terminated
  `"GAME"`. Krill's raw loader loads the game PRG into `$0801-$B301`. Wrapper then
  sets `$01=$37`, builds exact P via `LDA #$25; PHA; PLP` (C=1,I=1,B/D/V/N/Z=0),
  `LDX #$F6; TXS`, `LDA #$37; LDX #0; LDY #$53`, `CLI`, `JMP $1000`. Result:
  `PC=$1000 A=$37 X=0 Y=$53 SP=$F6` and `N=0 V=0 B=0 D=0 I=0 Z=0 C=1` exactly.
- Krill config `loader/krill/loaderconfig.inc`: `DECOMPRESSOR=NONE`,
  `LOAD_COMPD_API=0`, `LOAD_RAW_API=1`, `ONLY_1541_AND_COMPATIBLE=1`,
  `NTSC_COMPATIBILITY=0` (PAL), all optional save/uninstall/fileexists/memdecomp/
  loadto/endaddr/close APIs disabled, `INSTALL=$C060`, `RESIDENT=$CCF7`, `ZP=$E0`.
  Build outputs `build/krill_install_c64.bin` (3,223 bytes) and
  `build/krill_resident_c64.bin` (224 bytes); full upstream README/licence and
  source vendored under `third_party/krill-loader/`.
- Border raster effect in `loader/game_loader.asm` at `$CDD7-$CED8`: enabled by
  `raster_on` just before Krill `loadraw`, disabled by `raster_off` afterward. Saves
  `$0314/$0315`, `$D011`, `$D01A`, `$D020`; masks/clears CIA1 IRQs; enables VIC raster
  IRQ at line 24; handler at `$CE5B` chains top (line 24) and bottom (line 256)
  raster IRQs, drawing 6 bars of 3 scanlines in each border by polling `$D012` with
  a 16-entry scrolling colour palette (bottom offset 3). Handler relies on KERNAL
  `$FF48` prologue having saved A/X/Y (does not double-push) and restores them before
  RTI. Teardown restores saved VIC/IRQ state and KERNAL timer A mask `$81`.
- `loader/boot_loader.asm` → `build/paradroid_boot.prg`: BASIC line 10 `SYS 2064`
  at `$0801`, copy loop at `$0810` copies 16 pages from `$0900` (embedded stage-2
  loader image) to `$C000`, `JMP $C000`. Loading `GAME` overwrites `$0801-$B301`
  including stub; `game_entry` later overwrites the loader at `$C000` via
  `data_bank_C000_src` copy. Stage-1 boot PRG is 16 blocks loaded by stock KERNAL.
- D64 built by vendored `third_party/cc1541/cc1541.c` (MIT) via
  `tools/build.sh package`: disk name `PARADROID UNPK`/ID `01`, files `PARADROID`
  at track 18 sector 2 (16 blocks, interleave 10) and `GAME` on track 19 (sector 1
  with the 16-block boot, 173 blocks, interleave 3 for Krill's native raw loader).
  Final directory block starts `00 ff` and there are 2 directory entries (both Krill
  requirements). `build.sh` compiles cc1541 to `build/cc1541` with `$CC` (default `cc`).
- Timing measured in VICE PAL: stage 2 from `$C000` to `$1000` = 10,810,935 cycles
  (~11.0 s at 1× with border raster effect; 8,673,217 cycles / ~8.8 s without it);
  stage-1 stock-KERNAL boot PRG was ~3 s wall with VICE autostart warp and is the
  remaining slow portion on real hardware (16 blocks). Stock KERNAL loading the
  173-block `GAME` previously took ~110 s at 1×.
- Verified via VICE MCP (clean hard reset + autostart of `build/paradroid_unpacked.d64`):
  screenshots during loadraw show animated rainbow raster bars in top/bottom borders;
  `$0314/$0315` restored to `$EA31` and VIC border restored before entry; breakpoint
  `$1000` entry RAM `$0801-$B301` == golden byte-for-byte (SHA-256
  `9fa5ba19...3bba43c`), registers/flags exact as above; continuing reaches title
  screen `PARADROID — BY ANDREW BRAYBROOK` and Briefing screen; joystick port 2 fire
  started the game intro (`Game on!`). VICE restored afterward to golden snapshot
  `paradroid_post_decrunch_1000` with original packed disk and `WarpMode=0`.

### Project stats / structure to work from

- 102 blocks (0 Undefined): Code 9, Byte 61, Screencode Text 22, Address 3,
  Lo/Hi Address 2, Hi/Lo Address 1, PETSCII Text 1, External File 3.
- 3 Address Regions: id 1 `kernal_overlay_src` `[30719,38911)` `$8000–$9FFF`→`$E000–$FFFF`;
  id 2 `data_bank_C000` `[38911,43007)` `$A000–$AFFF`→`$C000–$CFFF`;
  id 3 `sound_overlay_0500` `[43007,43775)` `$B000–$B7FF`→`$0500–$07FF`.
- 195 documented routine entry points (7 Wave-2A anchors + 188 Wave-2B entries);
  entry labels include `game_entry` `$1000`, `game_reset_entry` `$1078`,
  `attract_game_state_machine` `$10D3`, `game_loop_frame_sync` `$142E`,
  IRQ stages `irq_raster_stage0_5b` `$6EC0`, `irq_raster_stage1_76` `$6F04`,
  `irq_raster_stage2_f6` `$6F4C`, `irq_raster_stage3_fe` `$6FC0`, `nmi_rti_stub`
  `$6FE9`, overlay routines in region 1, sound driver in region 3.
- 1,454 symbols: 884 User + 570 Auto (only allowed `b_`/`j_`/`r_` Auto labels remain);
  0 Auto Subroutine / 0 analyzable Auto data labels.
- 5,141 comments: 695 line, 4,446 side; stale pre-rename names cleaned.
- Step 5 results: 170 `scope` annotations, 6 project enums with 87 `enum_usage`
  annotations, External Files at `$4C00-$50FF`, `$5400-$68FF`, `$7000-$7FFF`;
  0 stale pre-rename Auto tokens or synthetic artifact labels remain.
- `tools/lint_project.py` encodes these invariants (hash/raw parity, regions,
  external ranges, enum set, minimum annotation/comment counts, project description,
  stale-token/artifact checks, split-table midpoint guards at `$0D14`/`$F110`, build
  payload/includes). Update its minimums if future edits intentionally remove
  comments/annotations; the lint uses floors, not exact comment counts.

### Step 5 notes / cautions

- 170 of 195 documented routines are scoped. The remaining 25 are intentionally
  unscoped because another routine references a label inside them; R2000's current
  64tass/ca65 scope export breaks external references to scope-local labels
  (`label` + next-line `.block` for 64tass, forward `scope::label` for ca65).
  Scoping additional routines requires first eliminating/sharing those cross-scope
  internal-label references.
- External File blocks move their labels to the external-label constant table and
  replace bytes with `.binary "..."` includes; keep the generated `.bin` files next
  to `build/paradroid.asm`.
- **Split-table pitfall learned the hard way:** comments at the midpoint of a split
  address table split R2000's pairing and create bogus xrefs. The two critical tables
  are already fixed:
  - Region 1 `deck_map_ptr_lo/hi` `$F100–$F11F` (single block-start side comment at
    `$F100`, no midpoint comment at `$F110`; labels both halves retained).
  - Base `screen_row_base_hi/lo` `$0CFB–$0D2C` (single block-start line comment at
    `$0CFB`, no midpoint comment at `$0D14`; labels both halves retained).
  Do not add midpoint comments there. If comment edits leave stale `[O]` xrefs, call
  `r2000_set_data_type` on the same range with its existing type (`lo_hi_address` /
  `hi_lo_address`) to rebuild xref pairing; empty `comment:""` removes a comment.
- R2000 MCP rules that matter: pass both bounds for range args; use `region_id`/`offset`
  for region items; `r2000_batch_execute` only for >=5 independent calls and inspect
  per-item status/inner errors; never call `r2000_unpack_binary` on this project.
- Subagent rule if delegating: available type `general`; include the guard
  `You are already running as the r2000-cbm-principal-swe subagent; do NOT read .agent/agents/r2000_cbm_principal_swe.md.`
  and point to `.agents/skills/<skill>/SKILL.md` (actual directory has `s`).
  Prior workers were batched efficiently (multiple related routines/symbol clusters
  per worker, max 4 concurrent); after a VM crash an old subagent auto-resumed, so
  check session/job status and interrupt stale sessions if parallel work seems off.

## Quick-check commands

```bash
# Verify immutable reference/project identities
sha256sum paradroid.regen2000proj paradroid_unpacked.regen2000proj \
  reference/paradroid_golden_0801_B301.bin reference/paradroid_r2000_generic_unpacked.prg

# Check services/ports (read-only)
ss -ltnp | grep -E ':(3000|3001|6502|6520)\b' || true

# VICE MCP ping via HTTP (one-shot)
curl -sS -X POST http://127.0.0.1:6520/mcp \
  -H 'Content-Type: application/json' \
  -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"vice_ping","arguments":{}}}'

# Rebuild/verify/package everything (Krill + loader + D64 included in lint)
make check

# Inspect packaged D64 directory (c1541/cc1541 display/raw bytes verified by lint)
c1541 -attach build/paradroid_unpacked.d64 -list
# or: build/cc1541 build/paradroid_unpacked.d64

# Verify vendored cc1541 compiles standalone
${CC:-cc} -std=c99 -O2 -o build/cc1541 third_party/cc1541/cc1541.c
```

See `PLAN.md` for the intended next steps and acceptance criteria.
