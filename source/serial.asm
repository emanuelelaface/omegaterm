; OmegaTerm C64 serial transport. Hardware and flow control derived from
; Retroterm by Jorge Castillo and Pablo Roldán. See LICENSE.
; No interrupts access either interface. Keep RTS closed while drawing,
; swapping overlays, waiting for the user or doing IEC I/O.
connected  !byte 0
recovery   !byte 0
txBuf      !fill 24,0
txLen      !byte 0
initChoice !byte 1            ; 1200 only when the user explicitly presses I
serIndex   !byte 0
serTicks   !byte 0
serCount   !byte 0
!if SERIAL != 56 {
    pulseMin = 6
    !if SERIAL = 38 {
        pulseMax = 30
pulseWidth !byte 21           ; five cycles per step plus 18 clocks
    } else {
        pulseMax = 21         ; leave room for a VIC-II badline during RTS
pulseWidth !byte 14
    }
baseChoice !byte 0
aciaPages !byte $de,$df,$d7
}

; CIA2 B free-runs even with the screen off. Never time out plain text
; when the other end goes quiet. Only blocking reads/writes have a limit.
netClock
    lda #$7f
    sta $dd0d
    lda #0
    sta $dd0f
    lda #$ff
    sta $dd06
    sta $dd07
    lda #$11
    sta $dd0f
    lda $dd0d
serRenew
    lda #240
    sta serTicks
    rts
serCheck
    jsr checkMenu
    lda $dd0d
    and #2
    beq +
    dec serTicks
    beq serTimeout
+   rts
serTimeout
    lda #'T'
    jmp NetFailure
serError
    lda #'E'
    jmp NetFailure

; A call initiated by the address book and one via F1 use the same
; validated lowercase host and numeric port. Omit no default port.
netConnect
    jsr openSerial
    lda #'A'
    jsr SendByte
    lda #'T'
    jsr SendByte
    lda #'D'
    jsr SendByte
    lda #32
    jsr SendByte
    jsr dialQuote
    ldx #0
-   lda host,x
    beq +
    jsr SendByte
    inx
    bne -
+   lda line,x
    bne dialSuffix
    ldx #0
-   lda defaultPort,x
    jsr SendByte
    inx
    cpx #5
    bne -
    beq dialCR
dialSuffix
-   lda line,x
    beq dialCR
    jsr SendByte
    inx
    bne -
dialCR
    jsr dialQuote
    lda #13
    jmp SendByte
; Zimodem reads these letters right after ATD as options, not as a name.
dialQuote
    ldx #5
-   lda dialOptions,x
    cmp host
    beq +
    dex
    bpl -
    rts
+   lda #$22
    jmp SendByte
dialOptions !text "eprstx"
defaultPort !text ":6400"

openSerial
    sei
    lda #$7f
    sta $dc0d
    lda #0
    sta $d015
    sta $d01a
    sta recovery
    sta serCount
    lda $d011
    and #$6f
    sta $d011
!if SERIAL = 56 { jsr upBlank }
    jsr netClock
    jsr hwOpen
    lda #1
    sta connected
    rts
closeQuiet
    lda connected
    beq +
    lda #0
    sta connected
    jsr hwClose
+   rts

SendBuffer
    sta txLen
    ldx #0
-   lda txBuf,x
    jsr SendByte
    inx
    cpx txLen
    bne -
    rts
SendByte
    php
    sta txValue
    jsr serWindow
    sei
    txa
    pha
    tya
    pha
    jsr serRenew
    jsr hwSend
    pla
    tay
    pla
    tax
    plp
    rts
txValue !byte 0

; Treat every byte as opaque, including NUL and both command delimiters.
; Preserve X/Y even under KERNAL, during memory/disk transfers and SID.
GetParam
    txa
    pha
    tya
    pha
    dec serCount
    bpl +
    lda #15
    sta serCount
    jsr checkMenu
+   jsr serRenew
-   jsr serialRead
    bcs +
    jsr serCheck
    jmp -
+   pla
    tay
    pla
    tax
    lda RXBYTE
    rts
serialRead
    php
!if SERIAL != 56 { jsr serWindow }
    sei
    jsr hwRead
    bcc +
    sta RXBYTE
    plp
    sec
    rts
+   plp
    clc
    rts

!if SERIAL = 56 {
    !src "userport.asm"
} else {
    !src "acia.asm"
}

; A serial polling interval can occupy several scanlines with IRQs
; masked. Keep RTS closed and allow the pending split to run first.
; Skip the guard during audio and bulk transfers (raster IRQ off).
serWindow
    lda FLAGS1
    and #$10
    beq +
    lda $d01a
    lsr
    bcc +
-   bit $d011
    bmi +
    lda activeSplit
    sec
    sbc $d012
    cmp #32                 ; cover even a full ACIA timeout and badlines
    bcc -
+   rts
