; Native PAL viewer for the D2S2 packet sent by plugins/mucsufli.py.
; The public entry point and the capability guard are outside this module.
; No address, branch, sprite pointer or executable byte comes from the wire.
!cpu 6510
!src "muc_raster.asm"
!cpu 6502

; Scratch in ordinary BASIC temporary space. $f7-$fa belong to UCI.
muPtr = $fb
muDst = $fd
muR = $63
muXor = $64
muStep = $65
muN = $66
muFrame = $69               ; 0 = black surround, $ff = the light one
muColor !fill 16,0
muOldPort !byte 0
muSP !byte 0
muKey !byte 0
muSave !fill 9,0

; There are 51 live pages where the picture needs to go. The wire reader
; fills their substitutes instead, while the UCI code is still running.
; The low two screen holes and the horizontal sprite gaps are intentional.
; $dc..$df are free under I/O, so those pages stay put.
; Entries >= $30 are whole pages. Values 0..5 denote split matrix
; pages. Values 6..15 go into unused bytes between bottom sprite fetches.
muShadow
    !hex 06070008090a010b0c0d020e0f300373
    !hex 74750476777805797a7b7c7ddcdddedf
    !hex 7e7f848588899d9e9fb0f3f4f5f6f7f8
    !hex f9fafb
muLowShadow
    !hex 04050809
!if muLowShadow-muShadow != $33 { !error "Wrong number of pages" }
muLowTarget !hex 02038283
; Input A = real VIC page. Return A = staging page. Preserve X.
muResolve
    cmp #$c0
    bcc +
    tay
    lda muShadow-$c0,y
    cmp #16
    bcc muFragment
    rts
+   cmp #2
    beq muFirst
    cmp #3
    beq muSecond
    cmp #$82
    beq muThird
    cmp #$83
    bne +
    lda muLowShadow+3
+   rts
muFirst  lda muLowShadow
    rts
muSecond lda muLowShadow+1
    rts
muThird  lda muLowShadow+2
    rts

; A is a fragment number. muPtr low is the source offset.
; muDst low and A are the packed destination. X must remain intact.
muFragment
    tay
    cmp #6
    bcc muSplit
    lda muPair-6,y
    ldy muPtr
    bpl +
    clc
    adc #1
+   pha
    lda muOffs,y
    sta muDst
    pla
    rts
muSplit
    lda muPtr
    bmi +
    lda muFront,y
    rts
+   cpy #4
    bcs muSplit64
    sec
    sbc muDelta,y
    sta muDst
    lda muBack,y
    rts
muSplit64
    and #$3f
    sta muDst
    lda muPtr
    and #$40
    beq +
    iny
    iny
+   lda muSmall-4,y
    rts
muFront !hex 060e262a2e86
muDelta !hex 80804040
muBack  !hex 31b13fbf
muSmall !hex 8ea6aaae

; Swap only after the whole packet has arrived. ROM and I/O must be out.
; No UCI calls are made until after the second swap.
muExchange
    lda #0
    sta muPtr
    sta muDst
    ldx #$36
-   lda muShadow,x
    sta muDst+1
    txa
    cmp #$33
    bcs +
    clc
    adc #$c0
    bne ++
+   lda muLowTarget-$33,x
++  sta muPtr+1
    cmp muDst+1
    beq muExNext
    cpx #$33
    bcs muWhole
    lda muDst+1
    cmp #16
    bcc muExPacked
muWhole
    ldy #0
muExLoop
    lda (muPtr),y
    pha
    lda (muDst),y
    sta (muPtr),y
    pla
    sta (muDst),y
    iny
    bne muExLoop
muExNext
    dex
    bpl -
    rts
muExPacked
    lda muPtr
    sta muDst
    lda muShadow,x
    cmp #6
    bcs +
    ldy muPtr
    cpy #$58
    bne +
    ldy #$80                ; unused region $58..$7f never gets swapped
    sty muPtr
