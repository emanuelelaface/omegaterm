; Ultimate Command Interface. Single owner: foreground only.
; The IRQ never touches the command, data or status FIFOs.
uciCtrl = $df1c
uciCmd  = $df1d
uciData = $df1e
uciStat = $df1f
socket = $02d8
connected !byte 0
netTicks = $02d9
code      !text "00",0
req = $02da
got = $02dc
rxLeft = $02de
txOffset = $02e0
txLen = $02e1
; Native-only scratch in unused low RAM above SIDREGS and the drive filename.
; The image viewer swaps this page back before resuming the UCI.
txBuf = $02c0
operation = $02e2
fault     !text "0",0
idleCount = $02e3
flagWait = $02e4
recovery  !byte 0

; CIA2 B free runs at phi2/65536, even while the screen and IRQs are off.
; The timeout is renewed only on PROGRESS in a blocking command.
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
netRenew
    lda #240
    sta netTicks
    rts
keyDelay !byte 1
scanMenu
    lda #32
    sta keyDelay
    jmp checkMenu
netCheck
    dec keyDelay
    bne +
    jsr scanMenu
+   lda $dd0d
    and #2
    beq +
    dec netTicks
    beq netTimeout
+   rts
netTimeout
    lda #$0c                 ; ABORT + CLR_ERR
    sta uciCtrl
    lda #'T'
    jmp NetFailure
; Preserve the failing operation and phase until the next menu.
netMalformed
    sta fault
    lda #$0c
    sta uciCtrl
    lda #'P'
    jmp NetFailure
netBadStatus
    lda #2                   ; reject any unread reply
    sta uciCtrl
    lda #'E'
    jmp NetFailure

; A = opcode. No read/modify/write instructions on any UCI register.
netBegin
    pha
-   jsr netCheck
    lda uciCtrl
    and #$3f                 ; state, error, abort/accept pending, busy
    bne -
    lda uciCtrl              ; no new push on a single transient idle bit
    and #$3f
    bne -
    lda #3
    sta uciCmd
    pla
    sta uciCmd
    rts
netHandle
    jsr netBegin
    lda socket
    sta uciCmd
    rts
; Only re-sample the non-destructive flags. Reading either FIFO advances
; its pointer, so never re-read a byte or re-submit a completed command.
; X and Y survive, including a wait in the middle of a receive burst.
waitFlag
    sta flagMask+1
    lda #96
    sta flagWait
-   jsr netCheck
    lda uciCtrl
flagMask
    and #$80
    bne flagReady
    dec flagWait
    bne -
    clc
    rts
flagReady
    sec
    rts

needHeader
    bit uciCtrl
    bmi flagReady
    lda #$80
    jsr waitFlag
    bcs flagReady
    lda #'3'
    jmp netMalformed
needByte
    lda #$80
    jsr waitFlag
    bcs flagReady
    lda #'5'
    jmp netMalformed

moreParts = $02e6
netPush
    lda #1
    sta uciCtrl
waitReply
    lda #0
    sta moreParts
-   jsr netCheck
    lda uciCtrl
    and #$38
    beq -
    cmp #$10
    beq -
    cmp #$20
    beq verifyLast
    cmp #$30
    bne badState
    lda uciCtrl
    and #$38
    cmp #$30
    bne -
    lda operation
    cmp #'R'
    bne unexpectedState
    inc moreParts
    lda #'0'                 ; only the final part carries socket status
    rts
badState
    lda uciCtrl
    and #8
    beq -
unexpectedState
    lda #'1'
    jmp netMalformed
verifyLast
    lda uciCtrl
    and #$38
    cmp #$20
    bne -
    ldx #0
-   bit uciCtrl
    bvs +
    lda #$40
    jsr waitFlag
    bcs +
    lda #'2'
    jmp netMalformed
+   lda uciStat
    sta code,x
    inx
    cpx #2
    bne -
    ; DATA_ACC discards any further status text, as specified by UCI.
    lda code
    cmp #'0'
    beq +
    jmp netBadStatus
+   lda code+1
    rts
netOK
    jsr netPush
    cmp #'0'
    beq +
    jmp netBadStatus
+   rts
netAccept
    bit uciCtrl
    bpl ackReply
    ; A late DATA_AV deassertion must not invalidate an exact-length read.
    lda #96
    sta flagWait
-   bit uciCtrl
    bpl ackReply
    dec flagWait
    bne -
    lda #'6'
    jmp netMalformed
ackReply
    lda #2
    sta uciCtrl
    rts

; Acquire interface after checking its read-only ID. Host is already ASCII.
netConnect
    lda uciCmd
    cmp #$c9
    beq +
    lda #'I'
    jmp NetFailure
+   lda #'O'
    sta operation
    lda #0
    sta recovery
    sta idleCount
    jsr netClock
    lda #$0c
    sta uciCtrl
    lda #7
    jsr netBegin
    lda port
    sta uciCmd
    lda port+1
    sta uciCmd
    ldx #0
