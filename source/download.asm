; OmegaTerm C64 / download
; Derived from retroterm_univ.asm by Jorge Castillo and Pablo Roldán. See LICENSE.

; ------------------------------------------
; Save to disk routines
    CRC = 	$0740	; CRC result
    CRCHI = $0900	; CRC tables
    CRCLO = $0A00
    FNAME = $02A7	; Null terminated file name
    FNL = 	$03FF	; Filename length

; Copy Memory
; Source at SOURCEPTR($FB/$FC)
; Destination at DESTPTR($FD/$FE)
; Size at CSIZE($58/$59)
CSIZE		= $58
SOURCEPTR 	= $FB
DESTPTR		= $FD

_MemCpy
--	LDY #$00
-	LDA (SOURCEPTR),Y
    STA (DESTPTR),Y
    LDA CSIZE
    BNE +
    LDA CSIZE+1
    BEQ ++
    DEC CSIZE+1
+	DEC CSIZE
    INY
    BNE -

    INC	SOURCEPTR+1
    INC DESTPTR+1
    BNE --
++	RTS

_Cmd86
    JSR MAKECRCTABLE

DESTADDR	= $0B00
BBUF		= $0600

    ; Copy routine to lower RAM ($0B00)
    LDX #$01
-	LDA _86data,X
    STA SOURCEPTR,X
    LDA _86data+2,X
    STA DESTPTR,X
    LDA _86data+4,X
    STA CSIZE,X
    DEX
    BPL -

    JSR _MemCpy		;Do mem copy
    LDX #$07
-	LDA DRIVES,X	;Copy list of detected drives to low RAM
    STA _drives,X
    DEX
    BPL -
    JMP bsave
_86data
    !word _bsstart,DESTADDR,_bsend-_bsstart-1

