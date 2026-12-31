; Native dialer. Copied from RAM under I/O only while offline.
; Store the last address in the overlay image so redial survives a session.
; Screen rows are zero-based. The bottom five rows stay visible during input.
!macro MenuOut .addr {
    lda #<.addr
    ldy #>.addr
    jsr menuString
}
commandRow = 25-5
promptTop  = commandRow-3
Menu
    lda #6
    sta $d020
    lda #0
    sta $d021
Redraw
    lda #$16                ; screen at $0400, mixed-case character ROM
    sta $d018
    lda #'4'
    bit columns
    bpl +
    lda #'8'
+   sta widthDigit
    +MenuOut otBanner
    ldx directoryReleased
    bne manualOnly
    jsr renderDirectory
    jmp menuControls
manualOnly
    ; BASIC or a downloaded program owns the directory RAM.
    +MenuOut reloadHint
    +SetCursor 0,commandRow+1
    +MenuOut connectKey
menuControls
    +SetCursor 0,commandRow+3
    bit columns
    bvs +
    +MenuOut widthKey
    jmp ++
+   +MenuOut wideReload
++  +MenuOut commonKeys
    +SetCursor 0,promptTop
    +MenuOut address
menuStatus
    +SetCursor 0,promptTop+1
!if SERIAL = 0 {
    lda uciCmd
    cmp #$c9
    bne noInterface
    lda reason
    beq showWarning
    cmp #'I'
    bne +
noInterface
    +MenuOut missing
    jmp menuWait
+   cmp #'E'
    beq showCode
    cmp #'T'
    beq showTimeout
    cmp #'C'
    beq showWarning
    +MenuOut badStream
    +MenuOut operation
    lda fault
    sec
    sbc #'1'
    asl
    tax
    lda faultText,x
    ldy faultText+1,x
    jsr menuString
    +MenuOut tryAgain
    jmp menuWait
showWarning
    lda recovery
    beq menuWait
    +MenuOut skipped
    lda recovery
    jsr menuChar
    lda #0
    sta recovery
    jmp menuWait
showTimeout
    +MenuOut timedOut
    jmp menuWait
showCode
    +MenuOut fail
    +MenuOut lastCode
    lda lastCode
    cmp #'8'
    bne menuWait
    lda lastCode+1
    cmp #'4'
    bne menuWait
    +MenuOut unknownHost
    jmp menuWait
} else {
    jsr serialMenu
}
menuWait
    lda #0
    sta reason
    jsr awaitKey
    ldx directoryReleased
    bne standardKey
    jmp directoryKey
standardKey
!if SERIAL != 0 {
    jmp serialKey
plainKey
}
    cmp #$03
    bne +
    jmp ExitPrg
+   cmp #$85
    beq manual
    cmp #13
    bne +
    lda address
    beq manual
    jmp dial
+   cmp #'C'
    bne +
    bit columns
    bvs resetMenu
    lda columns
    eor #$80
    sta columns
    jmp Redraw
+   jmp menuWait
manual
    jsr input
    bcs resetMenu
    jmp tryLine
resetMenu
    jmp Redraw
dial
    ldx #slotSize-1
-   lda address,x
    sta line,x
    dex
    bpl -
tryLine
    jsr parseLine
    bcs invalid
    ; Only remember the validated endpoint, never the modem prefix.
    ldx #slotSize-1
-   lda line,x
    sta address,x
    dex
    bpl -
    jsr rememberAddress
    jsr promptRow
    +MenuOut connecting
    +MenuOut address
    jsr netConnect
    jmp StartSession
invalid
    jsr promptRow
    +MenuOut badAddress
    jmp menuWait
awaitKey
    jsr READKB
    beq awaitKey
    rts
rememberAddress
    sei
    +DisRoms a
    ldx #slotSize-1
-   lda address,x
    sta lastSaved,x
    dex
    bpl -
    +EnKernal a
    cli
    rts
promptRow
    +SetCursor 0,promptTop
    ldx #3
-   ldy #39
    lda #32
--  jsr CHROUT
    dey
    bne --
    lda #13
    jsr CHROUT
    dex
    bne -
    +SetCursor 0,promptTop
    rts

