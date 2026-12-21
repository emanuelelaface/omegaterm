; OmegaTerm C64 / commands
; Derived from retroterm_univ.asm by Jorge Castillo and Pablo Roldán. See LICENSE.

; 128: Set the transfer memory pointer, requires 2 parameter
;      bytes: destination address (low, high)

Cmd80
	JSR GetParam	; Reads one stream byte
	STA BLOCKPTR		; and store it in BLOCKPTR
	JSR GetParam	; Reads one stream byte
	STA BLOCKPTR + 1	; and store it in BLOCKPTR + 1
	RTS

; -----------------------------------------------------------------------------
; 129: Select a preset address for memory transfer,
;	   requires 1 parameter byte: Destination address preset

Cmd81
	LDY #$00
	JSR GetParam	; Reads one stream byte
	;EOR #$00
	BEQ Addr00			; If $00 go to Addr00
	CMP #$10
	BEQ Addr10			; If $10 go to Addr10
	CMP #$20
	BEQ Addr20			; If $20 go to Addr20
	INY					; Otherwise set BLOCKPTR to $0801 (BASIC text area)
	LDA #$08
-	STY BLOCKPTR
	STA BLOCKPTR + 1
	RTS
Addr00
	; Point BLOCKPTR to $0400 (1024)
	LDA #$04
	BNE -
Addr10
	; Point BLOCKPTR to $2000 (8192)
	LDA #$20
	BNE -
Addr20
	; Point BLOCKPTR to $D800 (55296)
	LDA #$D8
	BNE -
; -----------------------------------------------------------------------------
; 144: Returns to the default text mode, requires 3 parameter bytes
;      Page (not used), border color, background color

Cmd90
	JSR	GetParam	; Reads one stream byte
	; Ignore the page number
	JSR	GetParam	; Reads one stream byte
	STA	$D020
	JSR	GetParam	; Reads one stream byte
	STA	$D021
	LDA	#22				; Switch to text mode (uppercase/lowercase)
	STA	$D018
	LDA	#$08			; Disable multicolor mode
	STA	$D016
	LDA	#$1F			; Clear bit 6 (extended color mode) and 5 (bitmap mode)
	AND	$D011
	STA	$D011
	RTS

; -----------------------------------------------------------------------------
; 145: Switch to bitmap hires mode, requires 2 parameter bytes
;      Page (not used), border color

Cmd91
	JSR	GetParam	; Reads one stream byte
	JSR	GetParam	; Reads one stream byte
	STA	$D020
	LDA	#$08
	ORA	$D018
	STA	$D018
	LDA	#$08			; Disable multicolor
	STA	VMODE
	STA	$D016
	; Switch to bitmap mode
	LDA #%00111011
	STA	$D011
	RTS

; -----------------------------------------------------------------------------
; 146: Switch to bitmap multicolor mode, requires 3 parameter bytes
;      Page (not used), border color, background color

Cmd92
	JSR	GetParam	; Reads one stream byte
	JSR	GetParam	; Reads one stream byte
	STA	$D020
	JSR	GetParam	; Reads one stream byte
	STA	$D021
	LDA	$D018
	ORA	#$08
	STA	$D018
	LDA	#$18			; Set multicolor bitmap mode
	STA VMODE
	; ORA	$D016
	STA	$D016
	; Switch to bitmap mode
	LDA #%00111011
	STA	$D011
	RTS

; -----------------------------------------------------------------------------
; 152: Clears the graphic screen
Cmd98
	SEI
	+DisKernal a
	JSR	BMCLR
	+EnKernal a
	JSR _bmack
	CLI
	RTS

; -----------------------------------------------------------------------------
; 153: Set Pen color
; Parameters: Pen, Color
Cmd99:
	JSR GetParam	; Pen
	TAY	; Save it
	JSR GetParam	; Color
	TAX
	TYA
	BNE +
	STX $D021			; Pen 0 (BG)
	STX UPBGC
	RTS
+	CMP #$01
	BNE +
	TXA
	ASL
	ASL
	ASL
	ASL					; Color to upper nibble
	TAX
	LDA FG_BG			; Pen 1 (FG)
	AND #$0F
	STX FG_BG
	ORA	FG_BG
	STA FG_BG
	LDA FG_MC1
	AND #$0F
	STX FG_MC1
	ORA FG_MC1
	STA FG_MC1
	RTS
+	CMP #$02
	BNE +
	LDA FG_MC1			; Pen 2 (MC1)
	AND #$F0
	STX FG_MC1
	ORA FG_MC1
	STA FG_MC1
	RTS
+	CMP #$03
	BNE +
	STX MC2			; Pen 3 (MC2)
+	RTS

;Color nibbles
FG_BG	!byte $10
FG_MC1	!byte $12
MC2		!byte $03