_bsstart:
!pseudopc $0B00{
bsave:
    +EnKernal a
    LDA #$00
    STA $D020
    STA $D021
    JSR b3cancel2	; Cancel split screen

    CLI
    ; Print message
    +StringOut bst1
    JSR GetParam	; Get file type

    ; LDA RXBYTE

    BMI +				; Bit 7 = 1 : PRG, else SEQ
    LDA #<bst5
    STA .ft+1			; Set file type OPEN string addr
    LDA #>bst5
    STA .ft+2
    LDA #<bst3
    LDY #>bst3
    BNE ++
+	LDA #<bst4
    STA .ft+1			; Set file type OPEN string addr
    LDA #>bst4
    STA .ft+2
    LDA #<bst2
    LDY #>bst2
++	JSR STROUT
    +StringOut bst1a
    JSR ReadString	; Get filename
    +SetCursor $0A,$01
    ; Print filename
    +StringOut FNAME
    +SetCursor $20,$0B
    ; Print buffer frame
    +StringOut bst6

    JSR UBlock		; Print counters
    JSR URetry

    LDX #$00
    STX _curdrv		; Find first available drive #
-	CPX #$08
    BEQ ++			; No available drive found > CANCEL
    LDA _drives,X
    BPL +			; Available drive
    INX
    BNE -

+	STX _curdrv		; Store as current drive
    JSR ddrive

ConfirmDownload
-   jsr checkMenu
    LDA $C5			; Matrix value for last keypress
    CMP #$19		; Wait for 'Y'
    BEQ .y1
    CMP #$27		; Or 'N'
    BNE +
++	LDY #$42		; CANCEL
    BNE .bb
+	CMP #$28		; '+'
    BNE +
    JSR ndrive		; Get next drive
    JMP -
+	CMP #$2B		; '-'
    BNE -
    JSR pdrive		; Get previous drive
    JMP -

.y1	;Continue
    +SetCursor $0B,$08
    +StringOut bst9	; Print abort message

    LDY FNL			; add write string to filename
    LDX #$00
.ft	LDA bst4,X
    STA FNAME,Y
    INY
    INX
    CPX #$04
    BNE .ft
    TXA
    CLC
    ADC FNL
    JSR .bo				; Open file. Input .A = filename length. Returns flag on .Y

; Read block
    LDA #$00
    STA $D015			; Disable sprites
    LDA	#$10			; Triangle wave on channel 1 / gate off
    STA	SIDREG+4
.bb
    LDA $C5				; Keymatrix
    CMP #$03			; F7?
    BNE +
    LDY #$42			; ABORT!
+	SEI
    TYA
    JSR SendByte
    ; RetroBBS transmits length and CRC most significant byte first.
    LDY #$03
    CLI
-	JSR GetParam

    STA $FB,Y			; $FD/$FE : Size
    DEY
    BPL -

    SEI

    ;If block size = 0, exit transfer
    LDY $FD
    STY .c+1		; Set CRC check counter limit
    BNE +
    LDA $FE
    BNE +
    JMP .be			; 0 length -> end transfer
+   lda $fe
    beq +
    cmp #1
    bne diskSizeError
    cpy #0
    bne diskSizeError
+   lda #<BBUF
    STA BLOCKPTR
    LDA	#>BBUF
    STA BLOCKPTR+1	; Destination
    LDX $FE
    JSR _Cmd82		; Receive block
    ;check CRC
    LDY #$FF
    STY CRC
    STY CRC+1
    INY
-	LDA BBUF,Y
    JSR UPDCRC
    INY
.c	CPY #$00
    BNE -
    LDA $FB
    CMP CRC
    BNE .er			; CRC doesn't match, error
    LDA $FC
    CMP CRC+1
    BNE .er			; CRC doesn't match, error
    ;Write to disk
    JSR UBlock
    JSR bwrite		; Write block
    ;LDY #$80		; OK
    JMP .bb			; Get next block
.er
    JSR URetry
    LDY #$AA		; ERROR
    JMP .bb			; Retry

diskSizeError
    ; Preserve the TCP stream and cancel this file only. The block
    ; length is known, but must never overflow the 256-byte disk buffer.
    lda #'D'
    sta recovery
    lda $fd
    sta BYTECNT
    lda $fe
    sta BYTECNT+1
    +DisKernal a
    jsr skipPayload
    +EnKernal a
    ldy #$42
    jmp .bb

    ;Open file
.bo
    ;LDA FNL	; Name length
    LDX #<FNAME
    LDY #>FNAME
    JSR SETNAM	  	; call SETNAM

    LDA _curdrv		; current selected drive
    CLC
    ADC #$08
    TAX
    LDA #$02    	; file number 2
    TAY	;LDY #$02      	; secondary address 2
    JSR SETLFS     	; call SETLFS
    inc downloadOn
    JSR OPEN    	; call OPEN
    BCS .error		; Carry set if the file could not be opened
    LDX #$02		; filenumber 2
    JSR CHKOUT		; call CHKOUT (file 2 now used as output)
    BCS .error
    JSR CLRCHN		; CLRCHN
    LDY #$81		; OK
    RTS

.error	; Handle errors - Cancels transfer
    JSR .bc			; Close file
    LDY #$42		; CANCEL
    RTS

.bc		; Close file
    lda #0
    sta downloadOn
    LDA #$02
    JSR CLOSE		; CLOSE
    JMP CLRCHN		; CLRCHN
    ;RTS

.be		; Transfer complete
    JSR	.bc			; Close file
    JSR CLRSCRN		; Clear Screen and make sure Screen link table is correct
    SEI
    +DisKernal x
    RTS

bwrite 	; Write data
    LDY $FD			; Get counter limit
    STY .b1+1
    LDX #$02		; filenumber 2
    JSR CHKOUT		; call CHKOUT (file 2 now used as output)
    bcs .error
    LDY #$00
-	JSR	READST		; call READST
    BNE .error			; handle error
    LDA BBUF,Y
    JSR CHROUT		; call CHROUT (write byte to file)
    INY
.b1	CPY #$00
    BNE -
    JSR CLRCHN		; CLRCHN
    LDY #$81		; OK
    RTS

; Quick CRC computation with lookup tables
UPDCRC:
    EOR CRC+1
    TAX
    LDA CRC
    EOR CRCHI,X
    STA CRC+1
    LDA CRCLO,X
    STA CRC
    RTS

;Update received block count
UBlock:
    +SetCursor $00,$06
    +StringOut bst7
    LDA bcount
    LDX bcount+1
    JSR PRNINT		; Print number
    INC bcount+1
    BNE +
    INC bcount
+	RTS

bcount
    !byte	$00,$00

;Update retries count
URetry:
    +SetCursor $00,$07
    +StringOut bst8
    LDA rcount
    LDX rcount+1
    JSR PRNINT		; Print number
    INC rcount+1
    BNE +
    INC rcount
+	RTS

rcount
    !byte	$00,$00

ReadString
    LDY #$00
-   JSR GetParam
    BEQ +
    CPY #16
    BCS -
    STA FNAME,Y
    INY
    BNE -
+   STA FNAME,Y
    STY FNL
    RTS

; Find next available drive
ndrive:
    LDX _curdrv
-	INX
    CPX #$08
    BEQ +
    LDA _drives,X
    BMI -
    STX _curdrv
+	JMP ddrive
;	RTS

;Find previous available drive
pdrive:
    LDX _curdrv
-	DEX
    BMI +
    LDA _drives,X
    BMI -
    STX _curdrv
+	JMP ddrive
;	RTS

;Print drive number
ddrive:
    +SetCursor 11,2
    +StringOut bst10
    CLC
    LDA _curdrv
    ADC #$08
    TAX
    LDA #$00
    JSR PRNINT	; Print number
    ; and wait for key release
-   jsr checkMenu
    LDA $C5
    CMP #$40
    BNE -
    RTS

; File save text
bst1:
    !byte	$93,$8E,$99,$92	;Clear, upp/gfx, light green, rvsoff
    !text	"SAVE INCOMING ",$00
bst1a:
    !text 	"FILE",$0D
    !text	$05,"FILENAME:",$0D
    !text	$9E,"TO DRIVE ",$12,"+",$92,"    ",$12,"-",$0D
    !text	$11,$81,"CONTINUE? (Y/N)",$05,$00
bst2:	;Program
    !text	"PROGRAM ",$00
bst3:	;Sequential
    !text	"SEQUENTIAL ",$00
bst4:	;Write Program
    !text	",P,W"
bst5:	;Write Sequential
    !text	",S,W"
; Buffer frame
bst6:
    !byte $9E		; Yellow
    !fill $27,$AF	; 39 _
    !byte $BA
    !fill $07,$0D
    !fill $08,$1D	; cursor
    !byte $6F
    !fill $27,$B7	; 39
    !byte $05, $00	; White
; Block count
bst7:
    !text "BLOCKS:      "
    !fill $05,$9D
    !byte $00
; Retry count
bst8:
    !text "RETRIES:      "
    !fill $05,$9D
    !byte $00
; Abort text
bst9:
    !text "HOLD ",$12," F7 ",$92," TO ABORT",$00
; Drive clean spaces
bst10:
    !text "  ",$9D,$9D,$00

; Selected drive
_curdrv:
    !byte $00
; Detected drives copy
_drives:
bsend
}
_bsend
; Generate CRC tables
MAKECRCTABLE:
    LDX #0          ; X counts from 0 to 255
BYTELOOP
    LDA #0          ; A contains the low 8 bits of the CRC-16
    STX CRC         ; and CRC contains the high 8 bits
    LDY #8          ; Y counts bits in a byte
BITLOOP
    ASL
    ROL CRC         ; Shift CRC left
    BCC NOADD       ; Do nothing if no overflow
    EOR #$21        ; else add CRC-16 polynomial $1021
    PHA             ; Save low byte
    LDA CRC         ; Do high byte
    EOR #$10
    STA CRC
    PLA             ; Restore low byte
NOADD
    DEY
    BNE BITLOOP     ; Do next bit
    STA CRCLO,X     ; Save CRC into table, low byte
    LDA CRC         ; then high byte
    STA CRCHI,X
    INX
    BNE BYTELOOP    ; Do next byte
    RTS
