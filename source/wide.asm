; OmegaTerm UCI 1.0. C64 bitmap terminal, 80 columns x 25 rows.
; VIC bank 2 has the same relative matrix/bitmap offsets as Turbo56K in
; bank 0. The independent pages survive pictures, audio and a split.
wColors = $8400
wCodes  = $8800
wBitmap = $a000
wInk    = $f9
wChars  = $fb
wBits   = $fd
wMask   = $f7
wInv    = $f8
wBg       !byte 0
wCase     !byte 0
wLit      !byte 0
wGraphic  !byte 0
wColumn   !byte 0
wRow      !byte 0
wFill     !byte 0

; Enter with KERNAL on and interrupts masked.
wideInit
!if SERIAL = 0 { jsr wideFont }
    lda #0
    sta $d011
    sta wLit
    sta wGraphic
    sta wBg
    sta WTOP
    sta $c7
    sta CURRCOLUMN
    sta CURRLINE
    lda #25
    sta WBOTTOM
    lda #$80
    sta $0291
    lda #>wideMixed
    jsr wUseFont
    jsr wClear
    jmp wShowText

; Keep the keyboard and KERNAL IRQ running with the bitmap mapped in.
; $36 hides BASIC only. It leaves I/O and KERNAL mapped.
widePrint
    ldx #$36
    stx $01
    pha
    ldx CURRLINE
    jsr wSelectRow
    ldy CURRCOLUMN
    pla
    jsr wWrite
    +EnKernal a
wRight
    inc CURRCOLUMN
    lda CURRCOLUMN
    cmp #80
    bcc wDone
wNewLine
    lda #0
    sta CURRCOLUMN
wDown
    ldx CURRLINE
    inx
    cpx WBOTTOM
    bcc wSetY
    lda #1
    jmp wScroll
wSetY
    stx CURRLINE
wDone
    rts
wLeft
    lda CURRCOLUMN
    bne +
    ldx CURRLINE
    cpx WTOP
    beq wDone
    dec CURRLINE
    lda #80
    sta CURRCOLUMN
+   dec CURRCOLUMN
    rts

wideControl
    cmp #$1d
    beq wRight
    cmp #$9d
    beq wLeft
    cmp #$11
    beq wDown
    cmp #$91
    bne +
    ldx CURRLINE
    cpx WTOP
    beq wDone
    dex
    bpl wSetY
+   cmp #13
    beq +
    cmp #$8d
    bne ++
+   lda #0
    sta $c7
    beq wNewLine
++  cmp #$13
    beq wHome
    cmp #$93
    bne +
    jsr wClear
wHome
    lda #0
    sta CURRCOLUMN
    ldx WTOP
    jmp wSetY
+   cmp #$14
    bne +
    jmp wDelete
+   cmp #$94
    bne +
    jmp wInsert
+   cmp #$0e
    bne +
    lda #>wideMixed
    bne wSwitch
+   cmp #$8e
    bne +
    lda #>wideUpper
    bne wSwitch
+   jmp sharedControls          ; colors, reverse, CBM+SHIFT lock, bell

; Case changes affect the whole character display, as with the VIC ROM.
wSwitch
    cmp wCase
    beq wDone
    jsr wUseFont
    dec $01
    ldx #24
-   jsr checkMenu
    jsr wSelectRow
    ldy #79
wRecode
    lda (wChars),y
    and #$7f
    cmp #32                ; blank cells and reverse blanks never change
    beq +
    lda (wChars),y
    jsr wDraw
+   dey
    bpl wRecode
    ldx wRow
    dex
    bpl -
    +EnKernal a
    rts
