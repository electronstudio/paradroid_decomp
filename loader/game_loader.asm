;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
;
; Paradroid unpacked-build loader (relocated to $C000 by the boot stub)
;
; Loads the unpacked game image "GAME" from device 8 into $0801-$B301 via the
; KERNAL LOAD routine, then jumps to the game entry point at $1000 with the
; same CPU port, interrupt, and register state as the original decrunch stub.
;
; Assemble as a flat binary for $C000:
;   64tass -C -b -o build/paradroid_loader_c000.bin loader/game_loader.asm
;
;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
        .cpu "6502"
        * = $c000

loader_start
        ; Load "GAME" from drive 8 to $0801-$B301.
        lda #1                 ; logical file number
        ldx #8                 ; device 8
        ldy #0                 ; secondary address 0: use X/Y destination below
        jsr $ffba              ; SETLFS
        lda #fname_end-fname
        ldx #<fname
        ldy #>fname
        jsr $ffbd              ; SETNAM
        lda #0                 ; 0 = LOAD (1 would be VERIFY)
        ldx #$01               ; destination $0801 low byte
        ldy #$08               ; destination $0801 high byte
        jsr $ffd5              ; KERNAL LOAD (writes $0801-$B301)
        bcs load_error

        ; Match the original decruncher exit state before entering the game.
        lda #$37               ; default C64 mapping (BASIC/KERNAL/I/O enabled)
        sta $01
        ldx #$f6               ; golden entry SP=$F6
        txs
        ldx #$00               ; golden entry X=$00
        ldy #$53               ; golden entry Y=$53
        clv                    ; golden entry V=0
        sec                    ; golden entry C=1
        cli                    ; golden entry I=0; game_entry re-executes SEI
        jmp $1000              ; A=$37, game_entry ($1000)

load_error
        ; LOAD failed: print an error and halt until reset.
        ldx #0
err_loop
        lda error_msg,x
        beq err_halt
        jsr $ffd2              ; CHROUT
        inx
        bne err_loop
err_halt
        jmp err_halt

fname
        .text "GAME"
fname_end
error_msg
        .text "LOAD ERROR", $0d, $00
loader_end
