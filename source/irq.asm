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
	LDA #$FF			; Clear the interrupt flags
	STA $D019
	LDA #%00000001		; Enable raster interrupt signals from VIC
	STA $D01A
	LDA FLAGS1
	AND #%00010000		; Is screen split enabled?
	BEQ +++
    bit columns
    bpl +
    jmp wideIrq
+   LDA SPLITRST
	STA $D012
	LDA #<IrqB3
	STA $0314
	LDA #>IrqB3
	STA $0315
	LDA VMODE
	STA $D016			; Switch to hires or multicolor mode
	LDA UPBGC
	STA $D021			; Upper section background color
	LDA #%00011111
	STA $D018
	LDA #%00111010		;%00111011	; Enable bitmap mode
	BNE ++
+++	LDA $D011			; Enable VIC II screen
	AND #%01111111
	ORA #$10
++	STA $D011

	;PLA			;<<<<<<<<<<<<<
	;STA $D020	;<<<<<<<<<<<<
    jmp KRNIRQ
