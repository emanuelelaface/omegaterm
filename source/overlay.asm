; Preserve an in-memory PRG across a return to the dialer or a disk download.
; The offline menu may borrow the RX space. The disk UI must leave it alone.
menuBytes = menuImageEnd-menuImage+bookSize
diskBytes = $0600
!if pcmRing+menuBytes > $fffa { !error "No room for menu backup" }
!if pcmRing+diskBytes > rxBase { !error "Disk backup would damage RX" }
!if bsend+8 > $0900+diskBytes { !error "Disk overlay outgrew backup" }
overlayKind !byte 0
loadMenu
    +Move Menu,pcmRing,Menu+menuBytes
    lda #1
    sta overlayKind
    +Move menuImage,Menu,menuImageEnd
    ldx #bookSize-1
-   lda bookSaved,x
    sta book,x
    dex
    cpx #$ff
    bne -
    ldx #slotSize-1
-   lda lastSaved,x
    sta address,x
    dex
    bpl -
    rts
saveForDisk
    +Move $0900,pcmRing,$0900+diskBytes
    lda #2
    sta overlayKind
    rts
restoreLow
    lda overlayKind
    beq restoreDone
    cmp #1
    bne restoreDisk
    +Move pcmRing,Menu,pcmRing+menuBytes
    jmp restoreFinish
restoreDisk
    +Move pcmRing,$0900,pcmRing+diskBytes
restoreFinish
    lda #0
    sta overlayKind
restoreDone
    rts