wUseFont
    sta wCase
    !for k,0,7 {
        !if k != 0 AND (k AND 1) = 0 { clc : adc #1 }
        sta wRaster+2+k*wStride
!if SERIAL = 0 {
        sta wTwin+4+k*wTwinStep
        sta wTwin+13+k*wTwinStep
}
    }
    rts

; Set all three pointers once per row. Used by the editor and scroller.
wSelectRow
    stx wRow
!if SERIAL = 0 {
    txa                         ; the same as wBL, without its 25 bytes
    lsr
    ror
    ror
    and #$c0
} else {
    lda wBL,x
}
    sta wBits
    lda wBH,x
    sta wBits+1
    lda wCL,x
    sta wChars
    lda wCH,x
    sta wChars+1
    lda wIL,x
    sta wInk
    lda wIH,x
    sta wInk+1
    rts
!if SERIAL != 0 {
wBL !for n,0,24 { !byte <(wBitmap+n*320) }
}
wBH !for n,0,24 { !byte >(wBitmap+n*320) }
wCL !for n,0,24 { !byte <(wCodes+n*80) }
wCH !for n,0,24 { !byte >(wCodes+n*80) }
wIL !for n,0,24 { !byte <(wColors+n*40) }
wIH !for n,0,24 { !byte >(wColors+n*40) }

wColor
    lda $0286
    asl
    asl
    asl
    asl
    ora wBg
    rts
wWrite
    sta (wChars),y
    ; A normal space next to a visible character must not recolor it.
    cmp #32
    beq wDraw
    pha
    sty wColumn
    tya
    lsr
    tay
    jsr wColor
    sta (wInk),y
    ldy wColumn
    pla
; A is a screen code with optional reverse bit. Y is the logical column.
; Draw just one nibble, preserving the adjacent glyph on each scan line.
wDraw
    sty wColumn
    tax
    and #$80
    beq +
    lda #$ff
+   sta wInv
    txa
    and #$7f
    tax
    tya
    lsr
    lda #$f0
    bcc +
    lda #$0f
+   sta wMask
    tya
    and #$fe
    asl
    asl
    tay
    bcc +
    inc wBits+1
+
wStride = 14
wRaster
    !for k,0,7 {
        lda wideMixed+128*k,x
        eor wInv
        eor (wBits),y
        and wMask
        eor (wBits),y
        sta (wBits),y
        iny
    }
    !if *-wRaster != 8*wStride { !error "Font patch stride" }
    ldx wRow
    lda wBH,x
    sta wBits+1
    ldy wColumn
    rts
wPaintRow
    ldy #79
-   lda (wChars),y
    jsr wDraw
    dey
    bpl -
    rts

; Flash a single cell, never editing its shadow screen code.
wideStop
    lda wLit
    beq wCursorDone
wideBlink
    lda wGraphic
    bne wCursorDone
    dec $01
    ldx CURRLINE
    jsr wSelectRow
    lda CURRCOLUMN
    lsr
    tay
    lda wLit
    eor #$80
    sta wLit
    beq +
    lda (wInk),y
    sta CRSRCOLOR
    jsr wColor
    jmp wCursorColor
+   lda CRSRCOLOR
wCursorColor
    sta (wInk),y
    ldy CURRCOLUMN
    lda (wChars),y
    eor wLit
    jsr wDraw
    +EnKernal a
wCursorDone
    rts

wDelete
    lda CURRCOLUMN
    bne +
    lda CURRLINE
    cmp WTOP
    beq wCursorDone
    dec CURRLINE
    lda #80
    sta CURRCOLUMN
+   dec CURRCOLUMN
    ldx CURRLINE
    jsr wSelectRow
    ldy CURRCOLUMN
-   cpy #79
    beq wBlank
    iny
    lda (wChars),y
    dey
    sta (wChars),y
    iny
    bne -
wInsert
    ldx CURRLINE
    jsr wSelectRow
    ldy #79
    lda (wChars),y
    cmp #32
    bne wCursorDone
-   cpy CURRCOLUMN
    beq wBlank
    dey
    lda (wChars),y
    iny
    sta (wChars),y
    dey
    jmp -
wBlank
    lda #32
    sta (wChars),y
    dec $01
    jsr wPaintRow
    +EnKernal a
    rts

wClear
    dec $01
    ldx WTOP
-   jsr checkMenu
    jsr wClearRow
    inx
    cpx WBOTTOM
    bcc -
    +EnKernal a
    rts
wClearRow
    jsr wSelectRow
    lda #32
    ldy #79
-   sta (wChars),y
    dey
    bpl -
    jsr wColor
    ldy #39
-   sta (wInk),y
    dey
    bpl -
    lda #0
    ldy #0
-   !for k,0,7 { sta (wBits),y : iny }
    bne -
    inc wBits+1
-   !for k,0,7 { sta (wBits),y : iny }
    cpy #64
    bne -
    rts

; One pass regardless of distance. Positive scrolls towards row zero.
; Move pixels, screen codes and attributes in eleven parallel 40-byte
; strips with absolute indexed loads/stores. Copy whole rows in safe order.
wFrom !byte 0
wTo   !byte 0
wStep !byte 0
wScrollCmd
    jsr GetParam
wScroll
    cmp #0
    bne +
    rts
+
    bmi wTowardsBottom
    ldx #1
    stx wStep
    ldx WTOP
    stx wTo
    clc
    adc WTOP
    cmp WBOTTOM
    bcs wAllRows
    bcc wScrollLoop
wTowardsBottom
    ldx #$ff
    stx wStep
    ldx WBOTTOM
    dex
    stx wTo
    clc
    adc wTo
    bmi wAllRows
    cmp WTOP
    bcs wScrollLoop
wAllRows
    jmp wClear
wScrollLoop
    dec $01
wOneRow
    sta wFrom
    jsr checkMenu
    tax
    jsr wSelectRow
    ldx #0
    jsr wPatch
    ldx wTo
    jsr wSelectRow
    ldx #3
    jsr wPatch
    ldx #39
wCopy
    !for k,0,10 { lda $ffff,x : sta $ffff,x }
    dex
    bpl wCopy
    jsr wNextRow
    clc
    lda wFrom
    adc wStep
    cmp WTOP
    bcc wEmpty
    cmp WBOTTOM
    bcc wOneRow
wEmpty
    jsr checkMenu
    ldx wTo
    jsr wClearRow
    jsr wNextRow
    cmp WTOP
    bcc +
    cmp WBOTTOM
    bcc wEmpty
+   +EnKernal a
wScrollDone
    rts
wNextRow
    clc
    lda wTo
    adc wStep
    sta wTo
    rts
wPatch
    lda wBits
    ldy wBits+1
-   sta wCopy+1,x
    pha
    tya
    sta wCopy+2,x
    txa
    clc
    adc #6
    tax
    pla
    cpx #48
    bcs +
    clc
    adc #40
    bcc -
    iny
    bne -
+   lda wChars
    sta wCopy+1,x
    ldy wChars+1
    pha
    tya
    sta wCopy+2,x
    pla
    clc
    adc #40
    bcc +
    iny
+   sta wCopy+7,x
    tya
    sta wCopy+8,x
    lda wInk
    sta wCopy+13,x
    lda wInk+1
    sta wCopy+14,x
    rts

; Override only the commands that depend on the display. The parser
; and all UCI reads/writes are the same in both modes.
wideCmd
    cpx #$20
    bcc wDefault
    cpx #$26
    bcc wAlternate
    cpx #$60
    bcc wDefault
    txa
    sec
    sbc #$3a
    tax
wAlternate
    lda wHandlers-$20,x
    sta CallCmd+1
    lda wHandlers-$1f,x
    sta CallCmd+2
    rts
wDefault
    jmp pickNative
wHandlers
    !word wText,wHires,wMulti
    !word wPosition,wFillRow,CmdB2,wSplit,CmdB4,wWindow,wScrollCmd,CmdB7

; B5 has inclusive bounds. Keep a one-row window on row 24 valid.
wWindow
    jsr GetParam
    jsr wClampRow
    sta WTOP
    jsr GetParam
    jsr wClampRow
    cmp WTOP
    bcs +
    lda WTOP
+   tax
    inx
    stx WBOTTOM
    jmp wHome
wClampRow
    cmp #25
    bcc +
    lda #24
+   rts

wPosition
    jsr GetParam
    cmp #80
    bcc +
    lda #79
+   sta CURRCOLUMN
    jsr GetParam
    clc
    adc WTOP
    bcs +
    cmp WBOTTOM
    bcc ++
+   ldx WBOTTOM
    dex
    txa
++  sta CURRLINE
    jmp CmdFE

wFillRow
    jsr GetParam
    jsr wClampRow
    tax
    jsr GetParam
    sta wFill
    dec $01
    jsr wSelectRow
    ldy #79
-   lda wFill
    sta (wChars),y
    dey
    bpl -
    jsr wColor
    ldy #39
-   sta (wInk),y
    dey
    bpl -
    jsr wPaintRow
    +EnKernal a
    rts

; Restore a normal 40-column editor before KERNAL disk prompts, or
; permanently before an incoming block can overwrite this optional module.
wideRetire
    +EnKernal a
    jsr wideDisk
    jsr CLRSCRN
    lda #$0b
    sta $d011
    +DisKernal a
    rts
wideDisk
    jsr wUnsplit
    jsr wNormalBank
    lda #$16
    sta $d018
    lda #$1b
    sta $d011
    lda #8
    sta $d016
    lda #0
    sta CURRCOLUMN
    sta CURRLINE
    sta WTOP
    sta $0291
    lda #25
    sta WBOTTOM
    rts
wNormalBank
    lda $dd00
    ora #3
    sta $dd00
    rts
wTextBank
    lda $dd00
    ora #1
    and #$fd
    sta $dd00
    rts
wUnsplit
    lda FLAGS1
    and #$10
    beq +
    jsr b3cancel2
    jsr enableRaster
+   rts

wHires
    jsr wPicture
    jmp Cmd91
wMulti
    jsr wPicture
    jmp Cmd92
wPicture
    sei
    jsr wUnsplit
    jsr wNormalBank
    lda #1
    sta wGraphic
    cli
    rts
wText
    jsr GetParam
    jsr GetParam
    sta $d020
    jsr GetParam
    and #15
    sta $d021
    jsr wBackground
    sei
    jsr wUnsplit
    jsr wShowText
    cli
    lda #>wideMixed
    jmp wSwitch
wShowText
    lda #0
    sta wGraphic
    jsr wTextBank
    lda #$18
    sta $d018
    lda #$08
    sta $d016
    lda #$3b
    sta $d011
    rts

; Update both halves of each shared attribute on a background change.
wBackground
    cmp wBg
    beq +
    sta wBg
    ldx #0
-   !for k,0,3 {
        lda wColors+250*k,x
        and #$f0
        ora wBg
        sta wColors+250*k,x
    }
    inx
    cpx #250
    bne -
+   rts

wSplit
    jsr CmdB3
    lda FLAGS1
    and #$10
    beq wUnsplitText
    lda WTOP
    cmp WBOTTOM
    bcc +
    lda #25
    sta WBOTTOM
+   lda #0
    sta wGraphic
    lda BTBGC
    jmp wBackground
wUnsplitText
    sei
    jsr enableRaster
    jsr wShowText
    cli
    rts

; At raster 251 show the original Turbo56K bitmap in VIC bank 0.
; The lower part uses exactly the same bitmap/matrix offsets in bank 2.
wideIrq
    lda #<wBottomIrq
    sta $0314
    lda #>wBottomIrq
    sta $0315
    jsr wNormalBank
    lda VMODE
    sta $d016
    lda UPBGC
    sta $d021
    lda #$18
    sta $d018
    lda #$3b
    sta $d011
!if SERIAL = 56 { jmp IRQEXIT } else { jmp KRNIRQ }
wBottomIrq
    lda $dd00
    and #$fd
    ldy #8
    +SplitEdge
    nop                     ; finish the rightmost bitmap fetch before CIA2
    nop
    nop
    sta $dd00
    sty $d016
    jmp finishSplit

!if SERIAL = 0 {
; Fetch a short run of ordinary text from the current RX packet while
; RAM is visible at $fc00. Keep the final column, all PETSCII controls
; and all protocol bytes on the regular path. Interrupts are restored
; before painting. A full pair takes a single store per scan line.
wLimit     !byte 0
wPairInv   !byte 0
wScratch = $ac
wNoBurst
    rts
wFast
    lda #15
    ldx rxLeft+1
    bne +
    cmp rxLeft
    bcc +
    lda rxLeft
    beq wNoBurst
+   ldy CURRCOLUMN
    cpy #79
    bcs wNoBurst
    clc
    adc CURRCOLUMN
    cmp #79
    bcc +
    lda #79
+   sta wBurstEnd+1
    sec
    lda rxFetch+1
    sbc CURRCOLUMN
    sta wBurstRead+1
    lda rxFetch+2
    sbc #0
    sta wBurstRead+2
    ldx CURRLINE
    jsr wSelectRow
    lda $c7
    beq +
    lda #$ff
+   sta wPairInv
    and #$80
    sta wBurstRev+1
    sei
    +DisKernal a
wBurstRead
    ldx rxBase,y
    lda petTable,x
    bmi wBurstCommit
wBurstRev
    ora #0
    sta (wChars),y
    iny
wBurstEnd
    cpy #0
    bne wBurstRead
wBurstCommit
    lda #$36
    sta $01
    cli
    sty wLimit
    tya
    sec
    sbc CURRCOLUMN
    beq wBurstExit
    sta wMask
    clc
    adc rxFetch+1
    sta rxFetch+1
    bcc +
    inc rxFetch+2
+   sec
    lda rxLeft
    sbc wMask
    sta rxLeft
    bcs +
    dec rxLeft+1
+   ldy CURRCOLUMN
    tya
    and #1
    beq wPairs
    lda (wChars),y
    jsr wWrite
    iny
    jmp wPairs
wBurstExit
    +EnKernal a
    rts
wPairs
    cpy wLimit
    beq wFinishPairs
    iny
    cpy wLimit
    bne wPair
    dey
    lda (wChars),y
    jsr wWrite
    iny
wFinishPairs
    sty CURRCOLUMN
    jmp wBurstExit

wPair
    lda (wChars),y
    and #$7f
    sta wInv
    dey
    lda (wChars),y
    and #$7f
    sta wMask
    sty wColumn
    tya
    lsr
    tay
    jsr wColor
    sta (wInk),y
    lda wColumn
    asl
    asl
    tay
    bcc +
    inc wBits+1
+
wTwinStep = 24
wTwin
    !for k,0,7 {
        ldx wMask
        lda wideMixed+128*k,x
        and #$f0
        sta wScratch
        ldx wInv
        lda wideMixed+128*k,x
        and #$0f
        ora wScratch
        eor wPairInv
        sta (wBits),y
        iny
    }
    !if *-wTwin != 8*wTwinStep { !error "Pair patch stride" }
    ldx wRow
    lda wBH,x
    sta wBits+1
    ldy wColumn
    iny
    iny
    jmp wPairs

; Make the font with capitals and graphics. Most of it is in the other font,
; the rest in wideSigns: the room of a second one is for sid_hifi.asm. Only a
; picture or a long download overwrites this copy.
wideFont
    ldx #0
    stx wBits
    stx wChars
    lda #>wideUpper
    sta wBits+1
    lda #>wideMixed
    sta wChars+1
wFontLine
    ldy #127
-   lda (wChars),y
    sta (wBits),y
    dey
    bpl -
    lda wChars
    ora #64
    sta wChars
    ldy #26                     ; capitals
-   lda (wChars),y
    sta (wBits),y
    dey
    bne -
    ldy #65
-   lda wideSigns,x
    lsr
    lsr
    lsr
    lsr
    jsr wSign
    lda wideSigns,x
    inx
    jsr wSign
    cpy #91
    bne -
    stx wInv
    ldx #7
-   ldy wMoves,x
    lda (wBits),y
    ldy wMoves+4,x
    sta (wBits),y
    dex
    bpl -
    ldx wInv
    lda wBits
    eor #128
    sta wBits
    sta wChars
    bne wFontLine
    inc wChars+1
    inc wBits+1
    bpl wFontLine
    rts
wSign
    and #15
    sta wMask
    asl
    asl
    asl
    asl
    ora wMask
    sta (wBits),y
    iny
    rts
!if wideUpper+$400 != wideMixed { !error "wideFont ends on the sign of the page" }
}
