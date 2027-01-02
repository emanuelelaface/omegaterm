; RAM-only serial setup, in the same offline overlay as the directory.
; The settings themselves live outside the overlay and survive each call.
serialMenu
    +SetCursor 0,16
    +MenuOut serialKeys
!if SERIAL != 56 {
    ldx baseChoice
    lda baseDigit,x
    jsr menuChar
    +MenuOut baseZeros
}
    +SetCursor 0,18
    +MenuOut initKeys
    ldx initChoice
    lda initLo,x
    ldy initHi,x
    jsr menuString
!if SERIAL != 56 {
    +MenuOut pulseKeys
    lda #0
    ldx pulseWidth
    jsr PRNINT
}
    +SetCursor 0,19
    lda reason
    beq serialMenuDone
    cmp #'T'
    bne +
    +MenuOut serialTimeout
    rts
+   cmp #'I'
    bne +
    +MenuOut serialMissing
    rts
+   +MenuOut serialError
serialMenuDone
    rts

serialKey
    cmp #$87                ; F5, raw link. Do not send a dial string.
    bne +
    jsr openSerial
    jmp StartSession
+   cmp #'I'                ; explicit, one-shot Zimodem initialization
    bne +
    jsr openSerial
    +DisKernal a
    jsr initModem
    +EnKernal a
    jmp StartSession
+   cmp #'R'
    bne +
    inc initChoice
    lda initChoice
    cmp #3
    bcc updatePanel
    lda #0
    sta initChoice
    beq updatePanel
!if SERIAL != 56 {
+   cmp #'B'
    bne +
    inc baseChoice
    lda baseChoice
    cmp #3
    bcc updatePanel
    lda #0
    sta baseChoice
    beq updatePanel
+   cmp #'<'
    bne +
    lda pulseWidth
    cmp #pulseMin
    beq updatePanel
    dec pulseWidth
    jmp updatePanel
+   cmp #'>'
    bne +
    lda pulseWidth
    cmp #pulseMax
    beq updatePanel
    inc pulseWidth
    bne updatePanel
}
+   jmp plainKey
updatePanel
    jmp Redraw

serialKeys  !text $9f,"F5",$05," TERMINAL"
!if SERIAL != 56 {
    !text $9f,"     B",$05," BASE $D",0
baseDigit !text "EF7"
baseZeros !text "00",0
} else {
    !text "     RTS/CTS   UP9600 OFF",0
}
initKeys  !text $9f,"I",$05," INIT  ",$9f,"R",$05," BAUD ",0
initLo    !byte <ir0,<ir1,<ir2
initHi    !byte >ir0,>ir1,>ir2
ir0       !text "300 ",0
ir1       !text "1200",0
ir2       !text "2400",0
!if SERIAL != 56 {
pulseKeys !text $9f,"   < >",$05," RTS ",0
}
serialTimeout !text $96,"SERIAL TIMEOUT - CHECK MODEM / CTS",0
serialMissing !text $96,"ACIA NOT FOUND - CHECK BASE",0
serialError   !text $96,"SERIAL DATA ERROR - CHECK SPEED",0
