; Foreground owns both TCP directions. Raster IRQs only maintain the display,
; timers and KERNAL keyboard scan. Nothing on the wire is clocked by the VIC.
; $00 = native, $80 = wide, $40 = workspace reused by a download or BASIC.
columns     !byte 0
savedSP     !byte 0
reason      !byte 0
lastCode    !text "00",0
downloadOn  !byte 0
MainPrg
    tsx
    stx savedSP
    cld
    lda #0
    sta reason
    sta connected
    sta downloadOn
    lda $02a6
    eor #1
    and #1
    ror
    ror
    and #$80
    sta _sub0+1             ; 0 PAL / 128 NTSC
    lda #<noNMI
    sta $fffa
    lda #>noNMI
    sta $fffb
    jmp DialStart
noNMI
    rti

; Returning here from any level, including during sound or a disk transfer,
; must restore the ROM, vectors and stack before calling the KERNAL.
NetFailure
    sei
    sta reason
!if SERIAL = 0 {
    lda code
    sta lastCode
    lda code+1
    sta lastCode+1
}
    ldx savedSP
    txs
    jsr RestoreMachine
    lda downloadOn
    beq +
    lda #0
    sta downloadOn
    lda #2
    jsr CLOSE
    jsr CLRCHN
+   lda reason
    cmp #'C'
    bne DialStart
    ; Let the user read the final message and choose BASIC or the menu.
    +StringOut disconnected
-   jsr checkMenu
    jsr READKB
    cmp #$89
    bne +
    ldx $028d
    cpx #2
    beq DialStart
+   cmp #3
    beq ExitPrg
    cmp #13
    bne -
DialStart
    sei
    +DisRoms a
    jsr loadMenu
    +EnKernal a
    cli
    jmp Menu

ExitPrg
    jsr RestoreMachine
    ; BASIC is free to reuse the entire wide display and executable area.
    lda #$40
    sta columns
    sta directoryReleased
    sta muRetired
    lda $2d
    sta $31
    sta $2f
    lda $2e
    sta $32
    sta $30
    +StringOut bye
    jmp BASWRM

RestoreMachine
    sei
    cld
    +DisKernal a
    jsr closeQuiet
    +DisRoms a
    jsr restoreLow
    +DisKernal a
    jsr resetHardware
    +EnKernal a
    bit columns
    bpl +
    jsr CLRSCRN
+
    cli
    rts

!if SERIAL = 0 {
bye !text $93,$8e,"OMEGA SYS49152",$0d,0
disconnected !text 13,$8e,$05,"TCP CLOSED. RET/STOP",13,0

} else {
bye !text $93,$8e,"OMEGATERM SERIAL - SYS 49152",$0d,0
disconnected !text 13,$8e,$05,"SERIAL CLOSED. RETURN MENU / STOP BASIC",13,0
}
StartSession
    sei
    +DisRoms a
    jsr restoreLow
    +EnKernal a
    lda #$7f
    sta $dc0d
    sta $dd0d
    lda $dc0d
    lda $dd0d
    lda #0
    sta $d01a
    sta $d020
    sta $d021
    sta $c6
    sta TEMPCNT2
    sta TIMER1
    sta WTOP
    sta $c7
    lda #1
    sta BLOCKPTR
    lda #8
    sta BLOCKPTR+1
    sta FLAGS1
    lda #25
    sta WBOTTOM
    lda #$16
    sta $d018
    lda #5
    sta $0286
    jsr CLRSCRN
    jsr InitSID
    +DisKernal a
    jsr buildPetTable
    jsr SpriteSetup
    +EnKernal a
    bit columns
    bpl +
    jsr wideInit
+
    jsr StartCRSR
    jsr enableRaster
    jsr netClock
    cli

; Cursor data must be captured after a bulk screen update. Within bursts
; leave the cursor hidden, including when a parameter needs another READ.
TerminalLoop
!if SERIAL = 0 {
    dec keyDelay
    bne +
    jsr scanMenu
+   lda $c6
    beq +
    jsr Keyboard
+   lda rxLeft
    ora rxLeft+1
    bne HaveByte
    jsr StartCRSR
IdleLoop
    jsr BlinkCRSR
    lda $c6
    beq +
    jsr Keyboard
+   jsr netRenew
    jsr netRefill
    bcs +
    jsr NoChar
    jmp paceIdle
+   jsr StopCRSR
HaveByte
    jsr rxPop
} else {
!if SERIAL = 56 {
    lda $c6
    beq +
    jsr Keyboard
+   lda upCount
    cmp upNext
    bcs HaveByte
}
    jsr StartCRSR
IdleLoop
    jsr BlinkCRSR
    jsr checkMenu
    lda $c6
    beq +
    jsr Keyboard
+   jsr serialRead
    bcs +
    jsr NoChar
    jmp IdleLoop
+   jsr StopCRSR
!if SERIAL = 56 {
    jmp +
HaveByte
    jsr serialRead
+
}
    lda RXBYTE
}
    cmp #$ff
    beq enterCmd
    cmp #$fe
    beq leaveCmd
    bit FLAGS1
    bmi Dispatch
    bvs TerminalLoop        ; consume optional speech stream
    jsr CharOut
    lda SNDSTATUS
    bne +
    lda TIMER1
    bne +
    jsr Beep
    inc TIMER1
!if SERIAL = 0 {
+   lda FLAGS1
    and #$10
    bne TerminalLoop          ; keep split-screen raster latency low
    bit columns
    bpl +
    jsr wFast
    jmp TerminalLoop
+   sei
    +DisKernal a
    jsr runText
    +EnKernal a
    cli
    jmp TerminalLoop
} else {
+   jmp TerminalLoop
}
enterCmd
    lda FLAGS1
    ora #$80
    sta FLAGS1
    jmp TerminalLoop
