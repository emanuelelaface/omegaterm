; OMEGA.BOOK is an ordinary 10240-byte SEQ file. Nothing is loaded on boot.
; The keyboard, redial address and UCI configuration are outside this region.
bookDrive   !byte 8
bookDirty   !byte 0
verifySlot  !byte 0
resetBook
    lda #>catalog
    sta $fc
    lda #0
    sta directoryReleased
    sta $fb
    sta needle
    sta directoryPage
    sta bookDirty
    tay
    ldx #40
-   sta ($fb),y
    iny
    bne -
    inc $fc
    dex
    bne -
    lda #$ff
    sta matchNo
    rts
bookControls
    +SetCursor 0,4
    +MenuOut bookKeys
    ldx bookDrive
    lda #0
    jmp PRNINT
bookKeys !text $9f,"F7",$05," LOAD OMEGA.BOOK   ",$9f,"D",$05," DRIVE ",0
changeDrive
    inc bookDrive
    lda bookDrive
    cmp #16
    bcc +
    lda #8
    sta bookDrive
+   jmp Redraw

; Read into the unused 80-column screen and bitmap. If a memory transfer
; has retired that bank it belongs to the downloaded program instead.
loadBook
    bit columns
    bvc +
    jsr promptRow
    +MenuOut busyBook
    jmp menuWait
+   lda bookDirty
    beq readBook
    jsr promptRow
    +MenuOut discardQ
    jsr awaitKey
    cmp #'Y'
    beq readBook
    jmp Redraw
readBook
    jsr promptRow
    +MenuOut loading
    lda #fullReadEnd-fullRead
    ldx #<fullRead
    ldy #>fullRead
    jsr SETNAM
    lda #2
    ldx bookDrive
    ldy #2
    jsr SETLFS
    jsr OPEN
    bcs readError
    ldx #2
    jsr CHKIN
    bcs readError
    lda #$88
    sta stageStore+2
    lda #0
    sta used
stageLoop
    jsr CHRIN
    bcs readError
    ldx used
stageStore
    sta $8800,x
    cmp #0
    beq validField
    ; Both fields need a terminator. Prevent control sequences in labels.
    pha
    txa
    and #63
    cmp #63
    beq badField
    cmp #35
    beq badField
    bcc checkHost
    pla
    cmp #32
    bcc readError
    cmp #96
    bcs readError
    cmp #34
    beq readError
    bne validField
badField
    pla
    jmp readError
checkHost
    pla
    jsr legal
    bcs readError
validField
    jsr READST
    tax
    inc used
    bne moreBytes
    inc stageStore+2
    lda stageStore+2
    cmp #$90
    bne +
    lda #$a0
    sta stageStore+2
+   cmp #$c0
    beq lastByte
moreBytes
    cpx #0
    beq stageLoop
readError
    jsr closeBook
    jmp badBook
lastByte
    cpx #$40                ; require EOI on exactly the last byte
    bne readError
    jsr closeBook
    lda #$36                ; KERNAL visible, BASIC off
    sta $01
    lda #0
    sta verifySlot
validateRecord
    lda verifySlot
    jsr absPtr
    lda $fc
    sec
    sbc #>catalog
    clc
    adc #$88
    cmp #$90
    bcc +
    adc #$0f                ; carry is set for the second staging range
+   sta $fc
    ldy #35
-   lda ($fb),y
    sta line,y
    dey
    bpl -
    lda line
    beq +
    jsr parseLine
    bcs badBook
+   inc verifySlot
    lda verifySlot
    cmp #160
    bne validateRecord
    +Move $8800,catalog,$9000
    +Move $a000,catalog+$800,$c000
    +EnKernal a
    ldx #4
-   lda bookPages,x
    bne +
    lda oldPages,x
+   and #31
    sta groupPages+1,x
    lda #0
    sta bookPages,x
    dex
    bpl -
    sta bookDirty
    sta needle
    jmp firstPage
; The name of the last record, always without an address, has the first page of
; each group: a letter, @ for page 0. Older lists do not have it.
bookPages = catalog+159*64+slotSize
oldPages !byte 2,17,19,22,25
badBook
    +EnKernal a
    jsr promptRow
    +MenuOut bookError
    jmp menuWait
closeBook
    jsr CLRCHN
    lda #2
    jmp CLOSE
fullRead !text "OMEGA.BOOK,S,R"
fullReadEnd
loading !text $9f,"LOADING OMEGA.BOOK",0
bookError !text $96,"CHECK DRIVE OR OMEGA.BOOK",0
discardQ !text $9f,"DISCARD RAM EDITS? Y/N",0
busyBook !text $96,"PROGRAM IN RAM - RELOAD OMEGATERM",0
