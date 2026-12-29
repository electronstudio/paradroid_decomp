;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
;
; Paradroid unpacked-build boot stub (stage 1)
;
; A tiny BASIC program (line 10: SYS 2064) loads at $0801, copies the stage-2
; loader blob from $0900 to $C000, and jumps to $C000. The stage-2 loader
; (Krill's Loader wrapper + border raster effect) then fast-loads the unpacked
; game over $0801-$B301 (including this stub).
;
; Assemble as a PRG:
;   64tass -C -o build/paradroid_boot.prg loader/boot_loader.asm
;
;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
        .cpu "6502"
        * = $0801

basic_start
        .word basic_end        ; pointer to next BASIC line
        .word 10               ; line number 10
        .byte $9e              ; SYS token
        .text "2064"           ; SYS $0810 (loader_boot)
        .byte 0                ; end of BASIC line
basic_end
        .word 0                ; end of BASIC program
        .byte 0, 0, 0          ; pad to $0810

loader_boot
        ; Copy 16 pages ($1000 bytes) from page-aligned $0900 to $C000.
        ; Trailing copied bytes beyond the stage-2 blob are harmless free RAM.
        lda #<$0900
        sta src+1
        lda #>$0900
        sta src+2
        lda #<$c000
        sta dst+1
        lda #>$c000
        sta dst+2
        ldy #16
page_loop
        ldx #0
byte_loop
src     lda $0900,x
dst     sta $c000,x
        inx
        bne byte_loop
        inc src+2
        inc dst+2
        dey
        bne page_loop
        jmp $c000

        .if * > $0900
        .error "boot copy code overlaps loader image at $0900"
        .endif
        .fill $0900 - *, 0
loader_image
        .binary "../build/paradroid_loader_c000.bin"
loader_image_end
