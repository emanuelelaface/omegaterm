; Optional Zimodem bootstrap, entered with both IRQs and display off.
; Nothing is sent on boot, no saved settings are changed and AT&W is
; deliberately absent. Clock the init string at the old modem speed.
initModem
    ldx initChoice
!if SERIAL = 56 {
    lda $02a6
    bne +
    txa
    clc
    adc #3
    tax
+   txa
    asl
    tax
    lda slowTimers,x
    sta $dd04
    lda slowTimers+1,x
    sta $dd05
} else {
    lda slowCtl,x
    jsr acControl
}
    lda #0
    sta serIndex
-   ldx serIndex
    lda initString,x
    beq initDone
    sta txValue
    jsr slowTx
    inc serIndex
    bne -
initDone
!if SERIAL != 56 {
    jsr acFast
}
    jmp netClock

!if SERIAL = 56 {
slowTimers !word 3283,820,410,3408,851,425
slowTx
    jsr upPrepare
    ldx #0
    lda $dd0d
    lda #$11
    sta $dd0e
-   lda upBits,x
    sta $dd00
--  lda $dd0d
    and #1
    beq --
    inx
    cpx #10
    bne -
    lda #0
    sta $dd0e
    rts
} else {
slowCtl !byte $15,$17,$18   ; 150/600/1200 generator with doubled clock
slowTx
    jsr serRenew
    jsr hwSend
    ; Let the entire stop bit leave the shift register, including CR.
    ; At least 39 ms at either C64 clock, enough even at 300 baud.
    ldx #32
-   ldy #0
--  dey
    bne --
    dex
    bne -
    rts
}
initString
!if SERIAL = 38 {
    !text "ATF0B38400",13,0
} else {
    !text "ATF0B57600",13,0
}
