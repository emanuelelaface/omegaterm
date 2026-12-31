; OmegaTerm $87 (legacy) / $88 (high profile). A record comprises 768 register
; values. Only the last byte can signal EOF ($ff), replaced by its neighbour.
; $f300-$fbff is available with the display off. No external sample RAM.
digiBase = $f300
!if digiBase+9*256 != rxBase { !error "Wrong SID queue geometry" }
digiSave = $63
digiPage = $64
digiCancel = $65
digiEOF = $66
digiPeriods !byte 93,89,64,62,46,45  ; NTSC/PAL 11, 16, 22 kHz profiles

playDigi
    jsr audioKeys
    jsr GetParam
    and #3
    cmp #3
    bcc +
    lda #1
+
    asl
    ldx $02a6
    beq +
    ora #1
+   tax
    lda digiPeriods,x
    sta digiPeriod
    ; Read oscillator 3 off a badline with sprites disabled. As in the
    ; supplied player, bit 0 is normally set on a 6581. Manual override
    ; is available on the server for clones and ambiguous revisions.
    lda #0
    sta $d418
    lda #$ff
-   cmp $d012
    bne -
    sta $d412
    sta $d40e
    sta $d40f
    lda #$20
    sta $d412
    lda $d41b
    lsr
    lda digiPeriod
    bcc +
    ora #$80
+   jsr SendByte                ; b7 SID hint, lower bits are CIA period
    lda #0
    sta $dc0e
    sta $dc05
    sta $d418
    sta digiCancel
    sta digiEOF
    sta pcmReady
    sta pcmRunning
    sta digiRead+1
    ldx #23
-   sta $d400,x
    dex
    bpl -
    lda #$0f
    sta $d405
    sta $d40c
    sta $d413
    lda #$ff
    sta $d406
    sta $d40d
    sta $d414
    sta $d415
    sta $d416
    lda #3
    sta $d417
    lda #$49
    sta $d404
    sta $d40b
    sta $d412
    lda #>digiBase
    sta digiPage
    sta digiRead+2
    lda #<digiIRQ
    sta $fffe
    lda #>digiIRQ
    sta $ffff

digiLoop
    jsr checkMenu
    lda digiCancel
    bne digiLoad
    lda #$10
    bit $dc01
    bne +
    jsr pcmStop
    dec digiCancel
    lda #$ff
    jsr SendByte
    jmp digiLoad
+   lda pcmReady
    cmp #7                      ; always need three empty pages
    bcs digiLoop
digiLoad
    lda #0
    sta blockDest
    sta BYTECNT
    lda digiPage
    sta blockDest+1
    lda #3
    sta BYTECNT+1
    jsr readBlockBytes
    lda blockDest+1
    cmp #>rxBase
    bne +
    lda #>digiBase
+   sta digiPage
    lda #0
    sta netPtr
    ldx blockDest+1
    dex
    stx netPtr+1
    ldy #255
    lda (netPtr),y
    cmp #$ff
    bne digiReceived
    inc digiEOF
    dey
    lda (netPtr),y
    iny
    sta (netPtr),y
digiReceived
    lda digiCancel
    bne digiAck
    inc pcmReady
    inc pcmReady
    inc pcmReady
    lda pcmRunning
    bne digiAck
    lda digiEOF
    bne digiStart
    lda pcmReady
    cmp #6                      ; prebuffer two records
    bcc digiAck
digiStart
    inc pcmRunning
    lda digiPeriod
    sec
    sbc #1
    sta $dc04
    lda $dc0d
    lda #$81
    sta $dc0d
    lda #$11
    sta $dc0e
    cli
digiAck
    lda digiEOF
    bne digiDrain
    lda digiCancel
    bne digiNext
    lda #1
    jsr SendByte                ; release one slot on server
digiNext
    jmp digiLoop
digiDrain
    jsr checkMenu
    lda digiCancel
    bne digiEnd
    lda #$10
    bit $dc01
    beq digiEnd
    lda pcmRunning
    bne digiDrain
digiEnd
    jsr pcmStop
    lda #0
    jmp SendByte

; No UCI calls in the interrupt. The 6510 consumes initialized pages only.
digiIRQ
    sta digiSave
    bit $dc0d
digiRead
    lda digiBase
    sta $d418
    inc digiRead+1
    bne digiReturn
    inc digiRead+2
    lda digiRead+2
    cmp #>rxBase
    bne +
    lda #>digiBase
    sta digiRead+2
+   dec pcmReady
    bne digiReturn
    lda #0
    sta $dc0e
    sta pcmRunning
digiReturn
    lda digiSave
    rti
digiEndCode

pollWrap
    inc pollRead+2
    lda pollRead+2
    cmp #>rxBase
    bne +
    lda #>digiBase
    sta pollRead+2
+   dec pcmReady
    jmp pollWait
