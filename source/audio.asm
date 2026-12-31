; Native audio has its own clock. Playback never depends on TCP packet timing.
; Both handlers enter at $35 with IRQs masked and the screen disabled.
audioKeys
    lda #0
    sta $dc03
    lda #$ff
    sta $dc02
    lda #$7f                  ; row 7, bit 4 = space
    sta $dc00
    rts

; Called with PA7 selected. Test X separately so C and RUN/STOP
; do not alias Space and X. Keep a held stop key out of the next menu.
; Returns Z=1 on either key and restores the normal Space row.
audioStopKey
    ldx #60                  ; Space
    lda #$10
    bit $dc01
    beq audioKeyDown
    lda #$fb                 ; PA2 / PB7 = X
    sta $dc00
    lda $dc01
    ldx #$7f
    stx $dc00
    and #$80
    bne +
    ldx #23                  ; X
audioKeyDown
    stx $c5
    lda #0
+   rts

!if SERIAL = 0 {
; $83. Expand bytes (low nibble first) into eight pages of 8-bit values.
; Only publish complete pages. The consumer may catch up but can never read
; a half-filled page. $80 ends a partial page without outputting padding.
playPCM
    jsr audioKeys
    lda #$ff
    sta $d406
    sta $d40d
    sta $d414
    lda #$49                 ; Retroterm 8580 digi boost
    sta $d404
    sta $d40b
    sta $d412
    lda #0
    sta pcmReady
    sta pcmRunning
    sta pcmDone
    sta pcmRead+1
    sta pcmIndex
    lda #>pcmRing
    sta pcmRead+2
    sta pcmLow+2
    sta pcmHigh+2
    lda #<pcmIRQ
    sta $fffe
    lda #>pcmIRQ
    sta $ffff
pcmProducer
    jsr checkMenu
    jsr audioStopKey
    bne pcmSpace
    lda #$ff
    jsr SendByte
    ; A cancel request asks RetroBBS to send a zero-terminated tail.
-   jsr GetParam
    bne -
    jmp pcmStop
pcmSpace
    lda pcmReady
    cmp #8
    bcs pcmProducer
    lda rxLeft
    ora rxLeft+1
    bne pcmInput
    jsr netRenew
-   jsr netRefill
    bcc -
pcmInput
    lda rxLeft+1
    beq +
    lda #$ff
    bne ++
+   lda rxLeft
++  sta pcmLimit+1
    lda rxFetch+1
    sta pcmSource+1
    lda rxFetch+2
    sta pcmSource+2
    ldx pcmIndex
    ldy #0
pcmSource
    lda rxBase,y
    beq pcmLast
    pha
    and #$0f
pcmLow
    sta pcmRing,x
    pla
    lsr
    lsr
    lsr
    lsr
pcmHigh
    sta pcmRing+1,x
    iny
    inx
    inx
    beq pcmPage
pcmLimit
    cpy #$ff
    bne pcmSource
    jsr pcmAdvance
    jmp pcmProducer
pcmPage
    jsr pcmAdvance
    inc pcmReady
    inc pcmLow+2
    lda pcmLow+2
    cmp #>(pcmRing+$800)
    bne +
    lda #>pcmRing
    sta pcmLow+2
+   sta pcmHigh+2
    lda pcmReady
    cmp #3                    ; pre-roll 768 samples (~70 ms)
    bcc +
    jsr pcmStart
+   jmp pcmProducer
pcmLast
    iny                       ; consume only the zero, preserve TCP suffix
    jsr pcmAdvance
    lda pcmLow+2
    sta pcmMarker+2
    lda #$80
pcmMarker
    sta pcmRing,x
    inc pcmReady
    jsr pcmStart
-   jsr checkMenu
    lda pcmDone
    beq -
pcmStop
    sei
    lda #$7f
    sta $dc0d
    lda $dc0d
    lda #0
    sta $dc0e
    sta $d418
    ; A cancelled Mahoney record still drains the TCP window. Never
    ; enter the CIA polling copy after stopping this timer.
    sta pcmRunning
    sta pcmReady
    rts

pcmAdvance
    stx pcmIndex
    tya
    clc
    adc rxFetch+1
    sta rxFetch+1
    bcc +
    inc rxFetch+2
+   sty pcmCount
    sec
    lda rxLeft
    sbc pcmCount
    sta rxLeft
    bcs +
    dec rxLeft+1
+   rts

pcmStart
    lda pcmRunning
    bne +
    inc pcmRunning
    lda #0
    sta $dc0e
    sta $dc05
    lda #88                  ; 89 cycles PAL
    ldx $02a6
    bne ++
    lda #92                  ; 93 cycles NTSC
++  sta $dc04
    lda $dc0d
    lda #$81
    sta $dc0d
    lda #$11
    sta $dc0e
    cli
+   rts
pcmIRQ
    pha
    lda $dc0d
    lda pcmReady
    beq pcmReturn
pcmRead
    lda pcmRing
    bmi pcmFinished
    sta $d418
    inc pcmRead+1
    bne pcmReturn
    dec pcmReady
    inc pcmRead+2
    lda pcmRead+2
    cmp #>(pcmRing+$800)
    bne pcmReturn
    lda #>pcmRing
    sta pcmRead+2
pcmReturn
    pla
    rti
pcmFinished
    lda #0
    sta $dc0e
    inc pcmDone
    bne pcmReturn
pcmCount   !byte 0
pcmIndex   !byte 0
pcmDone    !byte 0

} else {
!src "serial_pcm.asm"
}
; $84. One SID frame per raster. Read ahead in the foreground with IRQs
; off, so neither the raster IRQ nor the PCM IRQ ever acquires the UCI.
playSID
    jsr audioKeys
    lda #50
    sta syncIn
    lda #1
    sta STREAMFLAG