; Translate letters only at display time. Keep the directory, keyboard input,
; search terms and network bytes in their original encoding.
menuString
    sta $fb
    sty $fc
    ldy #0
menuField
-   lda ($fb),y
    beq +
    jsr menuChar
    iny
    bne -
+   rts
menuChar
    cmp #'A'
    bcc emitMenuChar
    cmp #'Z'+1
    bcs +
    ora #$80                ; shifted PETSCII for uppercase A-Z
    bne emitMenuChar
+   cmp #'a'
    bcc emitMenuChar
    cmp #'z'+1
    bcs emitMenuChar
    and #$df                ; unshifted PETSCII for lowercase a-z
emitMenuChar
    jmp CHROUT

; Accept shifted PETSCII letters too.
input
    jsr promptRow
    +MenuOut ask
    lda #0
    sta used
    ldx #slotSize-1
-   sta line,x
    dex
    bpl -
nextKey
    jsr awaitKey
    cmp #3
    beq cancelEdit
    cmp #13
    beq acceptEdit
    cmp #$14
    bne +
    ldx used
    beq nextKey
    dex
    stx used
    lda #0
    sta line,x
    lda #$14
    jsr CHROUT
    jmp nextKey
+   cmp #$c1
    bcc +
    cmp #$db
    bcs nextKey
    and #$7f
+   cmp #32
    beq storeKey
    jsr legal
    bcs nextKey
storeKey
    ldx used
    cpx #slotSize-1
    bcs nextKey
    sta line,x
    inc used
    jsr menuChar
    jmp nextKey
cancelEdit
    sec
    rts
acceptEdit
    clc
    rts
legal
    cmp #'-'
    beq validChar
    cmp #'.'
    beq validChar
    cmp #'0'
    bcc illegal
    cmp #$3b
    bcc validChar
    cmp #'A'
    bcc illegal
    cmp #$5b
    bcs illegal
validChar
    clc
    rts
illegal
    sec
    rts

; HOST or HOST:PORT. Reject empty, nondecimal, zero and >65535 ports.
parseLine
    jsr cleanDialString
    lda #0
    sta port
    sta port+1
    ldx #0
nameLoop
    cpx #slotSize
    bcs illegal
    lda line,x
    beq nameEnd
    cmp #':'
    beq nameEnd
    jsr legal
    bcs illegal
    cmp #'A'
    bcc +
    ora #$20
+   sta host,x
    inx
    bne nameLoop
nameEnd
    cpx #0
    beq illegal
    tay
    lda #0
    sta host,x
    tya
    cmp #':'
    beq portLoop
    lda #>6400
    sta port+1
    clc
    rts
portLoop
    inx
    cpx #slotSize
    bcs invalidPort
    lda line,x
    beq portEnd
    sec
    sbc #'0'
    cmp #10
    bcs invalidPort
    sta decimal
    asl port
    rol port+1
    bcs invalidPort
    lda port
    sta twice
    lda port+1
    sta twice+1
    asl port
    rol port+1
    bcs invalidPort
    asl port
    rol port+1
    bcs invalidPort
    clc
    lda port
    adc twice
    sta port
    lda port+1
    adc twice+1
    bcs invalidPort
    sta port+1
    clc
    lda port
    adc decimal
    sta port
    lda port+1
    adc #0
    bcs invalidPort
    sta port+1
    jmp portLoop
portEnd
    lda port
    ora port+1
    beq invalidPort
    clc
    rts
invalidPort
    sec
    rts

; Normalize typed addresses and redial requests. Allow ATD, ATDT
; and ATDP joined to a dotted IPv4 address. A DNS name needs a separating
; space so a name such as ATD-BBS.EXAMPLE is never silently redirected.
cleanDialString
    ldx #slotSize-1
-   lda line,x
    beq trimNext
    cmp #32
    bne trimStart
    lda #0
    sta line,x
trimNext
    dex
    bpl -
plainHost
    rts
trimStart
    ldx #0
    jsr skipSpaces
    jsr removeLead
    lda line
    cmp #'A'
    bne plainHost
    lda line+1
    cmp #'T'
    bne plainHost
    lda line+2
    cmp #'D'
    bne plainHost
    ldx #3
    lda line,x
    cmp #'T'
    beq +
    cmp #'P'
    bne ++
