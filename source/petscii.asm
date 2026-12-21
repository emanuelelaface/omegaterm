; OmegaTerm C64 / petscii
; Derived from retroterm_univ.asm by Jorge Castillo and Pablo Roldán. See LICENSE.

; CHROUT replacement, equivalent to the Kernal routine but no quote mode, 40
; logical columns and text window support
; Petscii -> Screen code by Mace (from Codebase64)
; -----------------------------------------------------------------------------
CharOut
    CMP #$20		; if A<32 then...
    BCC ddCtrl      ; Control characters->

    CMP #$60		; if A<96 then...
    BCC dd1

    CMP #$80		; if A<128 then...
    BCC dd2

    CMP #$a0		; if A<160 then...
    BCC ddCtrl      ; Control characters->

    CMP #$c0		; if A<192 then...
    BCC dd4

    CMP #$ff		; if A<255 then...
    BCC ddRev

    LDA #$7e		; A=255, then A=126
    BNE ddEnd

dd2	AND #$5f		; if A=96..127 then strip bits 5 and 7
    BNE ddEnd

dd4	EOR #$c0		; if A=160..191 then flip bits 6 and 7
    BNE ddEnd

dd1 AND #$3f		; if A=32..95 then strip bits 6 and 7
    BPL ddEnd		; <- you could also do .byte $0c here

ddRev
    EOR #$80		; flip bit 7 (reverse on when off and vice versa)
ddEnd
    LDX $C7
    BEQ +
    ORA #$80        ; Inverse video

+   bit columns
    bpl +
    jmp widePrint
+   LDY CURRCOLUMN
    LDX CURRLINE
    STA (CURRLINEPTR),Y	; Write character to screen
    JSR UCRAM           ; Update Color RAM (Was $E4DA, not working with older Kernals)
    INY
    CPY #40             ; Reached right border?
    BEQ +
    STY CURRCOLUMN      ; Same row: screen and colour pointers are still valid.
    RTS
+
    LDY #00             ; Wrap to column 0
    INX
    CPX WBOTTOM         ; Pass bottom window border?
    BCC cu1            	; No, go update screen pointers
    DEX
    JSR WinScroll       ; Scroll text window

cu1 STY CURRCOLUMN
    STX CURRLINE
    JSR LINSTRT           ; Set start of line (.X = line)
    JSR SYNCCOL           ; Synchronize color RAM pointer
ce0 RTS
ddCtrl ;Control chars
    bit columns
    bpl +
    jmp wideControl
+
    CMP #$13			; Check for HOME
    BNE +				; No, next
    LDX WTOP
    LDY #$00
    BEQ cu1
+	CMP #$93			; Check for CLEAR
    BNE +				; No, next
    LDX WBOTTOM
-   DEX
    JSR CLRLINE			; Clear Line
    CPX WTOP
    BNE -
    LDX WTOP
    LDY #$00
    BEQ cu1
+	CMP #$91			; Check for Cursor UP
    BNE +				; No, next
    LDX CURRLINE
    CPX WTOP			; Cursor at the top of the text window?
    BEQ ce0				; Yes, do nothing
    DEX
    BPL cu1+2
+	CMP #$11			; Check for Cursor DOWN
    BNE +				; No, next
    LDX CURRLINE
    INX
    CPX WBOTTOM     	; Cursor beyond the bottom of the text window?
    BNE cu1+2			; No, update pointers
    DEX
    JSR WinScroll		; Yes, scroll text window
    BNE cu1+2
+	CMP #$9D			; Check for Cursor LEFT
    BNE ++				; No, next
    LDX CURRLINE
    LDY CURRCOLUMN
    DEY
    BPL cu1         	; Cursor still on same row -> update pointers
    CPX WTOP
    BEQ +           	; Cursor is already at the text window's HOME
    DEX
    LDY #38         	; < 39-1, to be incremented to the correct value further ahead
+   INY             	; 38 to 39 if going up a row, 255 to 0 if already at HOME
    BPL cu1         	; update pointers
++  CMP #$1D        	; Check for Cursor RIGHT
    BNE +           	; No, next
    LDX CURRLINE
    LDY CURRCOLUMN
    INY
    CPY #40         	; Beyond column 40?
    BNE cu1         	; No, update pointers
    LDY #$00
    INX
    CPX WBOTTOM     	; Do we need to scroll?
    BNE cu1         	; No, update pointers
    JSR WinScroll
    DEX
    JMP cu1
+   CMP #$0D        	; Check for RETURN
    BEQ +
    CMP #$8D        	; Check for SHIFT-RETURN
    BNE ++
;+	LDA SNDSTATUS
    ;BPL +
    ;JSR Beep			; Play beep if SNDSTATUS = $80
+   LDX CURRLINE
    LDY #0
    STY $C7
    INX
    CPX WBOTTOM     	; Beyond the text window's bottom?
    BEQ +
    JMP cu1         	; No, move cursor