+   jsr muFragment
    sta muDst+1
    ldy #0
    lda (muPtr),y
    pha
    lda (muDst),y
    sta (muPtr),y
    pla
    sta (muDst),y
    inc muPtr
    bne muExPacked
    sty muDst
    beq muExNext

; Write one byte at a logical VIC address then advance by muStep.
; $35 during GetParam, $34 only for the actual store under the I/O area.
muStore
    pha
    lda muPtr
    sta muDst
    lda muPtr+1
    jsr muResolve
    sta muDst+1
    lda muPtr
    clc
    adc muStep
    sta muPtr
    bcc +
    inc muPtr+1
+   pla
    ldy #0
    dec $01
    sta (muDst),y
    inc $01
    rts

muAddr
    lda muR
    lsr
    lsr
    lsr
    tax
    ldy muR
    rts
muSetAttr
    jsr muAddr
    lda muAttrLo,x
    sta muPtr
    tya
    and #15
    cpy #118
    bcc +
    ora #16
+   tay
    lda muAttrHi,y
    ora muRowHi,x
    ldy muR
    eor muXor
    sta muPtr+1
    lda #1
    sta muStep
    rts
muSetBitmap
    jsr muAddr
    tya
    and #7
    ora muMapLo,x
    sta muPtr
    lda muMapHi,x
    ora #$a0
    cpy #118
    bcs +
    ora #$40
+   eor muXor
    sta muPtr+1
    lda #8
    sta muStep
    rts
muToggle
    lda muXor
    eor #$80
    sta muXor
    rts

; Set the strips around the picture, and the five sprite pointers at each
; matrix tail. Do not write to the unused parts of any screen page.
; On a late bad line the VIC-II reads $ff as the colours of columns 0-2. The
; first sprite hides that grey area whenever the picture leaves it empty, and
; the whole surround is black. Otherwise the strips extend the grey area.
muPrepare
    lda #0
    sta muXor
    lda #199
    sta muR
muPrepRow
    jsr muSetAttr
    cpy #8
    bcc muFull
    cpy #192
    bcs muFull
    ; Only the side margins. All 35 middle columns come from the packet.
    lda #36
    sta muStep
    lda muFrame
    jsr muStore
    jsr muStore
    jsr muSetBitmap
    lda #32
    sta muStep
    lda #$fc
    jsr muStore
    inc muPtr+1              ; 36*8 = 256+32
    lda #$3f
    jsr muStore
    jmp muPrepNext
muFull
    ldx #37
-   lda muFrame
    jsr muStore
    dex
    bne -
    jsr muSetBitmap
    ldx #37
-   lda #$ff
    ldy muR
    cpy #6
    bcc muMargin
    cpy #194
    bcs muMargin
    cpx #37
    bne +
    lda #$fc
    bne muMargin
+   cpx #1
    bne muMargin
    lda #$3f
muMargin
    jsr muStore
    dex
    bne -
muPrepNext
    lda muFrame
    bne +
    jsr muCover
+   jsr muToggle
    bne muPrepRow
    dec muR
    lda muR
    cmp #$ff
    bne muPrepRow
    lda #1
    sta muStep
muPointerField
    ldx #0
muPointers
    lda #$fb
    sta muPtr
    lda muVectors,x
    eor muXor
    sta muPtr+1
    inx
-   lda muVectors,x
    jsr muStore
    inx
    lda muPtr
    bne -
    cpx #96
    bne muPointers
    jsr muToggle
    bne muPointerField
    rts

muInks
    jsr muSetAttr
    jsr muSkip1
    jmp muRead35
muBits
    jsr muSetBitmap
    jsr muSkip1
muRead35
    ldx #35
-   jsr GetParam
    jsr muStore
    dex
    bne -
    jmp muToggle
muSkip1
    ; A border byte precedes the 35 data bytes.
    lda muPtr
    clc
    adc muStep
    sta muPtr
    bcc +
    inc muPtr+1
+   rts

