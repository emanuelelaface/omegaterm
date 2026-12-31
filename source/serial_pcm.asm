; Turbo56K $83. Two samples per 8N1 character. A hardware-flow-controlled
; link clocks this player at 7680 or 11520 samples/s. There is no $87
; player in these builds. See also Retroterm, TurboRX (MIT).
playPCM
    jsr audioKeys
    lda #$7b                 ; quick probe PA7+PA2, confirm each key at rest
    sta $dc00
    lda #$ff
    sta $d406
    sta $d40d
    sta $d414
    lda #$49
    sta $d404
    sta $d40b
    sta $d412
    jsr serRenew
!if SERIAL != 56 {
acPcmBegin
    ; Finish any bytes already received during a full-duplex reply.
    lda acHead
    cmp acTail
    beq acPcmLive
acPcmPrefix
    jsr acTake
    tax
    beq acPcmEnd
    jsr acPlay
!if SERIAL = 38 {
    ldy #12
} else {
    ldy #4
}
-   dey
    bne -
    lda acHead
    cmp acTail
    bne acPcmPrefix
acPcmLive
    jsr acReady
acPcmWait
    ldy #0
-   jsr acStatus
    tax
    and #8
    bne acPcmHave
    dey
    bne -
    jsr serCheck
    jmp acPcmWait
acPcmHave
    txa
    and #7
    beq +
    jmp serError
+   jsr acData
    tax
    beq acPcmEnd
    jsr acPlay
    lda $dc01
    and #$b0
    cmp #$b0
    beq acPcmWait
    jsr acHold
    jsr acCapture           ; RDR may fill before we have scanned the keys
    jsr pcmKeys
    bcc pcmDone
    jmp acPcmBegin
acPlay
    and #15
    sta $d418
    txa
    lsr
    lsr
    lsr
    lsr
!if SERIAL = 38 {
    ldy #23
} else {
    ldy #14
}
-   dey
    bne -
    sta $d418
    rts
acPcmEnd
    jsr acHold
} else {
    ; During playback the modem can send consecutive characters. With
    ; the VIC blank, play the previous byte while receiving the next.
    ; X holds the previous packed byte. Each bit gap includes 4 clocks
    ; for LDA, 2 for LSR and 5 for zero-page ROR. The remaining clocks
    ; split the two nibbles, play them, and service the keyboard.
    !macro upPcm .ntsc {
        ldx #0
        ldy #0
        lda #6
        sta $dd01
        lda #1
        jmp .wait
.gap
        jsr serCheck
        lda #1
.wait
        bit $dd01
        beq .start
        bit $dd01
        beq .start
        bit $dd01
        beq .start
        dey
        bne .wait
        beq .gap
.start
        txa
        and #15
        sta $d418
        txa
        lsr
        lsr
        tax
        !for k,1,2 {
            lda $dd01
            lsr
            ror serByte
            txa
            lsr
            tax
        }
        lda $dd01
        lsr
        ror serByte
        !if .ntsc {
            bit $02ff
            bit $02ff
        } else {
            bit $ea
            bit $ea
        }
        lda $dd01
        lsr
        ror serByte
        ldy #0
        nop
        !if .ntsc { bit $ea } else { nop }
        lda $dd01
        lsr
        ror serByte
        stx $d418
        nop
        !if .ntsc { nop }
        lda $dd01
        lsr
        ror serByte
        !if .ntsc {
            bit $ea
            nop
        } else {
            bit $02ff
        }
        lda $dd01
        lsr
        ror serByte
        bit $ea
        !if .ntsc { bit $ea } else { nop }
        lda $dd01
        lsr
        ror serByte
        ldx serByte
        beq .end
        lda $dc01
        and #$b0
        cmp #$b0
        bne .key
        lda #1
        jmp .wait
.key
        lda #4
        sta $dd01
        jsr pcmKeys
        bcc .end
        ldx serByte
        ldy #0
        lda #6
        sta $dd01
        lda #1
        jmp .wait
.end
        lda #4
        sta $dd01
        jmp pcmDone
    }
    lda upClock
    bne +
    jmp upPcmPAL
+   jmp upPcmNTSC
    !align 255,0,0
upPcmPAL
    +upPcm 0
    !align 255,0,0
upPcmNTSC
    +upPcm 1
}
pcmDone
    lda #0
    sta $d418
    rts
pcmKeys
    jsr checkMenu
    lda #$7f
    sta $dc00
    jsr audioStopKey
    bne +
    lda #$ff
    jsr SendByte
-   jsr GetParam              ; consume to the single NUL, leave FE alone
    bne -
    clc
    rts
+   lda #$7b
    sta $dc00
    sec
    rts