leaveCmd
    jsr CmdFE
    jmp TerminalLoop
Dispatch
    cmp #$80
    bcc leaveCmd
    cmp #MAXCMD+1
    bcs leaveCmd
    asl
    tax
    sei
    +DisKernal a
    jsr pickCmd
    +EnKernal a
    cli
    jsr NoChar
    jsr StartCRSR
CallCmd
    jsr CmdFE
    jmp TerminalLoop

Keyboard
    jsr checkMenu
!if SERIAL = 56 {
    bit FLAGS1              ; a command can take two bursts. Keep the key for
    bpl +                   ; later, except RUN/STOP and F8
    lda $0277
    cmp #3
    beq +
    cmp #$8c
    bne keyDone
+
}
    jsr READKB
    beq keyDone
    cmp #$89                ; C=+F1 and SHIFT+F1 share a PETSCII code
    bne +
    ldx $028d
    cpx #2
    bne +
    jmp localMenu
+
    cmp #3
    bne +
    jmp ExitPrg
+   cmp #$8c                 ; F8 or C= + F7
    bne +
    lda #0
    jmp NetFailure
+   cmp #$a7                 ; C= + M
    bne +
    lda SNDSTATUS
    eor #$ff
    sta SNDSTATUS
!if SERIAL != 56 {
    bit columns
    bmi keyDone
    lda #3
    sta $d015
    sta TEMPCNT2
    eor $07f8
    sta $07f8
}
    rts
+   bit FLAGS1
    bmi keyDone
    cmp #$8d
    bne +
    lda #10
+   jmp SendByte
keyDone
    rts

enableRaster
    lda #<Irq
    sta $0314
    lda #>Irq
    sta $0315
    lda $d011
    and #$7f
    ora #$10
    sta $d011
    lda #251
    sta $d012
    lda #$ff
    sta $d019
    lda #1
    sta $d01a
    rts

; Native command adapters. All responses are one binary socket write, even
; when the payload contains zero, $fe or $ff.
CmdA2
    sei
    +DisKernal a
    jsr buildID
sendReply
    +EnKernal x
    cli
    jmp SendBuffer
CmdA3
    jsr GetParam
    bpl +
    cmp #MAXCMD+1
    bcs +
    and #$7f
    tax
    sei
    +DisKernal a
    lda CmdParTable,x
    +EnKernal x
    cli
    jmp SendByte
+   lda #$80
    jmp SendByte
CmdA4
    jsr GetParam
    sei
    +DisKernal x
    jsr buildSetup
    jmp sendReply
CmdB4
    lda CURRCOLUMN
    sta txBuf
    lda CURRLINE
    sec
    sbc WTOP
    sta txBuf+1
    lda #2
    jsr SendBuffer
    jmp CmdFE

Cmd93
    jsr bulkStart
    jmp muHeader
Cmd82
    jsr GetParam
    tay
    jsr GetParam
    tax
_Cmd82
    sty BYTECNT
    stx BYTECNT+1
    jsr bulkStart
    jsr receiveBlock
    jmp bulkEnd
Cmd85
    sei
    +DisKernal a
    ldx #0
    ldy #0
-   jsr GetParam
    cmp #25
    bcc +
    inx
+   sta regtable,y
    iny
    cpy #25
    bne -
    cpx #0
    beq +
    lda #'S'
    sta recovery
    jsr RTTReset               ; reject the whole table, keep the stream
+   +EnKernal a
    cli
    rts
Cmd86
    sei
    bit columns
    bpl +
    jsr wideDisk
+
    +DisRoms a
    jsr saveForDisk
    jsr _Cmd86
    jsr restoreLow
    +EnKernal a
    bit columns
    bpl +
    jsr wideInit
+
    lda #0
    sta $c6
    cli
    jmp CmdFE
Cmd87
!if SERIAL = 0 {
    jsr bulkStart
    jsr playDigi
    jmp digiFinish
Cmd89
    jsr bulkStart
    bit columns
    bvs +                    ; a program has taken the memory of the player
    jsr playHifi
    jmp digiFinish
+   jsr GetParam
    lda #0
    jsr SendByte
digiFinish
    jsr buildPetTable        ; release temporary use of $f300
    jmp soundEnd
} else {
    ; Unsupported command. Never enter the UCI-only sample player.
    jmp CmdFE
}
Cmd83
    jsr bulkStart
    jsr playPCM
    jsr soundEnd
    rts                       ; wait for CMDOFF (RetroBBS pads with zeroes)
Cmd84
    jsr bulkStart
    jsr playSID
    jsr soundEnd
    jmp CmdFE
soundEnd
    +EnKernal a
    lda #$ff
    sta $dc00
    jsr InitSID
bulkEnd
    +EnKernal a
    lda BORDERCLR
    sta $d020
    jsr enableRaster
    cli
    rts
bulkStart
    sei
    lda #0
    sta $d01a
    sta $d015
    lda $d020
    sta BORDERCLR
    lda $d011
    and #$6f
    sta $d011
!if SERIAL = 56 { jsr upBlank }
    +DisKernal a
    rts

!if SERIAL = 0 {
paceIdle
    ; Space out sustained empty polls only. Do not throttle queued bytes,
    ; pending parameters, audio, disk blocks or bulk reads.
    lda idleCount
    cmp #3
    bcs idlePause
    inc idleCount
    jmp IdleLoop
idlePause
    lda $d012
    sta idleLine+1
    ldx #100
-   jsr checkMenu
    lda $c6
    bne idleContinue
    lda $d012
    sec
idleLine
    sbc #0
    cmp #64                  ; about 4 ms at 1 MHz
    bcs idleContinue
    dex
    bne -
idleContinue
    jmp IdleLoop
}
