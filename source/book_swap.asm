; The two image fields use the book RAM, including its offline UI and IEC
; reader. Keep only the UI / reader, never load executable code from disk.
; Calls run with IRQ disabled and $01=$34. The same swap restores the bytes
; on normal exit and during recovery from an interrupted network read.
suspendBook
    lda directoryReleased
    bne bookDone
    lda #2                  ; 1 or $40 means a transfer or BASIC owns it
    sta directoryReleased
    bne exchangeBook
resumeBook
    lda directoryReleased
    cmp #2
    bne bookDone
    jsr exchangeBook
    jmp resetBook
bookDone
    rts
exchangeBook
    lda #<directoryCode
    sta $fb
    lda #>directoryCode
    sta $fc
    ldx #0
bookChunk
    lda bookGaps,x
    sta $fd
    lda bookGaps+1,x
    sta $fe
    ldy #23
-   lda ($fb),y
    pha
    lda ($fd),y
    sta ($fb),y
    pla
    sta ($fd),y
    dey
    bpl -
    clc
    lda $fb
    adc #24
    sta $fb
    bcc +
    inc $fc
+   inx
    inx
    cpx #bookGapsEnd-bookGaps
    bne bookChunk
    rts
; Disjoint 24-byte gaps in the PAL matrices, bitmap margins and sprite
; layout, excluding every page and fragment used by muExchange.
bookGaps
    !word $0a00,$0a18,$21ff,$2217,$3180
    !for i,0,9 { !word $32c0+320*i }
    !word $3fc0,$3fd8
    !for i,0,3 { !word $4258+$400*i,$43c0+$400*i,$43d8+$400*i }
    !for i,0,1 { !word $5230+$400*i,$5248+$400*i,$5260+$400*i,$53bf+$400*i,$53d7+$400*i }
    !word $5a58,$5bbe,$5bd6,$5e58,$5fbd,$5fd5
    !for i,0,14 { !word $6000+320*i }
    !word $72be,$72d6,$8a00,$8a18,$8e40,$a1ff,$a217,$a640,$aa40,$ae40,$b180
    !for i,0,9 { !word $b2c0+320*i }
    !word $bfc0,$bfd8
bookGapsEnd
bookCapacity = (bookGapsEnd-bookGaps)/2*24