; -----------------------------------------------------------------------------
; 154: Plot point
; Parameters: Pen, X(16bit), Y(16bit)
Cmd9A:
	LDX #$04
	JSR GetGfxParms
	JSR _bmmode			; Bitmap mode or split screen active?
	BEQ +
	SEI
	+DisKernal a
	JSR	BMPLOT			; Plot point
	+EnKernal a
	JSR _bmack
	CLI
+	RTS

_bmmode:
	LDA FLAGS1
	AND #$10			; Split screen enabled?
	BEQ +
-	LDA $D012
	CMP #$50			; Wait for a raster somewhere near the top border
	BCC -
+	LDA $D011
	AND #$20
	RTS

_bmack:					; Ack any pending IRQ during drawing routines
	LDA #$FF
	STA $D019
	RTS

; -----------------------------------------------------------------------------
; 155: Line
; Parameters: Pen, X1(16bit), Y1(16bit), X2(16bit), Y2(16bit)
Cmd9B:
	LDX #$08
	JSR GetGfxParms
	JSR _bmmode			; Bitmap mode or split screen active?
	BEQ +
	SEI
	+DisKernal a
	JSR	BMLINE			; Draw line
	+EnKernal a
	JSR _bmack
	CLI
+	RTS

; -----------------------------------------------------------------------------
; 156: Box
; Parameters: Pen, X1(16bit), Y1(16bit), X2(16bit), Y2(16bit), Fill
Cmd9C:
	LDX #$08
	JSR GetGfxParms
	JSR	GetParam	; Fill flag
	CLC
	BEQ +
	SEC
+	JSR _bmmode			; Bitmap mode or split screen active?
	BEQ +
	SEI
	+DisKernal a
	JSR BMRECT
	+EnKernal a
	JSR _bmack
	CLI
+	RTS

; -----------------------------------------------------------------------------
; 157: Circle
; Parameters: Pen, center X(16bit), center Y(16bit), radius X(16bit), radius Y(16bit)
Cmd9D:
	LDX #$08
	JSR GetGfxParms
	JSR _bmmode			; Bitmap mode or split screen active?
	BEQ +
	SEI
	+DisKernal a
	JSR BMELLIPSE
	+EnKernal a
	JSR _bmack
	CLI
+	RTS

; -----------------------------------------------------------------------------
; 158: Fill
; Parameters: Pen, X(16bit), Y(16bit)
Cmd9E:
	LDX #$04
	JSR GetGfxParms
+	JSR _bmmode			; Bitmap mode or split screen active?
	BEQ +
	SEI
	+DisKernal a
	JSR BMPAINT			; PAINT
	+EnKernal a
	JSR _bmack
	CLI
+	RTS

; Get graphic command parameters
; Pen color and coordinates
; x = number of coordinates
GetGfxParms:
	STX .gp+1
	JSR GetParam	; Pen
	STA CCOL
	LDY #$00
-	JSR GetParam ; Get coordinates
	STA XPOS,Y
	INY
.gp	CPY #$04
	BNE -
	RTS

; -----------------------------------------------------------------------------
; 160: Selects the screen as the output for the received characters
CmdA0
	LDA	FLAGS1
	AND	#%10111111	; Switch to screen mode, Setting FLAGS1 bit 6 to 0
	STA	FLAGS1		; and exits command mode
	JMP	CmdFE

; -----------------------------------------------------------------------------
; 161: Selects the voice synthesizer as output for the received characters
CmdA1
	LDA	FLAGS1
	ORA	#%01000000	; Switch to voice mode, Setting FLAGS1 bit 6 to 1
	STA	FLAGS1		; and exits command mode
	JMP CmdFE
; -----------------------------------------------------------------------------
; 176: Sets cursor position, requires two parameter bytes: Column, row
; 	   Relative to the current text window

CmdB0
	JSR StopCRSR
	JSR	GetParam	; Reads one stream byte / Column
	CMP #39				; Greater than 39?
	BCC	+				; No, save it, get row
	LDA #39				; Yes, force 39
+	PHA					; temp save
	JSR	GetParam	; Reads one stream byte / Row
	CLC					; 0.13 relative position
	ADC WTOP			; 0.13 relative position
	TAX
	CPX WBOTTOM			; Greater than WBOTTOM?
	BCC +				; No, continue
	LDX WBOTTOM
    DEX                 ; WBOTTOM is exclusive
;+	CPX WTOP			; 0.12 absolute position
;	BCS +				; 0.12 absolute position
;	LDX WTOP			; 0.12 absolute position
+	PLA
	TAY					;LDY TEMP1
	CLC
	JSR KRNPLOT			; Set cursor position
	JSR StartCRSR
	JMP	CmdFE			; Exit command mode

; -----------------------------------------------------------------------------
; 177:	Fill a row with the selected character (screen code) cursor is not moved
;		Requires 2 parameter bytes: Row, screen_code

CmdB1
	JSR StopCRSR
	JSR GetParam ; Reads one stream byte / Row
	CMP #24			; Greater than 24?
	BCC +				; No, continue
	LDA #24			; Yes, force 24
