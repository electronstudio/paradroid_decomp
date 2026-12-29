;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
;
; Paradroid unpacked-build faster loader (stage 2, relocated to $C000)
;
; Uses Krill's Loader (BSD 3-clause, "Loader by Krill") to install a 1541
; fast-loader routine and load "GAME" into $0801-$B301, then restores the
; original decruncher entry state and jumps to $1000.
;
; Memory layout in $C000-$CFFF:
;   $C000-$C04F  this wrapper (code + filename/error strings)
;   $C060-$CCF6  Krill's install routine (1541-compatible raw load config)
;   $CCF7-$CDD6  Krill's resident loadraw routine
;
; The Krill binaries are built from third_party/krill-loader with
; loader/krill/loaderconfig.inc at INSTALL=$C060, RESIDENT=$CCF7, ZP=$E0
; (see tools/build.sh). The compact placement keeps the embedded stage-2
; blob at $DD7 bytes, so the stock-KERNAL-loaded boot PRG takes 15 blocks.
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
        lda #8                  ; ensure FA still points at drive 8
        sta $ba
        ldx #<game_filename
        ldy #>game_filename
        jsr krill_loadraw       ; fast-load "GAME" to its PRG address $0801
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
