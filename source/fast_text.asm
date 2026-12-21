; Fast path for a run of ordinary printable characters. Return to CharOut
; before the last column (scroll), controls, Turbo56K or an empty buffer.
; KERNAL is banked out here. Limit the IRQ blackout to a short burst.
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
petTable
    !fill 32,$80
    !for n,32,95 { !byte n AND $3f }
    !for n,96,127 { !byte n AND $5f }
    !fill 32,$80
    !for n,160,191 { !byte n XOR $c0 }
    !for n,192,253 { !byte n XOR $80 }
    !byte $80,$80
