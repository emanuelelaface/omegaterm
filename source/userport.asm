; C64 User Port as wired for Retroterm / Zimodem. PA2 TX, PB0 RX,
; PB1 RTS, PB2 DTR, PB6 CTS. UP9600 must be off. This polling driver
; never installs an NMI vector. Do not disturb IEC or VIC bank bits.
serByte = $60                ; MoveBytes scratch, unused while on the wire
upPRA  !byte 0
upPRB  !byte 0
upDDRA !byte 0
upDDRB !byte 0
upClock !byte 0
upBits !fill 10,0
hwOpen
    lda $dd00
    sta upPRA
    ora #4
    sta $dd00
    lda $dd02
    sta upDDRA
    ora #4
    sta $dd02
    lda $dd01
    sta upPRB
    lda $dd03
    sta upDDRB
    lda #4
    sta $dd01
    lda #6
    sta $dd03
    lda $02a6
    eor #1
    and #1
    sta upClock             ; 0 PAL 17 clocks/bit, 1 NTSC 18 clocks/bit
    lda #pulseMax
    sec
    sbc pulseWidth
    sta upStart+1
    asl
    asl
    adc upStart+1           ; five bytes per omitted BIT/BEQ pair
    clc
    adc #<upGate
    sta upStart+1
    lda #>upGate
    adc #0
    sta upStart+2
    rts
hwClose
    lda #0
    sta $dd01
    lda upDDRB
    sta $dd03
    lda upPRB
    sta $dd01
    lda $dd00
    and #$fb
    sta upMerge+1
    lda upPRA
    and #4
upMerge
    ora #0
    sta $dd00
    lda upDDRA
    sta $dd02
    rts

; DEN is latched by the VIC on line 48. A mid-frame blank can leave
; DMA active until the lower border, even with D011 bit 4 now clear.
upBlank
    lda $d012
    cmp #250
    bcc upBlank
    rts

; Start immediately after a badline. Only synchronize with the VIC
; while DEN is set. Sprite DMA is kept off throughout User Port I/O.
upWindow
    lda $d011
    and #$10
    beq +
    lda $d011
    clc
    adc #1
    and #7
    sta upRow+1
-   lda $d012
    and #7
upRow
    cmp #4
    bne -
+   rts

; Precompute the ten PA2 levels so neither TX bits nor branch page
; crossings affect their timing. Also used for optional slow init.
upPrepare
    lda $dd00
    and #$fb
    sta upBits
    ora #4
    sta upBits+9
    ldx #1
-   lda upBits
    lsr txValue
    bcc +
    ora #4
+   sta upBits,x
    inx
    cpx #9
    bne -
    rts
hwSend
    jsr upPrepare
-   bit $dd01
    bvs +
    jsr serCheck
    jmp -
+   jsr upWindow
    ldy upClock
    lda upBits
    sta $dd00
    !for k,1,9 {
        lda $02ff,y         ; 4 or 5 cycles with NTSC page crossing
        bit $ea             ; 3
        nop                 ; 2
        lda upBits+k        ; 4
        sta $dd00           ; 4
    }
    bit $ea
    nop
    nop
    nop
    nop
    nop
    rts

; Gate the modem for a fraction of one frame, then keep looking for a
; delayed start. Stop granting bytes before sampling data bit zero.
hwRead
    jsr upWindow
    ldy upClock
    ldx #4
    lda #6
    sta $dd01
    lda #1
upStart
    jmp upGate
upGate
    !for k,1,pulseMax {
        bit $dd01
        beq upFound
    }
    stx $dd01
    bit $dd01
    beq upFound
    ldx #7
-   bit $dd01
    beq upFound
    dex
    bne -
    clc
    rts
upFound
    lda #4
    sta $dd01
    bit $ea
    nop
    nop
    !for k,0,7 {
        lda $dd01
        lsr
        ror serByte
        lda $02ff,y
        nop
    }
    lda $dd01
    lsr
    bcs +
    jmp serError            ; stop bit missing
+   lda serByte
    sec
    rts
