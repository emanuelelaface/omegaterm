; OmegaTerm UCI for C64. ACME 0.97.
; Native TCP port of Retroterm by Jorge Castillo and Pablo Roldán. See LICENSE.
; Select exactly one transport at assembly time. No ACIA emulation target.
!ifndef SERIAL { SERIAL = 0 }
!if SERIAL != 0 {
    !if (SERIAL != 38) AND (SERIAL != 56) AND (SERIAL != 232) {
        !error "Use SERIAL=38, 56 or 232"
    }
}
!src "macros.asm"
!src "symbols.asm"

* = $0801
    !byte $0c,$08,$ea,$07,$9e,$20,$32,$30,$36,$32,$00,$00,$00  ; SYS 2062
Boot
    sei
    cld
    +DisRoms a
    ; Bootstrap the copier itself, then use it to move the other segments.
    ldx #moveEnd-MoveBytes-1
-   lda _CODESTART_+(MoveBytes-CODESTART),x
    sta MoveBytes,x
    dex
    bpl -
    ; Main resident segment includes the copier. It is safe to overwrite the
    ; copier with its identical bytes, with the length in zero page.
    +Move _CODESTART_,CODESTART,_ENDOFCODE_
    +Move _EXTRACODE_,EXTRACODE,_EXTRAEND_
    +Move _SHADOWCODE_,SHADOWCODE,_ENDSHADOW_
    +Move _DIRECTORY_,directoryCode,_DIREND_
    +Move _MUC_,muRaster,_MUCEND_
    +Move _GUARD_,muHeader,_GUARDEND_
    lda $02a6
    cmp #1
    bne +
    lda #4
    sta CmdParTable+$13
    lda #$80
    sta _sub5+1
+   +Move _FONT1_,wideMixed,_FONT1END_
    +Move _WIDESTART_,wideStart,_WIDEEND_
    +EnKernal a
    cli
    lda #0
    sta $0801
    sta $0802
    lda #3
    sta $2d
    lda #8
    sta $2e
    jsr resetBook
    jsr DetectDrives
    jmp CODESTART

; LISTEN only, no drive reset. Do not depend on a disk for network access.
DetectDrives
    ldx #8
-   stx probeDev
    lda #0
    sta $90
    txa
    jsr LISTEN
    lda #$6f
    jsr SECLSN
    jsr UNLSN
    ldx probeDev
    lda $90
    bne +
    txa
    sta DRIVES-8,x          ; RAM under KERNAL
+   inx
    cpx #16
    bne -
    rts
probeDev !byte 0

_CODESTART_
!pseudopc $c000 {
CODESTART
    jmp MainPrg
    !fill $2a,0
MoveBytes
    sta $60
    ldy #0
    cpx #0
    beq copyTail
-   lda ($fb),y
    sta ($fd),y
    iny
    bne -
    inc $fc
    inc $fe
    dex
    bne -
copyTail
    cpy $60
    beq +
    lda ($fb),y
    sta ($fd),y
    iny
    bne copyTail
+   rts
moveEnd
!src "escape.asm"
!src "terminal.asm"
!if SERIAL = 0 {
    !src "uci.asm"
} else {
    !src "serial.asm"
}
!src "display.asm"
!src "petscii.asm"
!src "irq.asm"
!src "commands.asm"
!if SERIAL = 0 {
; What wideFont needs: four pixels for each code from 65 to 90, line by line.
; 66, 71, 73 and 82 stand in for 94, 105, 122 and 126. They are moved there
; first, then come from the other font, where they have another code.
wMoves !byte 118,93,64,93,66,71,73,82,94,105,122,126
wideSigns
    !hex 000000a4000081000000400422
    !hex 6000f054000081000020702426
    !hex ff0ff0a4000081000f50726246
    !hex f60f0054000081186677f7f246
    !hex f6f0000410f04224f6ae2ff182
    !hex 66f00f042f004242f654276186
    !hex 26000f04400f24816622422002
    !hex 00000004a00024810000400000
}
ENDOFCODE
!if ENDOFCODE > $d000 { !error "C000 resident area overflow" }
}
_ENDOFCODE_

_SHADOWCODE_
!pseudopc $d000 {
SHADOWCODE
!src "download.asm"
menuImage
!pseudopc $0b00 {
!src "dialer.asm"
}
menuImageEnd
!src "book_swap.asm"
; A redial updates this field directly in the saved menu image.
lastSaved = menuImage+(address-Menu)
ENDSHADOW
!if ENDSHADOW > $e000 { !error "D000 overlay area overflow" }
}
_ENDSHADOW_

_EXTRACODE_
!pseudopc $e000 {
EXTRACODE
!src "overlay.asm"
!src "block.asm"
!src "fast_text.asm"
!src "audio.asm"
!src "spritedata.asm"
!src "graphics.asm"
!src "tables.asm"
!src "support.asm"
!if SERIAL = 0 {
    !src "sid_digi.asm"
} else {
    !src "serial_setup.asm"
}
EXTRAEND
!if EXTRAEND > pcmRing { !error "Upper code overlaps PCM buffer" }
}
_EXTRAEND_
; VIC bank 2. Code is visible to the CPU in both BASIC and RAM maps.
_FONT1_
!pseudopc $8000 {
wideMixed
!src "font_mixed.asm"
!if * != $8400 { !error "Wrong mixed-case font size" }
}
_FONT1END_
_WIDESTART_
!pseudopc $9000 {
wideStart
!if SERIAL = 0 {
; The sound player has the place of the other font. wideFont makes it again.
wideUpper = $7c00
!src "sid_hifi.asm"
} else {
wideUpper
!src "font_upper.asm"
!if * != $9400 { !error "Wrong upper-case font size" }
}
!src "wide.asm"
wideEnd
!if wideEnd > $a000 { !error "Wide code overlaps bitmap" }
}
_WIDEEND_
!if wideEnd > $9d00 { !error "Wide code in viewer staging" }
!if EXTRAEND > $f300 { !error "Terminal code in viewer staging" }
!if ENDSHADOW > $dc00 { !error "Menu code in viewer staging" }
_GUARD_
!pseudopc $ff80 {
!src "muc_guard.asm"
!if rxBase+packetSize > muHeader { !error "RX overlaps the MUCSUFLI guard" }
!if SERIAL = 0 {
    !if hfTop*256 > muHeader { !error "The sound ring overlaps the MUCSUFLI guard" }
}
!if * > $fffa { !error "Guard overlaps vectors" }
}
_GUARDEND_
!if _WIDEEND_ > $8000 { !error "Loader overlaps wide relocation" }
_DIRECTORY_
!pseudopc directoryCode {
!src "directory.asm"
!src "book_disk.asm"
directoryEnd
}
_DIREND_
!if directoryEnd > wideFirst { !error "Directory overlaps wide font" }
!if directoryEnd-directoryCode > bookCapacity { !error "Directory exceeds picture backup" }
; Keep the original copyright and MIT grant with the standalone binary.
!bin "LICENSE"
_MUC_
!pseudopc $1000 {
!src "muc.asm"
}
_MUCEND_
!if * > directoryCode { !error "Directory relocation would overwrite the loader" }
