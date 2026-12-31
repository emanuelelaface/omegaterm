; SwiftLink and Turbo232. The accessors are the only ACIA
; instructions in the binary. Select the page explicitly, never probe
; unrelated I/O. Single-byte RTS pulses follow the Retroterm driver.
hwOpen
    lda #0
    sta acHead
    sta acTail
    ldx baseChoice
    lda aciaPages,x
    sta acData+2
    sta acWrite+2
    sta acStatus+2
    sta acCommand+2
    sta acControl+2
    sta acReadCtl+2
!if SERIAL = 232 {
    sta acSpeed+2
}
    lda #2                  ; DTR released, no receive/transmit interrupts
    jsr acCommand
    jsr acFast
    jsr acReadCtl
    cmp #fastCtl
    beq +
    lda #'I'
    jmp NetFailure
+   jsr acData              ; discard a stale receive register once
    jmp acHold
hwClose
    lda #2
    jmp acCommand
acFast
!if SERIAL = 232 {
    fastCtl = $10           ; external enhanced generator
    lda #fastCtl
    jsr acControl
    lda #2                  ; 57600
acSpeed
    sta $de07
    rts
} else {
    fastCtl = $1f           ; internal generator with SwiftLink clock
    lda #fastCtl
    jmp acControl
}
acReady
    lda #$0b                ; DTR and RTS asserted
    jmp acCommand
acHold
    lda #$03                ; keep DTR asserted, release RTS
acCommand
    sta $de02
    rts
acControl
    sta $de03
    rts
acReadCtl
    lda $de03
    rts
acData
    lda $de00
    rts
acWrite
    sta $de00
    rts
acStatus
    lda $de01
    rts

; Enabling the 6551 transmitter also asserts RTS. Preserve characters
; which arrived while sending an ID, a dial command or a binary reply.
; An overflow is an error, never a silently skipped command byte.
acHead !byte 0
acTail !byte 0
acQueue !fill 128,0
acCapture
    jsr acStatus
    and #8
    beq +
    jsr acHave
    ldx acTail
    sta acQueue,x
    inx
    txa
    and #127
    sta acTail
    cmp acHead
    bne +
    jmp serError
+   rts
acTake
    ldx acHead
    inx
    txa
    and #127
    sta acHead
    lda acQueue-1,x
    sec
    rts
hwRead
    lda acHead
    cmp acTail
    bne acTake
    jsr acStatus
    and #8
    bne acHave
    ldx pulseWidth
    jsr acReady
-   dex
    bne -
    jsr acHold
    ldx #48
-   jsr acStatus
    and #8
    bne acHave
    dex
    bne -
    clc
    rts
acHave
    jsr acStatus
    and #7                  ; parity, framing or overrun
    bne acFault
    jsr acData
    sec
    rts
acFault
    jsr acData
    jmp serError

; Write a single byte with interrupts masked. Wait for TDRE after
; enabling the transmitter. Also space writes by at least one full
; character as some newer 65C51 parts keep TDRE permanently set.
hwSend
    jsr acCapture
    lda txValue
    jsr acWrite
    jsr acReady
-   jsr acStatus
    and #$10
    bne +
    jsr acCapture
    jsr serCheck
    jmp -
+   jsr acHold
    jsr acCapture
!if SERIAL = 232 {
    ldx #36
} else {
    ldx #54
}
-   dex
    bne -
    rts