; Three solid bytes for the first sprite, on each line inside the border.
muCover
    ldx muR
    cpx #3
    bcc +
    cpx #199
    bcs +
    jsr muSpriteRow
    lda #$ff
    jsr muStore
    jsr muStore
    jsr muSpriteWrap
    lda #$ff
    jmp muStore
+   rts

muSpriteRow
    lda #1
    sta muStep
    ldx muR
    lda muSprLo-8,x
    sta muPtr
    txa
    sec
    sbc #8
    and #15
    cpx #118
    bcc +
    ora #16
+   tay
    lda muSprHi,y
    eor muXor
    sta muPtr+1
    rts
muSpriteWrap
    ldy muR
    cpy #32              ; special wrap in the third byte on image rows 24/25
    beq +
    cpy #33
    bne ++
+   lda muPtr
    sec
    sbc #$40
    sta muPtr
    bcs ++
    dec muPtr+1
++  rts

; Any dot in the first sprite claims it for the picture.
muSpriteByte
    jsr GetParam
    cpx #5
    bne +
    cmp #1
    bcc +
    ldy #$ff
    sty muFrame
+   rts

muSprites
    jsr muSpriteRow
    ldx #5
muOneSprite
    jsr muSpriteByte
    jsr muStore
    jsr muSpriteByte
    jsr muStore
    jsr muSpriteWrap
    jsr muSpriteByte
    jsr muStore
    dex
    beq muSpriteEnd
    lda muPtr
    sec
    sbc #3
    sta muPtr
    bcs +
    dec muPtr+1
+   lda muR
    cmp #118
    bcs muLastBand
    cmp #32
    beq +
    cmp #33
    bne ++
+   clc
    lda muPtr
    adc #$40
    sta muPtr
    bcc ++
    inc muPtr+1
++  clc
    lda muPtr
    adc #$40
    sta muPtr
    bcc muOneSprite
    inc muPtr+1
    jmp muOneSprite
muLastBand
    lda muPtr+1
    cpx #1
    beq +
    clc
    adc #4
    bne ++
+   sec
    sbc #$20
++  sta muPtr+1
    jmp muOneSprite
muSpriteEnd
    jmp muToggle

muLoad
    lda #0
    sta $d020
    sta $d021
    sta muKey
    ldx #0
-   jsr GetParam
    cmp #16
    bcs muBadColor
    sta muColor,x
    inx
    cpx #7
    bne +
    inx
+   cpx #15
    bne -
    +DisRoms a
    jsr suspendBook
    +DisKernal a
    lda #6
    sta $d020
    lda #0
    sta muXor
    sta muFrame
    sta muN
muReadLine
    jsr checkMenu
    lda muN
    cmp #92
    bne +
    ldy #14
    sty $d020
+   lsr
    bcc +
    adc #99                ; 100,101,...,191
    bne ++
+   eor #$ff
    clc
    adc #100               ; 99,98,...,8
++  sta muR
    jsr muInks
    jsr muInks
    jsr muBits
    jsr muBits
    jsr muSprites
    jsr muSprites
    inc muN
    lda muN
    cmp #184
    bne muReadLine
    jsr muPrepare
    lda #0
    sta $d020
    jmp muReady
muBadColor
    ; Count bytes already consumed, excluding the gap in the colour array.
    cpx #8
    bcc +
    dex
+   stx muN
    lda #$3d
    sec
    sbc muN
    sta BYTECNT
    jsr skipPayload
    jmp bulkEnd

; The active view runs alone. Preserve the client vector and set a RAM
; NMI shim before replacing the IRQ vector. CIA2 timer B is never touched.
muReady
    lda $dd00
    sta muOldPort
    and #$fc
    sta muBank+1
    lda muHow
    cmp #3
    bne +
    inc muBank+1
    inc muBank+1
+   ldx #2
-   lda $80,x
    sta muSave,x
    dex
    bpl -
    ldx #5
