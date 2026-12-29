; Always resident. Even a retired viewer must consume a complete packet.
muHeader
    jsr GetParam
    sta muH
    jsr GetParam
    sta muHow
    jsr GetParam
    sta BYTECNT
    jsr GetParam
    sta BYTECNT+1
    cmp #$7a
    bne muDrop
    lda BYTECNT
    cmp #$3e
    bne muDrop
    lda muH
    cmp #1
    bne muDrop
    lda muHow
    cmp #4
    bcs muDrop
    lda muRetired
    bne muDrop
    lda CmdParTable+$13
    cmp #4
    bne muDrop
    jmp muLoad
muDrop
    lda BYTECNT
    ora BYTECNT+1
    beq +
    jsr skipPayload
+   jmp bulkEnd
muProtect
    lda BLOCKPTR+1
    cmp #$20
    bcs +
    lda blockEnd
    cmp #1
    lda blockEnd+1
    sbc #0
    cmp #$10
    bcc +
muOff
    lda #1
    sta muRetired
    lda #$80
    sta CmdParTable+$13
    lda #0
    sta _sub5+1
+   rts
