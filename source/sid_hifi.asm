; OmegaTerm $89: Mahoney audio with twice the samples of $87, about 31 kHz.
;
; No interrupt here. Every path writes $d418 once every 32 cycles, including
; all the UCI work: "jsr hfPlay" takes 22 of them and leaves 10 to the code in
; front of the next one. With the screen and the sprites off the VIC-II never
; steals a cycle. Both ways out of a branch must take the same time, and a
; branch must stay in its page. tests/test_sid_hifi.py checks every interval.
;
; A record has 512 samples: byte 2n is sample n, byte 2n+1 is sample 256+n.
; They fill two pages of the ring. hfCopy stores a pair per sample while it
; plays, all the other work is done in the remaining half of the time. A last
; byte of $f0 or more ends the stream.
hfRing = $f3                    ; 12 pages. The RX buffer is empty while playing
hfTop = $ff
hfEmpty = 119                   ; see hfReady
hfAhead = 5                     ; records to have before starting
hfRoom = 237                    ; start nothing too near to the end of a page
hfRunTime = 11                  ; samples played by hfRun before hfCopy

hfReady = $1c                   ; pages after this one, +119: bit 6 = room for two
hfVars = $57
hfNext = hfVars                 ; page to play after this one
hfPage = hfVars+1               ; first page of the record on its way
hfLeft = hfVars+2               ; bytes missing from it
hfAsk = hfVars+4                ; bytes to ask for
hfEnd = hfVars+6                ; pairs it has, with this reply
hfGot = hfVars+7                ; 0: playing. <0: records to wait for. >0: stopped
hfCredit = hfVars+8             ; records before the next credit
hfEof = hfVars+9
hfTwo = hfVars+10               ; 2, accepts a reply
hfPairs = hfVars+11             ; pairs to copy, minus one
hfCount = hfVars+12             ; bytes in the reply, minus one
hfFirst = hfVars+14             ; Y on entry to hfRun
hfIndex = hfVars+15             ; minus the pairs of this run
hfTo = hfVars+16                ; where they end in the record
hfSpare = hfVars+17             ; only to spend time

hfPlay
    lda $f300,y                 ; page set by hfWrap
hfOut1
    sta $d418                   ; "lda" when silent
hfStep
    iny
    rts

; Y counts up to 256. The addresses are biased to end with it.
hfCopy
    lda $f200,y                 ; always in the next page: 5 cycles
hfOut2
    sta $d418
    lda uciData
hfToA
    sta $f200,y
    lda uciData
hfToB
    sta $f300,y
    iny
    bne hfCopy
hfLast
    lda $f300
    nop
hfOut3
    sta $d418
hfResume
    ldy #0
    jsr hfStep
    nop

; Play until there is something to do: the reply to a command, or room in the
; ring. Then hfTask has 17 samples before the end of the page.
hfWait
    jsr hfPlay
    beq hfWrap
hfWhat
    bit uciCtrl                 ; or hfReady
    cpy #hfRoom
    nop
    jsr hfPlay
    beq hfWrap
    bvc hfWait5
    bcs hfWait3
    nop
    nop
    jsr hfPlay
hfTask
    jmp hfDoRead                ; only the low byte changes
hfWait5
    nop
hfWait3
    jmp hfWait

; Next page. With nothing ready it starts with a copy of the last sample.
hfWrap
    lda hfNext
    sta hfPlay+2
    jsr hfPlay
    lda hfReady
    cmp #hfEmpty
    beq hfDry
    ldx hfNext
    jsr hfPlay
    lda hfGot
    bne hfDry
    dec hfReady
    jsr hfPlay
    stx hfLast+2
    dex
    stx hfCopy+2
    jsr hfPlay
    lda hfPages-hfRing+1,x
    sta hfNext
    nop
    jsr hfPlay
    ldx #2                      ; hfAck and hfPaid want it
    nop
    bit hfSpare
    jmp hfWait

; Nothing to play. Stand still until there are enough records.
hfDry
    lda hfEof
    bne hfReturn
    lda hfGot
    bne hfStill
    lda #256-hfAhead
    jsr hfSilence
    jsr netRenew
hfStill
    jsr netCheck                ; timeout and menu key
    jmp hfWait

hfSilence
    sta hfGot
    lda #hfEmpty
    sta hfReady
    lda #$ad                    ; lda $d418: keep the last level
hfSetOut
    sta hfOut1
    sta hfOut2
    sta hfOut3
hfReturn
    rts

hfPages
    !for .p, hfRing+1, hfTop-1 { !byte .p }
    !byte hfRing
!if <hfPages > $f0 { !error "hfPages: indexing must cross a page" }

hfDoRead    jmp hfRead
hfDoReply   jmp hfReply
hfDoRun     jmp hfRun
hfDoAck     jmp hfAck
hfDoService jmp hfService
hfDoPaid    jmp hfPaid
!if >hfDoRead != >hfDoPaid { !error "hfTask: two pages" }

hfTooMuch
    jmp badRead
