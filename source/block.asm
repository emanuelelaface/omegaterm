; Turbo56K $82 and disk payloads. Never prefetch beyond the requested length
; on the direct path. The beginning may already be in the parser's RX buffer.
blockDest !word 0
blockEnd  !word 0
receiveBlock
    lda BYTECNT
    ora BYTECNT+1
    bne +
    rts
+   clc
    lda BLOCKPTR
    sta blockDest
    adc BYTECNT
    sta blockEnd
    lda BLOCKPTR+1
    sta blockDest+1
    adc BYTECNT+1
    sta blockEnd+1
    bcs badRange
    ; Only screen / application RAM or colour RAM. The terminal, vectors,
    ; zero page and UCI registers are never destinations.
    lda BLOCKPTR+1
    cmp #$04
    bcc badRange
    cmp #$d8
    bcs +
    cmp #$c0
    bcs badRange
    ldx #$c0
    bne ++
+   ldx #$dc
++  cpx blockEnd+1
    bcc badRange
    bne +
    lda blockEnd
    beq +
badRange
    ; A rejected destination must never become a write. Consume the
    ; declared payload as binary so $ff / $fe cannot become commands.
    lda #'M'
    sta recovery
    lda #2                  ; red border until the next display change
    sta BORDERCLR
    jmp skipPayload
+   jsr reserveBlock
!if SERIAL = 0 {
readBlockBytes              ; also used with an internal, fixed audio address
    lda rxLeft
    ora rxLeft+1
    bne +
    jmp directBlock
+
    lda rxLeft
    cmp BYTECNT
    lda rxLeft+1
    sbc BYTECNT+1
    bcc useRx
    lda BYTECNT
    sta got
    lda BYTECNT+1
    sta got+1
    jmp copyPrefix
useRx
    lda rxLeft
    sta got
    lda rxLeft+1
    sta got+1
copyPrefix
    lda rxFetch+1
    sta srcPtr
    lda rxFetch+2
    sta srcPtr+1
    jsr blockPointer
    ldx got+1
    ldy #0
    cpx #0
    beq +
-   lda (srcPtr),y
    sta (netPtr),y
    iny
    bne -
    inc srcPtr+1
    inc netPtr+1
    dex
    bne -
+   cpy got
    beq +
-   lda (srcPtr),y
    sta (netPtr),y
    iny
    cpy got
    bne -
+   clc
    lda rxFetch+1
    adc got
    sta rxFetch+1
    lda rxFetch+2
    adc got+1
    sta rxFetch+2
    sec
    lda rxLeft
    sbc got
    sta rxLeft
    lda rxLeft+1
    sbc got+1
    sta rxLeft+1
    jmp advanceBlock

directBlock
    lda #<packetSize
    cmp BYTECNT
    lda #>packetSize
    sbc BYTECNT+1
    bcs +
    lda #<packetSize
    ldx #>packetSize
    bne ++
+   lda BYTECNT
    ldx BYTECNT+1
++  sta req
    stx req+1
    jsr netRenew
-   jsr blockPointer
    jsr netRead
    bcc -
advanceBlock
    clc
    lda blockDest
    adc got
    sta blockDest
    lda blockDest+1
    adc got+1
    sta blockDest+1
    sec
    lda BYTECNT
    sbc got
    sta BYTECNT
    lda BYTECNT+1
    sbc got+1
    sta BYTECNT+1
    ora BYTECNT
    bne directBlock
} else {
    ; RTS is closed on return from GetParam. No read-ahead beyond BYTECNT.
    lda blockDest
    sta netPtr
    lda blockDest+1
    sta netPtr+1
    ldy #0
serialBlock
    jsr GetParam
    sta (netPtr),y
    iny
    bne +
    inc netPtr+1
+   lda BYTECNT
    bne +
    dec BYTECNT+1
+   dec BYTECNT
    lda BYTECNT
    ora BYTECNT+1
    bne serialBlock
    lda blockEnd+1
    sta blockDest+1
}
    ; Commit the BASIC end only once the entire block has arrived.
    lda blockDest+1         ; only the internal digi reader ends above $f2
    cmp #$f3
    bcs +
    lda BLOCKPTR
    cmp #1
    bne +
    lda BLOCKPTR+1
    cmp #8
    bne +
    lda blockEnd
    sta $2d
    lda blockEnd+1
    sta $2e
+   rts
blockPointer
    lda blockDest
    sta netPtr
    lda blockDest+1
    sta netPtr+1
    rts

; Discard exactly BYTECNT bytes. Use the same FIFO and timeout handling as
; the other consumers. The caller has checked that the count is nonzero.
skipPayload
    jsr checkMenu
skipMore
    jsr GetParam
    lda BYTECNT
    bne +
    dec BYTECNT+1
+   dec BYTECNT
    bne skipMore
    lda BYTECNT+1
    bne skipPayload
    rts