-   lda $fffa,x
    sta muSave+3,x
    dex
    bpl -
    lda #<muRTI
    sta $fffa
    lda #>muRTI
    sta $fffb
    lda #$4c
    sta $80
    lda #$80
    sta $fffe
    lda #0
    sta $ffff
    sta $dc0f
    sta $dc03
    sta $d011
    sta $3fff
    sta $bfff
    lda #$ff
    sta $dc02
    sta $dc00
    +DisRoms a
    jsr muExchange
    +DisKernal a
muSwapped
    ; Top border fetches a transparent sprite from the unused start of
    ; the temporary $0200 page. This is underneath the saved KERNAL page.
    ldx #$3f
    lda #0
-   sta $0200,x
    dex
    bpl -
    tsx
    stx muSP
    !fill 4,$ea           ; keep both timer branches in one 256-byte page
    ; Establish CIA1 timer B phase as in the PAL slideshow.
    ; Wait for the vertical border so no DMA can skew the measurement.
-   bit $d011
    bpl -
    ldx $d012
    inx
muPhase
    cpx $d012
    bne muPhase
    ldy #0
    sty $dc07
    lda #62
    sta $dc06
    iny
    sty $d01a
    dey
    dey
    sty $dc02
    !fill 9,$ea
    lda #$11
    sta $dc0f
    txa
    inx
    inx
    cmp $d012
    bne muPhase
!if >muPhase != >* { !error "CIA phase branches must stay in one page" }
    jmp muNext
muRTI
    rti

; Nested raster IRQ. First vector points through $80. No live foreground
; registers or return addresses other than the saved top-level SP.
muIRQ1
    bit $ea
    lda #<muIRQ2
    sta $81
    lda #>muIRQ2
    sta $82
    inc $d012
    asl $d019
    cli
    !fill 21,$ea
    jmp muResync
muIRQ2
    lda #$26
    sec
    sbc $dc06
    sta muAlign+1
muAlign
    bpl *+2
    !hex a9a9a9a9a9a9ada5ea
    bit $ea
    bit $ea
    bit $ea
    nop
    jmp muRaster

muFrameEnd
    lda #$fa
-   cmp $d012
    bne -
    lda muOldPort
    ora #3
    sta $dd00
    lda #0
    sta $d015
    sta $d01a
    sta $d011
    ldx muSP
    txs
    jsr muScan
    lda muHow
    cmp #2
    bcs muNext
    lda muBank+1
    eor #2
    sta muBank+1
muNext
    lda muOldPort
    ora #3
    sta $dd00
    lda #$14
    sta $d018
    ldx #4
    lda #8
-   sta $07fb,x
    dex
    bpl -
    ; Enable sprite DMA ahead of the first displayed scanline.
-   bit $d011
    bpl -
-   bit $d011
    bmi -
    lda #$18
    sta $d011
    lda #$f8
    sta $d015
    lda #0
    sta $d017
    lda #$ff
    sta $d01b
    sta $d01c
    sta $d01d
    lda muBank+1
    and #2
    clc
    adc #$40
    sta $d006
    adc #$30
    sta $d008
    adc #$30
    sta $d00a
    adc #$30
    sta $d00c
    adc #$30
    sta $d00e
    lda #$80
    sta $d010
    lda #$29
    !for k,0,4 { sta $d007+2*k }
    lda muBank+1
    and #2
    asl
    asl
    tay
    lda muColor,y
    sta $d025
    lda muColor+1,y
    sta $d026
    ldx #0
-   lda muColor+2,y
    sta $d02a,x
    iny
    inx
    cpx #5
    bne -
    lda muFrame
    bne +
    sta $d006               ; columns 0-2 are X = $18..$2f, the rest is border
    sta $d02a
    lda #$f7
    sta $d01b               ; in front of the bitmap
    sta $d01c               ; one plain colour
+
    lda #<muIRQ1
    sta $81
    lda #>muIRQ1
    sta $82
    lda #$27
    sta $d012
    lda #1
    sta $d019
    sta $d01a
    cli
-   jmp -
muResync
    sei
    ldx muSP
    txs
    jmp muNext

