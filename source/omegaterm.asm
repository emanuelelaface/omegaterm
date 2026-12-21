; OmegaTerm UCI for C64. ACME 0.97.
; Native TCP port of Retroterm by Jorge Castillo and Pablo Roldán. See LICENSE.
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
    +Move _FONT1_,wideMixed,_FONT1END_
    +Move _WIDESTART_,wideUpper,_WIDEEND_
    +EnKernal a
    cli
    lda #0
    sta $0801
    sta $0802
    lda #3
    sta $2d
    lda #8
    sta $2e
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
!src "uci.asm"
!src "display.asm"
!src "petscii.asm"
!src "irq.asm"
!src "commands.asm"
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
; Mirrors survive overlay switches, including a download to disk.
bookSaved    !fill bookSize,0
lastSaved    !fill slotSize,0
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
wideUpper
!src "font_upper.asm"
!if * != $9400 { !error "Wrong upper-case font size" }
!src "wide.asm"
wideEnd
!if wideEnd > $a000 { !error "Wide code overlaps bitmap" }
}
_WIDEEND_
!if _WIDEEND_ > $8000 { !error "Loader overlaps wide relocation" }
; Below the optional renderer, keep the directory and its data resident.
; No 6502 code in this range is called after a program download reuses it.
!if * > directoryBase { !error "Loader overlaps directory" }
!fill directoryBase-*,0
!src "directory.asm"
directoryEnd
!if * > catalog { !error "Directory code overlaps records" }
!fill catalog-*,0
!bin "build/OMEGA.BOOK"
!if * != $8000 { !error "Wrong phone book length" }
; Keep the original copyright and MIT grant with the standalone binary.
!bin "LICENSE"
!if * > $a000 { !error "Loader image exceeds BASIC space" }