+   DEX
    JSR WinScroll   	; Yes, scroll
+   JMP cu1
++  CMP #$14        	; Check for DELETE
    BNE ++          	; No, next
    LDX CURRLINE
    LDY CURRCOLUMN
    BEQ +           	; If already on column 0, branch
    DEY
    STY CURRCOLUMN
-   INY
    LDA (CURRLINEPTR),Y
    DEY
    STA (CURRLINEPTR),Y
    INY
    LDA ($F3),Y
    DEY
    STA ($F3),Y
    INY
    CPY #39
    BNE -
    LDA #$20        	; Space
    STA (CURRLINEPTR),Y
    LDA $0286
    STA ($F3),Y
-   JMP cu1+2
+   CPX WTOP
;    BNE +           	; At HOME?
    BEQ +				; Yes, do nothing <<<<<<<<<<<<<<<<<<<<<
    ;RTS             	; Yes, do nothing
;+
    LDY #39
    STY CURRCOLUMN
    DEX
    STX CURRLINE
    JSR LINSTRT       	; Update pointers
    JSR SYNCCOL
    LDA #$20        	; Space
    STA (CURRLINEPTR),Y
    LDA $0286
    STA ($F3),Y
+   RTS
++  CMP #$94        	; Check for INSERT
    BNE ++           	; No, next
    LDY #39
    LDA (CURRLINEPTR),Y
    CMP #$20        	; Space in the row's last column?
    BEQ +
-   RTS             	; No, do nothing
+   CPY CURRCOLUMN  	; Cursor at the last column?
    BEQ -	            ; Yes, do nothing
-   DEY
    LDA (CURRLINEPTR),Y
    INY
    STA (CURRLINEPTR),Y
    DEY
    LDA ($F3),Y
    INY
    STA ($F3),Y
    DEY
    CPY CURRCOLUMN
    BNE -
    LDA #$20
    STA (CURRLINEPTR),Y
    LDA $0286
    STA ($F3),Y
    RTS
++
sharedControls
    CMP #$12        	; Check for RVSON
    BNE +           	; No, next
    LDA #$01
    STA $C7         	; Reverse ON
    RTS
+   CMP #$92        	; Check for RVSOFF
    BNE +           	; No, next
    LDA #$00
    STA $C7         	; Reverse OFF
    RTS
+   CMP #$08        	; Check disable CBM+SHIFT
    BNE +           	; No, next
    LDA #$80
    STA $0291
    RTS
+   CMP #$09        	; Check enable CBM+SHIFT
    BNE +           	; No, next
    LDA #$00
    STA $0291
    RTS
+   CMP #$0E        	; Check switch to Uppercase/Lowercase
    BNE +
    LDA $D018
    ORA #$02
    BNE ++
+   CMP #$8E        	; Check switch to Uppercase/Graphics
    BNE +
    LDA $D018
    AND #$FD
++  STA $D018
    RTS
+	CMP #$07			; Check for BELL
    BNE +
    LDA #$14			; Mute sound
    STA SIDREG+18
    LDA #$15			; And turn it on again
    STA SIDREG+18
    RTS
+   JMP CHKCOL       	; Check colors (Kernal)
;    RTS

; --- Patch for old Kernal ---
; Update color RAM
UCRAM
    LDA $0286
    STA ($F3),Y
    RTS
; -----------------------------

; -----------------------------------------------------------------------------
; Text window scroll
; -----------------------------------------------------------------------------
WinScroll
    jsr checkMenu
    TXA
    PHA
    TYA
    PHA

    LDX WBOTTOM
    DEX
    STX .ws+1
    LDX WTOP
    DEX

-   INX
    JSR LINSTRT       ; Set start of line
.ws CPX #$18        ; Self modifying - Text window's bottom
    BCS +
    LDA $ECF1,X
    STA $AC
    LDA $DA,X
    JSR MOVLINE       ; Move screen row
    BMI -           ; Continue until reaching WBOTTOM

+   JSR CLRLINE       ; Clear screen row

    PLA
    TAY
    PLA
    TAX
    RTS

; -----------------------------------------------------------------------------
; Text window scroll up
; -----------------------------------------------------------------------------
WinScrollU
    jsr checkMenu
; 	TXA
; 	PHA
    TYA
    PHA
    LDX WTOP
    STX .wu+1
    LDX WBOTTOM
    DEX
-	JSR LINSTRT		; Set start of row
    DEX
    LDA $ECF0,x
    STA $AC
    LDA $D9,x
    JSR MOVLINE		; Move a screen row
.wu	CPX #$00		; Self modifying - Text window's top
    BNE -
    JSR CLRLINE		; Clear screen row
    PLA
    TAY
; 	PLA
; 	TAX
    RTS
