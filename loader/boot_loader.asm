;=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
;
; Paradroid unpacked-build boot stub
;
; A tiny BASIC program (line 10: SYS 2064) loads at $0801, copies the loader
; payload from right after this stub to $C000, and jumps to it. The relocated
; loader then loads the unpacked game over $0801-$B301 (including this stub).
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
        ldx #0
copy_loop
        lda loader_image,x
        sta $c000,x
        inx
        cpx #loader_image_end-loader_image
        bne copy_loop
        jmp $c000

loader_image
        .binary "../build/paradroid_loader_c000.bin"
loader_image_end