-   lda host,x
    sta uciCmd
    inx
    cmp #0
    bne -
    jsr netOK
    jsr needHeader
    lda uciData
    sta socket               ; handle 0 is valid
    inc connected
    lda #0
    sta rxLeft
    sta rxLeft+1
    jmp netAccept
; Binary writes, including NUL. Short successful sends resume at the next byte.
SendByte
    sta txBuf
    lda #1
SendBuffer
    sta txLen
    lda #'W'
    sta operation
    lda #0
    sta txOffset
txMore
    jsr netRenew
txRetry
    lda #$11
    jsr netHandle
    ldx txOffset
-   lda txBuf,x
    sta uciCmd
    inx
    cpx txLen
    bne -
    jsr netOK
    bit uciCtrl
    bmi +
    lda #$80
    jsr waitFlag
    bcs +
    jmp ackReply              ; legacy status-only WRITE
+   lda uciData
    sta sent
    jsr needHeader
    lda uciData
    bne badWrite
    jsr netAccept
    lda sent
    beq txRetry               ; explicit zero progress, same timeout budget
    clc
    adc txOffset
    bcs badWrite
    sta txOffset
    lda txOffset
    cmp txLen
    bcc txMore
    bne badWrite
    rts
badWrite
    lda #'4'
    jmp netMalformed
sent = $02e5

noData
    ; A nonblocking empty read and a socket error can both be reported
    ; as $ffff / 02. Only treat explicit fatal errno values as failures.
    ; Unknown/absent suffixes retain compatibility with older firmware.
    ; Two of at most 256 status bytes were already consumed by netPush.
    ldx #0
    ldy #255
-   bit uciCtrl
    bvc ++
    dey
    beq stuckStatus
    lda uciStat
    sec
    sbc #'0'
    cmp #10
    bcs +
    sta errorDigit
    txa
    asl
    sta errorTwice
    asl
    asl
    clc
    adc errorTwice
    adc errorDigit
    tax
    jmp -
+   ldx #0
    beq -
++  cpx #9                     ; EBADF
    beq readFailure
    cpx #104                   ; ECONNRESET
    beq readFailure
    cpx #107                   ; ENOTCONN
    beq readFailure
    jsr netAccept
    clc
    rts
errorDigit = txBuf
errorTwice = txBuf+1
stuckStatus
    lda #'6'
    jmp netMalformed
readFailure
    jmp netBadStatus
; Status 02 is the target's no-payload result. Accept an empty FIFO,
; a zero count, or the usual -1. Require that there is no payload left.
emptyReply
    bit uciCtrl
    bmi +
    lda #$80
    jsr waitFlag
    bcs +
    jmp noData
+   jsr readCount
    beq noData
    lda got
    ora got+1
    beq noData
    bne badRead

readCount
    jsr needHeader
    lda uciData
    sta got
    jsr needHeader
    lda uciData
    sta got+1
    and got
    cmp #$ff
    rts


peerClosed
    lda #2
    sta uciCtrl
    lda #0
    sta connected           ; target closed the handle on TCP EOF
    lda #'C'
    jmp NetFailure
badRead
    lda #'4'
    jmp netMalformed
; Request req bytes to (netPtr). Returns C=1 and got, or C=0 if no data.
; The two FIFO header bytes are a *signed* little-endian count.
netRead
    jsr checkMenu
    lda #'R'
    sta operation
    lda #$10
    jsr netHandle
    lda req
    sta uciCmd
    lda req+1
    sta uciCmd
    jsr netPush
    cmp #'1'
    beq peerClosed
    cmp #'2'
    beq emptyReply
    cmp #'0'
    beq +
    jmp netBadStatus
+   jsr readCount
    bne +
    lda moreParts
    bne badRead
    jmp noData
+   lda got
    ora got+1
    bne +
    lda moreParts
    bne badRead
    beq peerClosed
+
    lda req
    cmp got
    lda req+1
    sbc got+1
    bcc badRead
    lda moreParts
    beq +
readChecked
    jmp splitRead
+   ; The FIFO is stable in Data Last. Patch four absolute,X stores once
    ; per full reply. X steps by four, avoiding a pointer increment per byte.
    ; Always leave 1..4 bytes for the checked tail, including on an exact
    ; page boundary. Short replies bypass setup entirely.
    ; High profile: stable replies can be copied while polling CIA1.
    lda netPtr+1
    cmp #$f3
    bcc normalRead
    cmp #$fc
    bcs normalRead
    lda digiPeriod
    cmp #47
    bcs normalRead
    lda pcmRunning
    beq normalRead
    lda pcmReady
    cmp #3
    bcc normalRead
    jmp digiFastCopy
normalRead
    ldy #0
    lda got+1
    bne burst
    lda got
    cmp #96
    bcs burst
    jmp rxTail
burst
    ; Hide the ROM for address setup only. IRQs can run during the copy.
    lda $01
    and #2
    beq burstBanked
    lda FLAGS1
    and #$10
    bne readChecked          ; avoid banking KERNAL out across a split
    php
    sei
    +DisKernal a
    jsr prepareStores
    +EnKernal a
    plp
    jmp burstLoop
