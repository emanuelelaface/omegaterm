; High RAM helpers. Calls from resident code explicitly map RAM at $E000.
; Code adapted from Retroterm by Jorge Castillo and Pablo Roldán. See LICENSE.
initSidRam
	JSR RTTReset	; Reset register order for SID streaming
	LDA	#$00		; Inits the SID
	STA	SIDREG+24	; Volume = 0
	;LDA	#$00	; Attack/decay = 0/0 on channels 1 & 2
	STA	SIDREG+5
	STA	SIDREG+12
	STA	SIDREG+13	; Sustain = 0 / Release = 0 on channels 2 (click) & 3 (Bell)
	STA	SIDREG+20
	STA SIDREG+23	; Filter disabled
	STA SIDREG+14
	LDA #$A0
	STA SIDREG+15	; Channel 3 (Bell) = ~2497 Hz
	LDA #09			; Attack/decay = 0/9 on channel 3
	STA	SIDREG+19
	LDA	#$F0		; Sustain = 15 / Release = 0 on channel 1 (beeps)
	STA	SIDREG+6
	LDA	#$10		; Triangle wave on channel 1 / gate off
	STA	SIDREG+4
	LDA	#$80		; Noise on channel 2 / gate off
	STA	SIDREG+11
	LDA	#$14		; Triangle wave on channel 3 (Bell) / ring modulation / gate off
	STA	SIDREG+18
	LDA	#$0F		; Channel 2 (click) frequency = 229,758 Hz
	STA	SIDREG+7
	STA	SIDREG+8

	LDX	#$FF		; Delay
--	LDY #$7F
-	DEY
	BNE	-
	DEX
	BNE --
	;LDA	#$0F		; Volume = 15
	STA	SIDREG+24
	RTS


resetHardware
    lda $dd00
    ora #3
    sta $dd00
    lda #$7f
    sta $dc0d
    sta $dd0d
    lda #0
    sta $d01a
    sta $d015
    sta $d010
    sta $dd0f
    sta $dc0e
    sta $d418
    sta $d404
    sta $d40b
    sta $d412
    sta $c6
    sta $0291
    sta $d020
    sta $d021
    lda #$ff
    sta $d019
    sta $dc00
    lda $dc0d
    lda $dd0d
    lda #<KRNIRQ
    sta $0314
    lda #>KRNIRQ
    sta $0315
    lda #$1b
    sta $d011
    lda #$14
    sta $d018
    lda #$c8
    sta $d016
    lda #$25
    ldx #$40
    ldy $02a6
    bne +
    lda #$95
    ldx #$42
+   sta $dc04
    stx $dc05
    lda #$11
    sta $dc0e
    lda #$81
    sta $dc0d
    rts

buildID
    ldx #23
-   lda IDString,x
    sta txBuf,x
    dex
    bpl -
    lda #24
    rts
IDString
!if SERIAL = 0   { !text "RTOMEGATERM 1.0 UCI" }
; RetroBBS selects 7680 Hz by matching RETROTERM-SL before querying
; the bitrate. Keep the compatible prefix and identify the Omega build.
!if SERIAL = 38  { !text "RTRETROTERM-SL OMEGA64" }
!if SERIAL = 232 { !text "RTOMEGATERM 1.0 232" }
!if SERIAL = 56  { !text "RTOMEGATERM 1.0 UP" }
    !fill 22-(*-IDString),$20
    !byte $00,$08
; Banked out during dispatch. A single resident check prevents jumping
; into reused wide RAM even if a transfer overwrote its entire contents.
pickCmd
    bit columns
    bpl +
    jmp wideCmd
pickNative
+   lda CmdTable,x
    sta CallCmd+1
    lda CmdTable+1,x
    sta CallCmd+2
    rts

; Retire only the regions that a validated, nonempty block will overwrite.
; Color RAM is above both regions. blockEnd points past the last byte.
reserveBlock
    jsr muProtect
    lda BLOCKPTR+1
    cmp #$c0
    bcs +
    cmp #$80
    bcs releaseWide
    lda blockEnd
    cmp #1
    lda blockEnd+1
    sbc #0                  ; A = high byte of blockEnd - 1
    cmp #>directoryBase
    bcc +
    ldx #1
    stx directoryReleased
    cmp #>wideFirst
    bcc +
releaseWide
    bit columns
    bpl retire
    jsr wideRetire
retire
    lda #$40
    sta columns
+   rts

buildSetup
    ldx #40
    bit columns
    bpl +
    ldx #80
+   stx _sub1+1
    cmp #7
    bcc +
    lda #7
+   tax
    ldy A4offsets,x
    ldx #0
-   lda A4array,y
    sta txBuf,x
    iny
    inx
    cpx txBuf
    bcc -
    beq -
    txa
    rts

!if SERIAL = 0 {
prepareStores
    sec
    lda got
    sbc #1
    tax
    lda got+1
    sbc #0
    sta groupsHi
    txa
    !for k,1,2 {
        lsr groupsHi
        ror
    }
    pha
    lda netPtr
    ldy netPtr+1
    ; The four fast loads/stores stay unrolled. Patch their addresses
    ; once per UCI reply, in a loop to keep the permanent code small.
    ldx #0
-   sta stores+4,x
    pha
    tya
    sta stores+5,x
    txa
    clc
    adc #6
    tax
    pla
    clc
    adc #1
    bcc +
    iny
+   cpx #4*6
    bne -
    pla
    tay                       ; 1..222 groups
    ldx #0
    rts

; Cleanup must never enter the normal error path. Bound both waits even if
; the cartridge stops responding or the CIA timer is no longer ticking.
closeQuiet
    lda #0
    sta rxLeft
    sta rxLeft+1
    lda connected
    beq quietReturn
    lda #0
    sta connected
    lda uciCmd
    cmp #$c9
    bne quietReturn
    lda uciCtrl
    and #$3d
    beq waitCloseIdle
    cmp #$20
    bne abortPending
    lda #2                  ; discard a completed reply
    bne cancelPending
abortPending
    and #4                  ; an abort is already in progress
    bne waitCloseIdle
    lda #$0c
cancelPending
    sta uciCtrl
waitCloseIdle
    ldx #32
    ldy #0
-   lda uciCtrl
    and #$3f
    beq sendClose
    dey
    bne -
    dex
    bne -
    beq quietAbort
sendClose
    lda #3
    sta uciCmd
    lda #9
    sta uciCmd
    lda socket
    sta uciCmd
    lda #1
    sta uciCtrl
    ldx #32
    ldy #0
-   lda uciCtrl
    and #$38
    cmp #$20
    beq quietAccept
    dey
    bne -
    dex
    bne -
quietAbort
    lda #$0c
    bne quietControl
quietAccept
    lda #2
quietControl
    sta uciCtrl
quietReturn
    rts
}
