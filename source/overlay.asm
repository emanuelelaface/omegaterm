; Preserve an in-memory PRG across a return to the dialer or a disk download.
; Both overlays fit in the inactive PCM queue.
menuBytes = menuImageEnd-menuImage
diskBytes = $0600
!if pcmRing+menuBytes > rxBase { !error "No room for menu backup" }
!if pcmRing+diskBytes > rxBase { !error "Disk backup would damage RX" }
!if bsend+8 > $0900+diskBytes { !error "Disk overlay outgrew backup" }
overlayKind !byte 0
loadMenu
    jsr resumeBook           ; interrupted image read or local escape
    lda muRetired
    beq +
    jsr muOff
+   +Move Menu,pcmRing,Menu+menuBytes
    lda #1
    sta overlayKind
    +Move menuImage,Menu,menuImageEnd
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
