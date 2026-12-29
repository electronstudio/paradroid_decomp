;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
;
; Paradroid unpacked-build faster loader (stage 2, relocated to $C000)
;
; Uses Krill's Loader (BSD 3-clause, "Loader by Krill") to install a 1541
; fast-loader routine and load "GAME" into $0801-$B301, then restores the
; original decruncher entry state and jumps to $1000. While Krill's loadraw
; transfers the game, a VIC raster IRQ chain draws animated rainbow bars in
; the top and bottom screen borders.
;
; Memory layout in $C000-$CFFF:
;   $C000-$C057  this wrapper (code + filename/error strings)
;   $C060-$CCF6  Krill's install routine (1541-compatible raw load config)
;   $CCF7-$CDD6  Krill's resident loadraw routine
;   $CDD7-$CED8  border raster effect (IRQ handler, state save/restore, palette)
;
; The Krill binaries are built from third_party/krill-loader with
; loader/krill/loaderconfig.inc at INSTALL=$C060, RESIDENT=$CCF7, ZP=$E0
; (see tools/build.sh). The compact placement keeps the embedded stage-2
; blob at $ED9 bytes, so the stock-KERNAL-loaded boot PRG takes 16 blocks.
;
; Assemble as a flat binary for $C000:
;   64tass -C -b -o build/paradroid_loader_c000.bin loader/game_loader.asm
;
;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
        .cpu "6502"
        * = $c000

krill_install  = $c060          ; install: A/X/Y status, carry set on error
krill_loadraw  = $ccf7          ; loadraw: X/Y -> 0-terminated filename, carry on error

stage2_start
        lda #$37                ; standard C64 mapping (KERNAL + BASIC + I/O)
        sta $01
        lda #8                  ; FA ($BA) = current I/O device 8
        sta $ba
        jsr krill_install       ; upload/install Krill drive code
        bcs load_error
        jsr raster_on           ; start border raster effect during fast load
        lda #8                  ; ensure FA still points at drive 8
        sta $ba
        ldx #<game_filename
        ldy #>game_filename
        jsr krill_loadraw       ; fast-load "GAME" to its PRG address $0801
        php                     ; preserve Krill carry status across teardown
        jsr raster_off
        plp
        bcs load_error

        ; Match the original decruncher exit state before entering the game:
        ; A=$37, X=$00, Y=$53, SP=$F6, P: N=0 V=0 B=0 D=0 I=0 Z=0 C=1.
        lda #$37
        sta $01                 ; default C64 mapping
        lda #$25                ; P shadow: C=1, I=1, bit5=1, B/D/V/N/Z=0
        pha
        plp                     ; clear B/D/V/N/Z and set C=1, I=1
        ldx #$f6
        txs                     ; golden entry SP=$F6
        lda #$37                ; golden entry A=$37 (N=0,Z=0)
        ldx #$00                ; golden entry X=$00
        ldy #$53                ; golden entry Y=$53 (N=0,Z=0)
        cli                     ; golden entry I=0; game_entry re-executes SEI
        jmp $1000               ; entry with exact golden register/flag state

load_error
        ldx #0
err_loop
        lda error_msg,x
        beq err_halt
        jsr $ffd2               ; CHROUT
        inx
        bne err_loop
err_halt
        jmp err_halt

game_filename
        .text "GAME", $00
error_msg
        .text "LOAD ERROR", $0d, $00

        .if * > $c060
        .error "stage2 wrapper overlaps Krill install at $C060"
        .endif
        .fill $c060 - *, 0
        .binary "../build/krill_install_c64.bin"

        .if * > $ccf7
        .error "Krill install overlaps resident region at $CCF7"
        .endif
        .fill $ccf7 - *, 0
        .binary "../build/krill_resident_c64.bin"

;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
; Border raster effect active while Krill loadraw transfers GAME.
;
; Uses a two-IRQ VIC raster chain per frame: one at the top border and one at
; line 256 for the bottom border. Each IRQ draws six 3-scanline rainbow bars
; by polling the current raster line, then reschedules the other border IRQ.
; All touched VIC/CIA/IRQ state is saved before enabling and restored afterward.
;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
RASTER_TOP_LINE       = 24
RASTER_BAND_COUNT     = 6
RASTER_BAND_STEP      = 3

raster_on
        sei
        lda $0314
        sta old_irq_lo
        lda $0315
        sta old_irq_hi
        lda $d011
        sta old_d011
        lda $d01a
        sta old_d01a
        lda $d020
        sta old_d020
        lda #0
        sta raster_phase
        lda #$7f
        sta $dc0d              ; mask all CIA1 IRQs
        lda $dc0d              ; clear pending CIA1 flags
        lda #RASTER_TOP_LINE
        sta $d012
        lda $d011
        and #$7f
        sta $d011
        lda #$01
        sta $d019              ; clear pending VIC raster IRQ
        lda $d01a
        ora #$01
        sta $d01a              ; enable VIC raster IRQ
        lda #<raster_irq
        sta $0314
        lda #>raster_irq
        sta $0315
        cli
        rts

raster_off
        sei
        lda old_d01a
        sta $d01a
        lda #$01
        sta $d019              ; clear VIC raster IRQ flag
        lda old_d011
        sta $d011
        lda old_d020
        sta $d020
        lda old_irq_lo
        sta $0314
        lda old_irq_hi
        sta $0315
        lda #$7f
        sta $dc0d              ; clear pending CIA1 flags
        lda $dc0d
        lda #$81
        sta $dc0d              ; restore KERNAL timer A IRQ enable
        rts

raster_irq
        ; KERNAL's $FF48 IRQ prologue already saved A/X/Y on the stack
        ; before jumping through $0314, so restore them at raster_irq_done.
        lda #$01
        sta $d019              ; acknowledge VIC raster IRQ
        bit $d011              ; distinguish top (RST8=0) / bottom (RST8=1)
        bmi raster_bottom
        lda #$00
        sta $d012              ; next IRQ line = 256 (RST8=1)
        lda $d011
        ora #$80
        sta $d011
        ldx raster_phase
        ldy #RASTER_BAND_COUNT
        jsr draw_border_bars
        jmp raster_irq_done
raster_bottom
        lda #RASTER_TOP_LINE
        sta $d012              ; next IRQ line = 24 (RST8=0)
        lda $d011
        and #$7f
        sta $d011
        ldx raster_phase
        inx
        txa
        and #$07
        sta raster_phase
        clc
        adc #3
        tax                    ; bottom bars offset 3 palette entries
        ldy #RASTER_BAND_COUNT
        jsr draw_border_bars
raster_irq_done
        pla
        tay
        pla
        tax
        pla
        rti

draw_border_bars
band_loop
        lda border_palette,x
        sta $d020
        inx
        dey
        beq bars_done
        lda $d012
        clc
        adc #RASTER_BAND_STEP
        sta raster_next_line
wait_raster_line
        lda $d012
        cmp raster_next_line
        bne wait_raster_line
        jmp band_loop
bars_done
        rts

old_irq_lo       .byte 0
old_irq_hi       .byte 0
old_d011         .byte 0
old_d01a         .byte 0
old_d020         .byte 0
raster_phase     .byte 0
raster_next_line .byte 0
border_palette
        .byte 2, 8, 7, 5, 13, 3, 14, 4
        .byte 2, 8, 7, 5, 13, 3, 14, 4