hfClosed
    jmp peerClosed
hfNothing
    cpx #$ff
    beq hfClosed
    jsr hfPlay
    lda hfTwo
    sta uciCtrl
    jmp hfKeys                  ; the only chance to stop before the first record

; The reply is there. The first two bytes are its length. None at all when the
; data are late ($ffff) or the connection is closed (0).
hfReply
    ldx uciData
    jsr hfPlay
    txa
    sec
    sbc #1
    tax
    nop
    jsr hfPlay
    lda uciData
    sbc #0
    sta+2 hfCount+1
    jsr hfPlay
    lda hfCount+1
    bmi hfNothing
    lsr
    bit hfSpare
    jsr hfPlay
    stx hfCount
    txa
    ror
    sta hfPairs                 ; an odd byte counts as a pair: see hfHalf
    jsr hfPlay
    clc
    lda hfLeft
    sbc hfCount
    tax
    jsr hfPlay
    lda hfLeft+1
    sbc hfCount+1
    sta+2 hfLeft+1
    jsr hfPlay
    bcc hfTooMuch
    stx hfLeft
    ldx #<hfDoRun
    bit hfSpare
    jsr hfPlay
    lda hfEnd
    adc hfPairs                 ; C = 1
    sta+2 hfEnd
    jsr hfPlay
    stx hfTask+1
    bit hfSpare
    jmp hfWait
; Copy as many pairs as fit in this page, then come back for the others. Y
; has to count up to 256, so X = index of the sample after the last pair.
hfRun
    sty+2 hfFirst
    jsr hfPlay
    lda hfFirst                 ; C = 0 from hfWait
    adc #hfRunTime+2
    adc hfPairs
    tax
    jsr hfPlay
    bcs hfMore
    dex
    lda #<hfDoAck
    sta hfTask+1
    jsr hfPlay
    lda hfPairs
    eor #$ff
    sta hfIndex
    nop
    jsr hfPlay
    lda hfEnd
    sta+2 hfTo
    jmp hfSet
hfMore
    stx hfPairs
    ldx #254
    nop
    jsr hfPlay
    lda hfFirst
    adc #hfRunTime+1            ; C = 1
    sta hfIndex
    nop
    jsr hfPlay
    lda hfEnd
    sbc hfPairs                 ; C = 0
    sta+2 hfTo
hfSet
    jsr hfPlay
    stx hfCopy+1
    stx hfLast+1
    nop
    jsr hfPlay
    stx hfResume+1
    ldx hfTo
    bit hfSpare
    jsr hfPlay
    stx hfToA+1
    stx hfToB+1
    nop
    jsr hfPlay
    lda #0
    cmp hfTo                    ; C = 1 at the end of the record: index 256
    nop
    bit hfSpare
    jsr hfPlay
    lda hfPage
    sbc #0
    tax
    bit hfSpare
    jsr hfPlay
    stx hfToA+2
    inx
    stx hfToB+2
    jsr hfPlay
    ldy hfIndex
    ldx #2
    nop
    nop
    bit hfSpare
    jmp hfCopy                  ; after 23 cycles, not 18: there is no jsr

hfAck
    stx uciCtrl                 ; 2
hfAccepted
    jsr hfPlay
    lda hfLeft
    ora hfLeft+1
    cmp #1
    nop
    jsr hfPlay
    bcc hfRecord
    lda hfLeft                  ; a part is still missing
    sta hfAsk
    lsr
    jsr hfPlay
    bcs hfHalf
    lda hfLeft+1
    sta hfAsk+1
    nop
    jsr hfPlay
    ldx #$10
    inc hfSpare
    jmp hfSend

; A whole record. Go on when there is room for the next.
hfRecord
    inc hfReady
    nop
    jsr hfPlay
    inc hfReady
    ldx #2
    stx hfLeft+1
    jsr hfPlay
    stx hfAsk+1
    lda #0
    sta hfAsk
    nop
    jsr hfPlay
hfTail
    lda $f4ff                   ; its last sample
    cmp #$f0
hfGuard
    sta $f500                   ; the next page, see hfWrap
    jsr hfPlay
    bcs hfFinal
    ldx hfGuard+2
    stx+2 hfPage
    jsr hfPlay
    inx
    stx hfTail+2
    nop
    nop
    jsr hfPlay
    lda hfPages-hfRing,x
    tax
    bit hfSpare
    jsr hfPlay
    stx hfGuard+2
    lda #<hfDoService
    sta hfTask+1
    jsr hfPlay
    lda hfAsk                   ; 0
    sta hfWhat+2
    jmp hfWait
hfFinal
    inc hfEof                   ; the UCI stays idle, so hfTask never runs
    nop
    jsr hfPlay
    lda hfGot
    bne hfShort
    nop
    jmp hfWait

; The network split a pair. Its second byte was read as 0 past the end of the
; reply: get it on its own. This is rare, so let the sound wait for it.
hfHalf
    sty hfFirst
    ldx hfEnd
    dex
    stx netPtr
    ldx hfPage
    inx
    stx netPtr+1
    lda #1
    sta req
    lsr
    sta req+1
