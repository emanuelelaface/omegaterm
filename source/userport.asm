; C64 User Port as wired for Retroterm / Zimodem. PA2 TX, PB0 RX,
; PB1 RTS, PB2 DTR, PB6 CTS. UP9600 must be off. This polling driver
; never installs an NMI vector. Do not disturb IEC or VIC bank bits.
;
; Many Wi-Fi modems read RTS in software and can send two bytes for a single
; request. Zimodem on an ESP8266 also sends one about 1.4 ms after RTS has
; been released, a quarter of a second after each key. So never ask for a
; byte at a time. Open RTS only while no badline can stop the CPU, take
; whatever arrives back to back, then close it and go on listening.
serByte = $60                ; MoveBytes scratch, unused while on the wire
upLimit = 12                 ; RTS closes about here. A byte can begin up to 37
                             ; lines later, and the first badline is on 51
upBulk  = 100                ; lines in a burst while the screen is off
upLate  = 8                  ; 256 cycles each, listening after RTS has closed
upSize  = 96
upBurst = 50                 ; more than fit in 100 lines plus upLate
upPRA  !byte 0
upPRB  !byte 0
upDDRA !byte 0
upDDRB !byte 0
upClock !byte 0
upLines !byte 0              ; upLimit plus the lines from 256 on
upBits !fill 10,0
upTemp  !byte 0
upFaults !byte 0             ; 8 more per missing stop bit, 1 less per good byte
upNext  !byte 1              ; received and not yet used: upNext to upCount
upCount !byte 0
upFifo  !fill upSize,0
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
    lsr
    lda #upLimit+312-256
    bcc +
    lda #upLimit+263-256
+   sta upLines
    ldx #0
    stx upFaults
    stx upCount
    inx
    stx upNext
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

; Return C=1 and the next byte in A, or C=0. Trashes X and Y.
hwRead
    ldx upCount
    cpx upNext
    bcs upWaiting
    ldx #0
    stx upCount
    inx
    stx upNext
    jsr upListen
    ldx upCount
    cpx upNext
    bcs upTake
    rts
upWaiting
    cpx #upSize-upBurst
    bcs upTake
    lda $d011               ; the border is short, use it even with bytes left
    and #$10
    beq upTake
    jsr upListen
upTake
    lda upFaults
    beq +
    dec upFaults
+   ldx upNext
    inc upNext
    lda upFifo,x
    sec
    rts

; Find out how many lines are left and take what arrives until then.
; Nothing happens while the VIC draws the picture, from line 51 to 243.
; With a split screen let the raster interrupt of line 251 run first.
upListen
    ldx $d012               ; before bit 8, or line 0 could pass for line 256
    lda $d011
    bmi upBorder
    and #$10
    beq upBlanked
    cpx #upLimit-6
    bcc upTop
    cpx #244
    bcc upNever
    lda FLAGS1
    and #$10
    bne upNever
upBorder
    lda upLines             ; modulo 256, so this is right for 244-255 too
    bne upLeft
upTop
    lda #upLimit
upLeft
    stx upTemp
    sec
    sbc upTemp
    bne upTimer
upNever
    rts
upBlanked
    lda #upBulk
upTimer
    ; 64 cycles per line on CIA1 timer B. After zero it goes on from
    ; $ffff, and a negative high byte means that the time is over.
    ldx #0
    stx upTemp
    lsr
    ror upTemp
    lsr
    ror upTemp
    sta $dc07
    lda upTemp
    sta $dc06
    lda #$11
    sta $dc0f
    lda #$ff
    sta $dc07
    ldx upCount
    lda upFifo,x            ; the loop stores the last byte when a new one starts
    sta serByte
    lda upClock
    bne +
    jmp upReadPAL
+   jmp upReadNTSC
upDone
    lda serByte
    sta upFifo,x
    stx upCount
    rts

; No stop bit. Keep the byte so that the length of a block stays right, and
; resynchronize. Give up only when it goes on, as with a wrong speed.
upBad
    lda #4
    sta $dd01
    jsr upIdle
    lda upFaults
    clc
    adc #8
    sta upFaults
    bpl upDone
    jmp serError

; RTS is closed. Wait until the line has been quiet for a whole byte.
upIdle
    lda #64                 ; do not hang on a line that stays low
    sta upTemp
    lda #1
--  ldy #18
-   bit $dd01
    beq +
    dey
    bne -
    rts
+   dec upTemp
    bne --
    rts

; Up to 13 cycles pass before a start bit is seen. Sample each bit 19 (PAL)
; or 20 (NTSC) cycles after that, plus 17.1 or 17.8 cycles per bit. Look for
; the next start bit less than ten bits after the previous one. X is the
; last position used in upFifo.
!macro upRead .ntsc {
    lda #6
    sta $dd01
    lda #1
.wait
    bit $dd01               ; 13 cycles per turn
    beq .byte
    ldy $dc07
    bpl .wait
    bit $dd01
    beq .byte
    ldy #4
    bit $dd01
    beq .byte
    sty $dd01
.last
    bit $dd01               ; 10 or 11 cycles from one look to the next
    beq .byte
    ldy $dc07
    bit $dd01
    beq .byte
    cpy #256-upLate
    bcs .last
    jmp upDone
.byte
    lda serByte             ; 3
    sta upFifo,x            ; 5
    inx                     ; 2
    !if .ntsc { bit $ea } else { nop }
    !for k,0,6 {
        lda $dd01           ; 4
        lsr                 ; 2
        ror serByte         ; 5
        !if .ntsc AND (k != 3) { bit $ea } else { nop }
        nop
        nop
    }
    lda $dd01
    lsr
    ror serByte
    ldy $dc07               ; 4
    bmi .over               ; 2
    lda $dd01               ; stop bit
    lsr
    bcc .bad
    lda #1
    jmp .wait
.over
    lda #4
    sta $dd01
    lda #1
    jmp .last
.bad
    jmp upBad
    !if >.wait != >.byte { !error "User Port polling crossed a page" }
}
!macro upAlign {             ; keep the polling loops and .byte in one page
    !if >* != >(*+45) { !align 255,0,0 }
}
    +upAlign
upReadPAL
    +upRead 0
    +upAlign
upReadNTSC
    +upRead 1
