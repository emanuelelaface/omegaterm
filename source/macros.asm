; OmegaTerm C64 / start
; Derived from retroterm_univ.asm by Jorge Castillo and Pablo Roldán. See LICENSE.

; -----------------------------------------------------------------------------

a = 0
x = 1
y = 2

!macro DisKernal .r{	; Disable Kernal (X)
	!if .r = a{
		LDA #$35
		STA $01
	}
	!if .r = x{
		LDX #$35
		STX $01
	}
	!if .r = y{
		LDY #$35
		STY $01
	}
}

!macro DisRoms .r{	; Disable all ROMs (A)
	!if .r = a{
		LDA #$34
		STA $01
	}
	!if .r = x{
		LDX #$34
		STX $01
	}
	!if .r = y{
		LDY #$34
		STY $01
	}
}

!macro EnKernal .r{	; Enable Kernal (A)
	!if .r = a{
		LDA #$37
		STA $01
	}
	!if .r = x{
		LDX #$37
		STX $01
	}
	!if .r = y{
		LDY #$37
		STY $01
	}
}

!macro SetCursor .col, .row {
	CLC
	LDY #.col
	LDX #.row
	JSR PLOT
}

; .Y contains number of characters printed on exit
!macro StringOut .addr {
	LDA #<.addr
	LDY #>.addr
	JSR STROUT
}

; Both overlay and startup copies run with RAM in the whole address space.
!macro Move .from, .to, .last {
    lda #<.from
    sta $fb
    lda #>.from
    sta $fc
    lda #<.to
    sta $fd
    lda #>.to
    sta $fe
    ldx #>(.last-.from)
    lda #<(.last-.from)
    jsr MoveBytes
}