-   jsr netRead
    bcc -
    dec hfLeft
    ldy hfFirst
    jmp hfAccepted

hfShort
    bpl hfEnded
    inc hfGot

; Enough records. Start from the first sample.
hfBegin
    lda hfGot
    asl
    clc
    adc #hfEmpty+2*hfAhead
    sta hfReady
    lda #0
    sta hfGot
    tay
    lda #$8d
    jsr hfSetOut
    jmp hfWrap
hfEnded
    rts

hfFilling
    jsr netRenew
    lda #hfEmpty
    sta hfReady                 ; nothing can be played yet
    inc hfGot
    beq hfBegin
    jmp hfCredits

; Something is down in row 7 or 2. No need to be on time any more.
hfKey
    jsr audioKeys               ; row 7 alone
    jsr checkMenu               ; C=+F1 leaves from here
    jsr audioStopKey
    bne hfNoKey
    ; Silence. The server answers $ff with the last record. Until then read
    ; the ones on their way at full speed.
    lda #1
    jsr hfSilence
    lda #$ff
    jsr SendByte
hfNoKey
    lda #$7b
    sta $dc00
    ldx #$10
    jmp hfSend

hfService
    nop
    nop
    jsr hfPlay
    lda hfGot
    bne hfFilling
    nop
    bit hfSpare
hfCredits
    jsr hfPlay
    dec hfCredit
    beq hfPay
    jmp hfKeys
hfPaid
    stx uciCtrl                 ; 2
hfKeys
    jsr hfPlay
    lda $dc01
    ora #$4f
    cmp #$ff
    nop
    jsr hfPlay
    bcc hfKey
    ldx #$10
    bit hfSpare
    jmp hfSend

; Every 4 records tell the server to send as many. The byte is hfReady: it can
; see how full the ring is, and a silence.
hfPay
    nop
    jsr hfPlay
    ldx #4
    stx+2 hfCredit
    ldx #$11
    nop
    jsr hfPlay
    lda #<hfDoPaid
    sta hfTask+1
    nop
    nop
    jsr hfPlay
    jsr hfOpen
    nop
    nop
    jsr hfPlay
    lda hfReady
    sta uciCmd
    jmp hfPush

hfRead
    ldx #$10
    nop
hfSend
    jsr hfPlay
    jsr hfOpen
    nop
    nop
    jsr hfPlay
    lda hfAsk
    sta uciCmd
    bit hfSpare
    jsr hfPlay
    lda hfAsk+1
    sta uciCmd
    bit hfSpare
    jsr hfPlay
    lda #<hfDoReply
    sta hfTask+1
    nop
    nop
hfPush
    jsr hfPlay
    stx uciCtrl                 ; 1
    ldx hfTwo
    jmp hfWait

; Start command X. The Ultimate may still have to release the last one.
hfOpen
    nop
    nop
    jsr hfPlay
    lda uciCtrl
    and #$3f
    bne hfBusy                  ; rare: the sound waits
    nop
hfFree
    jsr hfPlay
    lda #>uciCtrl
    sta hfWhat+2
    nop
    nop
    jsr hfPlay
    lda #3
    sta uciCmd
    nop
    nop
    jsr hfPlay
    stx uciCmd
    ldx #1
    nop
    nop
    jsr hfPlay
    lda socket
    sta uciCmd
    nop
    jsr hfPlay
    rts
hfBusy
    jsr netCheck
    lda uciCtrl
    and #$3f
    bne hfBusy
    beq hfFree

; The answer is $60, with b0 set for an NTSC clock and b7 for a 6581. No key
; has these codes. 0 = not with this CPU, it must run at 1 MHz.
playHifi
    jsr audioKeys
    jsr GetParam                ; reserved
    ldx #$ff
    stx $dc04
    stx $dc05
    lda #$19
    sta $dc0e
-   nop
    dex
    bne -                       ; 1785 cycles
    lda $dc05
    cmp #$fa
    lda #0
    bcs hfAnswer
    lda #$60
    ldx $02a6
    bne +
    ora #1
+   jsr digiAnswer
    ldx #hfSetupEnd-hfSetup-1
-   lda hfSetup,x
    sta hfVars,x
    dex
    bpl -
    ldx #hfRing+1
    stx hfTail+2
    inx
    stx hfGuard+2
    lda #<hfDoRead
    sta hfTask+1
    lda #256-hfAhead
    jsr hfSilence
    lda #$7b                    ; X, SPACE and C= together
    sta $dc00
    ldy #0
    sty hfWhat+2
    jsr hfWait
    jmp digiEnd
hfAnswer
    jmp SendByte
hfSetup
    !byte hfRing,hfRing         ; hfNext, hfPage
    !word 512,512               ; hfLeft, hfAsk
    !byte 0,256-hfAhead,4,0     ; hfEnd, hfGot, hfCredit, hfEof
    !byte 2                     ; hfTwo
hfSetupEnd