+	TAX
	LDA $ECF0,X			; Get the row address low byte from the ROM table
	STA .cb11+1			; Screen
	STA .cb12+1			; ColorRAM
	LDA $D9,X
	AND #$03
	ORA #$04			; Row address high byte
	STA .cb11+2			; Screen
	EOR #$DC
	STA .cb12+2			; ColorRAM

	JSR GetParam ; Reads one stream byte / screen_code

	TAY					; Save screen_code

	; Fill row
	LDX #39
.cb11
	STA $0400,X
	LDA $0286			; Current Color
.cb12
	STA $D800,X
	TYA
	DEX
	BPL .cb11

	JMP StartCRSR

;	RTS

; -----------------------------------------------------------------------------
; 178: Set the cursor enable status, requires a single parameter byte

CmdB2
	LDA FLAGS1
	ORA #%00001000
	TAY
	JSR	GetParam	; Reads one stream byte
	BNE	CrSr00			; IF not $00 continue on CrSr00
	JSR StopCRSR
	LDA FLAGS1
	AND #%11110111
	TAY
CrSr00
	STY FLAGS1
	RTS             	;JMP ExitIrq

; -----------------------------------------------------------------------------
; 179: Split screen, requires 2 parameters, mode/row and background colors

UPBGC:
!byte $00				; Background color for the upper part of the split
BTBGC:
!byte $00				; Background color for the bottom part of the split
VMODE:
!byte $00				; Video mode for the upper part of the split

CmdB3
	JSR GetParam
	BEQ b3cancel
	BMI +
	LDX #%00001000
	BNE ++
+	LDX #%00011000
++	STX VMODE
	AND #$1F
    BEQ b3cancel
    CMP #25
    BCS b3cancel
	STA WTOP			; Set text window
	ASL
	ASL
	ASL					; .A*8
	CLC
	ADC #$30			; +48 = Scanline-2
	STA SPLITRST
	JSR GetParam
	STA UPBGC
	LSR
	LSR
	LSR
	LSR
	STA BTBGC
	LDA #%00010000
	ORA FLAGS1
	STA FLAGS1
	LDY #$00
	LDX WTOP
	CLC
	JMP KRNPLOT			; Set cursor position
;	RTS
b3cancel				; Cancel split screen
	JSR GetParam	; We had an orphan parameter before?
b3cancel2
	LDA #%11101111
	AND FLAGS1
	STA FLAGS1
	LDA #$00
	STA WTOP			; Set text window
	RTS

;---------------------------------
; Split screen interrupt routine

IrqB3:
	LDY BTBGC
	LDX $D012
-	CPX $D012
	BEQ -				; Synchronize jitter

	LDX #7				;2
-	DEX					;2
	BNE -				;3

	;NOP				;<----
	;LDY BTBGC			;4
	;NOP
	;NOP

	;LDA #$FF			;2
	ROL $D019			;4
;<- 50-55
	NOP
	NOP
	LDA #%00011011		;2 Text mode
	STA $D011			;4
	LDA #%11001000		;2
	STA $D016			;4 Disable multicolor
	;LDA BTBGC			;4
	LDA	#22				;2 Switch to text mode (uppercase/lowercase)
	STA	$D018			;4
	STY $D021			;4 Bottom section background color

	LDA #251			;2
	STA $D012			;4

	LDA #<Irq
	STA $0314
	LDA #>Irq
	STA $0315

	JMP IRQEXIT
; -----------------------------------------------------------------------------
; 181: Set text window, requires 2 parameters, top and bottom rows

CmdB5
	JSR GetParam
	BPL +
	LDA #$00
+	CMP #23
	BCC +
	LDA #23
+	STA WTOP
	JSR GetParam
	TAY
	BPL +
	LDY #$00
+	CPY #24
	BCC +
	LDY #24
+   CPY WTOP
    BCS +
    LDY WTOP
+	INY
	STY WBOTTOM
	LDY #$00
	LDX WTOP
	CLC
	JMP KRNPLOT		; Set cursor position
	;RTS

; -----------------------------------------------------------------------------
; 182: Scroll text window, requires 1 parameter: rows to scroll, signed byte
CmdB6
	JSR GetParam
	BEQ ++
	BPL +
	;Scroll up
	EOR #$FF
	TAY
	INY
-	JSR WinScrollU
	DEY
	BNE -
	BEQ ++
+	TAY
-	JSR WinScroll
	DEY
	BNE -

++	RTS

; -----------------------------------------------------------------------------
; 183: Set Ink color, requires 1 parameter: Color index
CmdB7
	JSR GetParam
	AND #$0F
	STA $0286
	JMP CmdFE

; -----------------------------------------------------------------------------
; 254: Exit command mode, setting FLAGS1 bit 7 to 0
CmdFE
	LDA	FLAGS1
	AND	#%01111111
	STA	FLAGS1
    RTS

; -----------------------------------------------------------------------------