+   inx
++  lda line,x
    cmp #32
    bne checkDotted
    jsr skipSpaces
    jmp removeLead
checkDotted
    stx firstDigit
    lda #0
    sta dots
    ldy #0
scanIPv4
    cpx #slotSize
    bcs cleanDone
    lda line,x
    beq ipEnd
    cmp #':'
    beq ipEnd
    inx
    cmp #'.'
    beq ipDot
    sec
    sbc #'0'
    cmp #10
    bcs cleanDone
    iny
    cpy #4
    bcc scanIPv4
    rts
ipDot
    cpy #0
    beq cleanDone
    inc dots
    ldy #0
    beq scanIPv4
ipEnd
    cpy #0
    beq cleanDone
    lda dots
    cmp #3
    bne cleanDone
    ldx firstDigit
removeLead
    cpx #0
    beq cleanDone
    ldy #0
-   lda line,x
    sta line,y
    iny
    inx
    cpx #slotSize
    bcc -
    lda #0
-   sta line,y
    iny
    cpy #slotSize
    bcc -
cleanDone
    rts
skipSpaces
    lda line,x
    cmp #32
    bne cleanDone
    inx
    cpx #slotSize
    bcc skipSpaces
    rts
firstDigit !byte 0
dots       !byte 0

otBanner
!if SERIAL = 0 {
    !text $93,$9f,$12," OMEGATERM ",$92,"MUC+SID ",$05,"ULTIMATE II+ TCP/IP",13
    !text $9a,"By EMANUELE LAFACE    TURBO56K 0.8 UCI",13,$9e,0
} else {
    !text $93,$9f,$12," OMEGATERM ",$92,$05
!if SERIAL = 232 { !text " TURBO232   57600 8N1" }
!if SERIAL = 38  { !text " SWIFTLINK  38400 8N1" }
!if SERIAL = 56  { !text " USER PORT  57600 8N1" }
    !text 13,$9a,"By EMANUELE LAFACE   TURBO56K 0.8",13,$9e,0
}
reloadHint  !text 13,$9f,"RELOAD OMEGATERM FOR THE BBS DIRECTORY",0
connectKey  !text $9f,"F1",$05," CONNECT",0
widthKey    !text $9f,"C",$05," COLUMNS "
widthDigit  !text "40",0
wideReload  !text $96,"RELOAD FOR 80",0
commonKeys  !text $9f,"             STOP",$05," BASIC",13
            ; No carriage return on the last row: it would scroll the header.
            !text $9f,"RETURN",$05," REDIAL   ",$9f,"C=+F1",$05
!if SERIAL = 0 {
            !text " MENU / HANG UP",$9a,0
} else {
            !text " BACK TO MENU",$9a,0
}
ask         !text $9f,"IP OR HOST:PORT   (DEFAULT 6400)",13
            !text "E.G. 192.168.1.50:6400   STOP CANCELS",13,$05,"> ",0
connecting  !text $9f,"CONNECTING TO",13,$05,0
badAddress  !text $96,"INVALID HOST OR PORT",0
!if SERIAL = 0 {
missing     !text $96,"ENABLE COMMAND INTERFACE ON ULTIMATE",0
timedOut    !text $96,"UCI TIMEOUT OR INCOMPLETE DATA",0
badStream   !text $96,"UCI ",0
faultText   !word fault1,fault2,fault3,fault4,fault5,fault6
fault1      !text " - UNEXPECTED STATE",0
fault2      !text " - MISSING STATUS",0
fault3      !text " - MISSING HEADER",0
fault4      !text " - BAD BYTE COUNT",0
fault5      !text " - TRUNCATED DATA",0
fault6      !text " - EXTRA DATA",0
tryAgain    !text 13,$05,"RETURN  RECONNECT",0
skipped     !text $96,"SKIPPED BAD BLOCK - ",0
fail        !text $96,"UCI ERROR ",0
unknownHost !text " - HOST NOT FOUND",13,$05,"F1  TRY AGAIN WITH IP:PORT",0
} else {
!src "serial_menu.asm"
}
used        !byte 0
port        !word 0
twice       !word 0
decimal     !byte 0
host        !fill slotSize,0
line        !fill slotSize,0
address     !fill slotSize,0