; Sample the physical keyboard once per frame. Transmit ONE key on release
; so the KERNAL scanner cannot repeat it when the terminal comes back.
muScan
    lda #$7f
    sta $dc00
    lda $dc01
    and #$30
    cmp #$10
    bne +
    lda #$fe
    sta $dc00
    lda $dc01
    and #$30
    cmp #$20
    bne +
    lda #$89
    bne muFound
+   ldx #muKeysEnd-muKeys-1
-   lda muRows,x
    sta $dc00
    lda $dc01
    and muBitsDown,x
    beq muPressed
    dex
    bpl -
    lda muKey
    bne muExit
    rts
muPressed
    lda muKey
    bne muHeld
    lda muKeys,x
    cmp #$1d
    beq muShift
    cmp #$11
    beq muShift
    cmp #$8c
    bne muFound
muShift
    lda #$fd
    sta $dc00
    lda $dc01
    bpl muLeft
    lda #$bf
    sta $dc00
    lda $dc01
    and #$10
    beq muLeft
    lda muKeys,x
    cmp #$8c
    beq muHeld
muFound
    sta muKey
muHeld
    rts
muLeft
    lda muKeys,x
    ora #$80
    bne muFound
muRows
    !hex 7f7ffdfdfe7ffefef7efefdfdf7f7ffefe
muBitsDown
    !hex 0108010802100104801002010840020880
muKeys
    !hex 313233340d20141d564d492b2d515f8c11
muKeysEnd

muExit
    ldx muSP
    txs
    lda #0
    sta $dc0f
    sta $d01b
    sta $d01c
    sta $d01d
    sta $d017
    lda #$ff
    sta $dc00
    sta $d019
    lda muOldPort
    sta $dd00
    +DisRoms a
    jsr muExchange
    jsr resumeBook
    +DisKernal a
    ldx #5
-   lda muSave+3,x
    sta $fffa,x
    dex
    bpl -
    ldx #2
-   lda muSave,x
    sta $80,x
    dex
    bpl -
    jsr buildPetTable
    jsr SpriteSetup
    lda FLAGS1
    and #$ef
    sta FLAGS1
    lda #0
    sta $c6
    sta WTOP
    sta CURRCOLUMN
    sta CURRLINE
    lda #25
    sta WBOTTOM
    lda #$16
    sta $d018
    lda #8
    sta $d016
    lda #$0b
    sta $d011
    +EnKernal a
    bit columns
    bpl +
    jsr wideInit
    jmp ++
+   jsr CLRSCRN
++  jsr bulkEnd
    lda muKey
    cmp #$89
    beq +
    cmp #$8c
    bne ++
+   jmp localMenu
++  jmp SendByte

!src "muc_layout.asm"
; The two 128-byte permutations use the even / odd sprite page holes.
muPair
    !hex 0c2024282c8ca0a4a8ac
muOffs
    !hex 0607080f10111213141516171e1f2027
    !hex 28292a2b2c2d2e2f363738393a3b3c3d
    !hex 3e3f464748494a4b5253545556575e5f
    !hex 606162636a6b6c6d6e6fe6edee767778
    !hex 797a7b7c7d7e7f808182898a8b8c8d8e
    !hex 95969798999aa1a2a3a4a5a6adaeafb0
    !hex b1b2eff0f1b9babbbcbdbebfc0c1c2c9
    !hex cacbcccdced5d6d7d8d9dae1e2e3e4e5
    !hex 0001020304050c0d0e0f101118191a1b
    !hex 1c1d242526272829303132333435e3ea
    !hex eb3c3d3e3f4041424344454c4d4e4f50
    !hex 5158595a5b5c5d646566676869707172
    !hex 737475ecf3f47c7d7e7f838485868788
    !hex 8f90919293949b9c9d9e9fa0a7a8a9aa
    !hex abacb3b4b5b6b7b8f5f6f7bfc3c4c5c6
    !hex c7c8c9cacbd2d3d4dbdcdddedfe0e1e2
muEnd
!if muEnd > $1fc0 { !error "MUCSUFLI overlaps raster scratch" }
