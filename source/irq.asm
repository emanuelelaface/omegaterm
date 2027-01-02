; OmegaTerm C64 / irq
; Derived from retroterm_univ.asm by Jorge Castillo and Pablo Roldán. See LICENSE.

Irq:

	INC	TEMPCNT2

	BNE ChkTimer1
	LDA #$00
	STA $D015			; Disable sprites

ChkTimer1
	LDA	TIMER1			; if TIMER1 != 0, decrement it
	BEQ	ChkTimer2
	DEC	TIMER1
ChkTimer2
	LDA FLAGS1
	AND #%00001000		; Check if the cursor is enabled
	BEQ EndTimers
	LDA	CRSRTIMER		; if CRSRTIMER !=0, decrement it
	BEQ	EndTimers
	DEC	CRSRTIMER
EndTimers
ExitIrq
    lda #1
    sta $d019                ; acknowledge the raster source only
    lda FLAGS1
    and #$10
    beq irqPlain
    ldx SPLITRST
    stx activeSplit          ; a new $b3 applies to the next frame
    dex
    stx $d012                ; three lines of lead time for the lower handler
    bit columns
    bpl +
    jmp wideIrq
+   lda #<IrqB3
    sta $0314
    lda #>IrqB3
    sta $0315
    lda VMODE
    sta $d016
    lda UPBGC
    sta $d021
    lda #$18
    sta $d018
    lda #$3b                 ; match text YSCROLL; no intervening idle line
!if SERIAL = 56 {
    sta $d011                ; the modem needs the border. The lower interrupt
    jmp IRQEXIT              ; reads the keyboard
} else {
    bne irqShow
}
irqPlain
    lda $d011
    and #$7f
    ora #$10
irqShow
    sta $d011
    jmp KRNIRQ
