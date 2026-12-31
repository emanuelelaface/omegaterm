; Commodore+F1 is a local escape even when GETIN/SCNKEY cannot run.
; C= is PA7/PB5, F1 is PA0/PB4. Require the opposite bit to be
; released on each row so that a joystick fire button cannot imitate F1.
; Preserve A/X/Y/P and the previous port selection, including the SPACE
; scan during PCM playback. PCM interrupts never touch the keyboard.
checkMenu
    php
    pha
    lda $01
    and #2
    beq +
    sei
+   lda $dc00
    pha
    lda #$7f
    sta $dc00
    lda $dc01
    and #$30
    cmp #$10
    bne menuKeyUp
    lda #$fe
    sta $dc00
    lda $dc01
    and #$30
    cmp #$20
    beq localMenu
menuKeyUp
    pla
    sta $dc00
    pla
    plp
    rts

localMenu
    sei
    lda #4
    sta $c5                 ; do not type a held F1 into the dialer
!if SERIAL = 0 {
    lda connected
    bne +
    ; No handle yet. Cancel a pending OPEN rather than waiting on DNS.
    lda uciCmd
    cmp #$c9
    bne +
    lda #$0c
    sta uciCtrl
}
+   lda #0
    jmp NetFailure          ; discards the entire active call stack
