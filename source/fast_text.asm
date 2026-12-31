; Fast path for a run of ordinary printable characters. Return to CharOut
; before the last column (scroll), controls, Turbo56K or an empty buffer.
; KERNAL is banked out here. Limit the IRQ blackout to a short burst.
!if SERIAL = 0 {
runText
    lda #16
    ldx rxLeft+1
    bne +
    cmp rxLeft
    bcc +
    lda rxLeft
    beq textDone
+   ldy CURRCOLUMN
    cpy #39
    bcs textDone
    clc
    adc CURRCOLUMN
    cmp #39
    bcc +
    lda #39
+   sta textLimit+1
    sec
    lda rxFetch+1
    sbc CURRCOLUMN
    sta nextGlyph+1
    lda rxFetch+2
    sbc #0
    sta nextGlyph+2
    lda $0286
    sta ink+1
    lda $c7
    beq +
    lda #$80
+   sta inverse+1
nextGlyph
    ldx rxBase,y
    lda petTable,x
    bmi textEnd
inverse
    ora #0
    sta (CURRLINEPTR),y
ink
    lda #0
    sta ($f3),y
    iny
textLimit
    cpy #0
    bne nextGlyph
textEnd
    tya
    sec
    sbc CURRCOLUMN
    beq textDone
    sty CURRCOLUMN
    sta textCount
    clc
    adc rxFetch+1
    sta rxFetch+1
    bcc +
    inc rxFetch+2
+   sec
    lda rxLeft
    sbc textCount
    sta rxLeft
    bcs textDone
    dec rxLeft+1
textDone
    rts
textCount !byte 0
}
; Rebuild this scratch page at session entry and after the two users of
; $f300 (PAL viewer and extended digi player). Both text modes share it.
petTable = $f300
buildPetTable
    ldx #0
-   txa
    and #$1f
    sta petTable+64,x
    ora #$20
    sta petTable+32,x
    ora #$40
    sta petTable+160,x
    eor #$20
    sta petTable+96,x
    sta petTable+192,x
    ora #$20
    sta petTable+224,x
    lda #$80
    sta petTable,x
    sta petTable+128,x
    inx
    cpx #32
    bne -
    sta petTable+254
    sta petTable+255
    rts