sidPacket
    jsr checkMenu
    jsr GetParam
    beq sidDone
    cmp #$ff                 ; optional frame separator
    beq sidPacket
    cmp #4
    bcc skipFrame
    cmp #30
    bcs skipFrame
    sec
    sbc #5
    sta STREAMCNT
    ldx #3
-   jsr GetParam
    sta STREAMBM,x
    dex
    bpl -
    ldx STREAMCNT
    bmi sidFrame
-   jsr GetParam
    sta SIDREGS,x
    dex
    bpl -
sidFrame
    jsr audioStopKey
    bne +
    lda #$ff
    sta STREAMFLAG           ; cancel at the next acknowledged train
+   lda #100                   ; unique low raster byte even on PAL
-   cmp $d012
    beq -
-   cmp $d012
    bne -
    jsr writeFrame
    dec syncIn
    bne sidPacket
    lda #100
    sta syncIn
    lda STREAMFLAG
    jsr SendByte
    jmp sidPacket
skipFrame
    ; A bad frame still has a length. Drain that many bytes and keep
    ; the normal frame count and synchronization replies.
    tax
-   jsr GetParam
    dex
    bne -
    lda #'S'
    sta recovery
    lda #0
    sta STREAMBM+3
    lda #$ff
    sta STREAMCNT
    jmp sidFrame
sidBad
    ; The complete frame is already buffered. Stop at register 24.
    lda #'S'
    sta recovery
sidDone
    rts
syncIn !byte 0

; Register order and hard-restart semantics from the original C64 player.
writeFrame
    lda STREAMBM+3
    and #$fe
    beq writeRegisters
    ldy #0
    asl
    bcc +
    sty $d412
+   asl
    bcc +
    sty $d40b
+   asl
    bcc +
    sty $d404
+   asl
    bcc +
    sty $d413
    sty $d414
+   asl
    bcc +
    sty $d40c
    sty $d40d
+   asl
    bcc writeRegisters
    sty $d405
    sty $d406
writeRegisters
    ldy STREAMCNT
    bmi sidDone
    lda #0
sidNextBit
    cmp #25
    bcs sidBad
    ldx #3
    clc
-   ror STREAMBM,x
    dex
    bpl -
    tax
    bcc +
    pha
    lda regtable,x
    tax
    lda SIDREGS,y
    sta $d400,x
    pla
    tax
    dey
    bmi sidDone
+   inx
    txa
    jmp sidNextBit