burstBanked
    jsr prepareStores         ; PCM timer IRQs can continue uninterrupted
burstLoop
    bit uciCtrl
    bmi stores
    jsr needByte
stores
    !for k,0,3 {
        lda uciData
        sta $ffff,x
    }
    txa
    clc
    adc #4
    tax
    bcs nextPage
    dey
    bne burstLoop
    beq burstEnd
nextPage
    ; Update each high byte. X must be zero when burstLoop resumes.
    ldx #4*6
-   inc stores+5-6,x
    txa
    sec
    sbc #6
    tax
    bne -
    inc netPtr+1
    dey
    beq burstEnd
    jmp burstLoop
burstEnd
    txa
    tay
rxTail
-   bit uciCtrl
    bmi +
    jsr needByte
+   lda uciData
    sta (netPtr),y
    iny
    cpy got
    bne -
groupsHi = txOffset            ; no concurrent writes

rxDone
    jsr netAccept
    lda #0
    sta idleCount
    jsr netRenew
    sec
    rts

; One unread suffix shared by text, commands, binary transfers and sound.
; Writing to RAM under KERNAL works with either $35 or $37.
netRefill
    lda #<packetSize
    sta req
    lda #>packetSize
    sta req+1
    lda #<rxBase
    sta netPtr
    sta rxFetch+1
    lda #>rxBase
    sta netPtr+1
    sta rxFetch+2
    jsr netRead
    bcc +
    lda got
    sta rxLeft
    lda got+1
    sta rxLeft+1
+   rts

; Nonempty buffer only. Preserve caller's memory map and interrupt mask.
rxPop
    php
    sei
    ldx $01
    lda #$35
    sta $01
rxFetch
    lda rxBase
    stx $01
    plp
    inc rxFetch+1
    bne +
    inc rxFetch+2
+   ldx rxLeft
    bne +
    dec rxLeft+1
+   dec rxLeft
    rts

; Parameters may straddle arbitrary TCP boundaries, including after $ff.
; Retain X/Y, return N/Z from A. No interpretation of the payload.
GetParam
    txa
    pha
    tya
    pha
    lda rxLeft
    ora rxLeft+1
    bne +
    jsr netRenew
-   jsr netRefill
    bcc -
+   jsr rxPop
    sta RXBYTE
    pla
    tay
    pla
    tax
    lda RXBYTE
    rts

; A multi-part READ has only one header, even with many DATA_ACC cycles.
; Never consume past the declared count. A subsequent part is a continuation
; of this command, not another socket read. Y is the destination offset.
splitRead
    ldy #0
    ldx got+1
splitNext
    bit uciCtrl
    bmi splitByte
    lda moreParts
    bne splitContinue
    jsr needByte              ; final part shorter than advertised
splitByte
    lda uciData
    sta (netPtr),y
    iny
    bne +
    inc netPtr+1
    dex
+   cpx #0
    bne splitNext
    cpy got
    bne splitNext
    lda moreParts
    beq splitDone
    ; A final status-only part is legal. No further payload may follow.
    jsr nextPart
    lda moreParts
    bne splitExtra
splitDone
    jmp rxDone
splitContinue
    ; Confirm the end of the part on the status register before
    ; acknowledging it. Never re-read a FIFO byte.
    lda #$80
    jsr waitFlag
    bcs splitByte
    jsr nextPart
    jmp splitNext
nextPart
    bit uciCtrl
    bmi splitExtra
    txa
    pha
    jsr ackReply
    jsr waitReply
    cmp #'0'
    beq +
    jmp netBadStatus
+   pla
    tax
    rts
splitExtra
    lda #'6'
    jmp netMalformed

; During stable Data Last reads, move two bytes per timer tick. The IRQ
; uses a self-modifying cursor; Y owns that cursor only inside this loop.
digiFastCopy
    sei
    ldy digiRead+1
    lda digiRead+2
    sta pollRead+2
    lda netPtr
    sta pollStore1+1
    sta pollStore2+1
    lda got+1
    sta groupsHi
pollPage
    lda netPtr+1
    sta pollStore1+2
    sta pollStore2+2
    ldx #0
    lda groupsHi
    bne +
    lda got
    and #$fe
    beq pollFinish
    bne ++
+   lda #0
++  sta pollLimit+1
    jsr needHeader             ; validate FIFO before starting each page
pollWait
    bit $dc0d
    bpl pollWait
pollRead
    lda digiBase,y
    sta $d418
    iny
    beq pollWrapJump
    lda uciData
pollStore1
    sta $ff00,x
    inx
    lda uciData
pollStore2
    sta $ff00,x
    inx
pollLimit
    cpx #0
    bne pollWait
    lda groupsHi
    beq pollFinish
    inc netPtr+1
    dec groupsHi
    jmp pollPage
pollFinish
    sty digiRead+1
    lda pollRead+2
    sta digiRead+2
    cli
    lda got
    lsr
    bcc +
    txa
    tay
    jmp rxTail
+   jmp rxDone
pollWrapJump
    jmp pollWrap
