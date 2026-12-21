; Native dialer. Copied from RAM under I/O only while offline.
; The five entries and last address are mirrored outside the overlay.
Menu
    lda #6
    sta $d020
    lda #0
    sta $d021
    lda #$14
    sta $d018
    lda bookDrive
    bne Redraw
    lda #8
    sta bookDrive
    sei
    +DisRoms a
    ldx #0
-   lda DRIVES,x
    bpl +
    inx
    cpx #8
    bne -
    beq ++
+   sta bookDrive
++  +EnKernal a
    cli
Redraw
    lda #'4'
    bit columns
    bpl +
    lda #'8'
+   sta widthDigit
    ldx bookReleased
    bne oldMenu
    jsr renderDirectory
    jmp menuStatus
oldMenu
    +StringOut title
    lda #0
    sta entry
drawEntry
    ldx entry
    txa
    clc
    adc #'1'
    jsr CHROUT
    lda #32
    jsr CHROUT
    jsr pointEntry
    lda $fb
    ldy $fc
    jsr STROUT
    lda #13
    jsr CHROUT
    inc entry
    lda entry
    cmp #5
    bne drawEntry
    +StringOut options
    lda #0
    ldx bookDrive
    jsr PRNINT
    +StringOut options2
    bit columns
    bvs +
    +StringOut toggleHint
    jmp ++
+   +StringOut wideReload
++  +StringOut options3
    +StringOut address
menuStatus
    +SetCursor 0,19
    lda uciCmd
    cmp #$c9
    bne noInterface
    lda reason
    beq showWarning
    cmp #'I'
    bne +
noInterface
    +StringOut missing
    jmp menuWait
+   cmp #'E'
    beq showCode
    cmp #'T'
    beq showTimeout
    cmp #'C'
    beq showWarning
    +StringOut badStream
    +StringOut operation
    lda fault
    sec
    sbc #'1'
    asl
    tax
    lda faultText,x
    ldy faultText+1,x
    jsr STROUT
    +StringOut tryAgain
    jmp menuWait
showWarning
    lda recovery
    beq menuWait
    +StringOut skipped
    lda recovery
    jsr CHROUT
    lda #0
    sta recovery
    jmp menuWait
showTimeout
    +StringOut timedOut
    jmp menuWait
showCode
    +StringOut fail
    +StringOut lastCode
    lda lastCode
    cmp #'8'
    bne menuWait
    lda lastCode+1
    cmp #'4'
    bne menuWait
    +StringOut unknownHost
    jmp menuWait
menuWait
    lda #0
    sta reason
    jsr awaitKey
    ldx bookReleased
    bne standardKey
    jmp directoryKey
standardKey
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
+   cmp #$86
    beq edit
    cmp #$87
    bne +
    jmp saveBook
+   cmp #$88
    bne +
    jmp loadBook
+   cmp #'C'
    bne +
    bit columns
    bvs resetMenu
    lda columns
    eor #$80
    sta columns
    jmp Redraw
+   cmp #'D'
    bne +
    inc bookDrive
    lda bookDrive
    cmp #16
    bcc resetMenu
    lda #8
    sta bookDrive
    bne resetMenu
+   jsr digit
    bcs menuWait
    jsr pointEntry
    ldy #0
    lda ($fb),y
    beq menuWait
-   lda ($fb),y
    sta address,y
    iny
    cpy #slotSize
    bne -
    jmp dial
manual
    jsr input
    bcs resetMenu
    jmp tryLine
resetMenu
    jmp Redraw
edit
    jsr promptRow
    +StringOut which
    jsr awaitKey
    jsr digit
    bcs resetMenu
    jsr input
    bcs resetMenu
    lda line
    beq saveSlot
    jsr parseLine
    bcs invalid
saveSlot
    ldx bookReleased
    bne +
    jmp saveNamed
+   jsr pointEntry
    ldy #slotSize-1
-   lda line,y
    sta ($fb),y
    dey
    bpl -
    jsr mirror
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
    jsr mirror
    jsr promptRow
    +StringOut connecting
    +StringOut address
    jsr netConnect
    jmp StartSession
invalid
    jsr promptRow
    +StringOut badAddress
    jmp menuWait
awaitKey
    jsr READKB
    beq awaitKey
    rts
digit
    sec
    sbc #'1'
    cmp #5
    sta entry
    rts
pointEntry
    ldx bookReleased
    bne +
    jmp recordPtr
+   ldx entry
    lda entryLo,x
    sta $fb
    lda entryHi,x
    sta $fc
    rts
entryLo !for i,0,4 { !byte <(book+i*slotSize) }
entryHi !for i,0,4 { !byte >(book+i*slotSize) }

mirror
    sei
    +DisRoms a
    ldx #bookSize-1
-   lda book,x
    sta bookSaved,x
    dex
    cpx #$ff
    bne -
    ldx #slotSize-1
-   lda address,x
    sta lastSaved,x
    dex
    bpl -
    +EnKernal a
    cli
    rts
promptRow
    +SetCursor 0,19
    +StringOut spaces
    +SetCursor 0,19
    rts

; C64 upper/graphics keyboard. Accept shifted PETSCII letters too.
input
    jsr promptRow
    +StringOut ask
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
    jsr CHROUT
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

; Normalize both keyboard input and old phonebook entries. Allow ATD, ATDT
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

; Explicit F5/F7. Use a separate sequential file, never RT.PREF.
saveBook
    ldx bookReleased
    bne +
    jmp saveAll
+   lda #writeEnd-writeName
    ldx #<writeName
    ldy #>writeName
    jsr openBook
    bcs fileError
    ldx #2
    jsr CHKOUT
    bcs fileError
    lda #0
    sta used
-   ldx used
    lda book,x
    jsr CHROUT
    jsr READST
    bne fileError
    inc used
    lda used
    cmp #bookSize
    bne -
    jsr closeBook
    jsr driveStatus
    bcs ioFail
    jsr promptRow
    +StringOut saved
    jmp menuWait
fileError
    jsr closeBook
ioFail
    jsr promptRow
    +StringOut diskError
    jmp menuWait
loadBook
    ldx bookReleased
    bne loadLegacy
    jmp loadAll
loadLegacy
    lda #readEnd-readName
    ldx #<readName
    ldy #>readName
    jsr openBook
    bcs fileError
    ldx #2
    jsr CHKIN
    bcs fileError
    lda #0
    sta used
    sta field
-   jsr CHRIN
    ldx used
    sta staging,x
    cmp #0
    beq +
    ldy field
    cpy #slotSize-1
    beq fileError
    jsr legal
    bcs fileError
+   inc field
    lda field
    cmp #slotSize
    bne +
    lda #0
    sta field
+   inc used
    jsr READST
    ldx used
    cpx #bookSize
    beq +
    cmp #0
    bne fileError
    beq -
+   cmp #$40
    bne fileError
    jsr closeBook
    ldx #bookSize-1
-   lda staging,x
    sta book,x
    dex
    cpx #$ff
    bne -
    jsr mirror
    lda bookReleased
    bne +
    jmp importFive
+   jmp Redraw
openBook
    jsr SETNAM
    lda #2
    ldx bookDrive
    ldy #2
    jsr SETLFS
    jmp OPEN
closeBook
    jsr CLRCHN
    lda #2
    jmp CLOSE
driveStatus
    lda #0
    jsr SETNAM
    lda #15
    ldx bookDrive
    tay
    jsr SETLFS
    jsr OPEN
    bcs +
    ldx #15
    jsr CHKIN
    bcs +
    jsr CHRIN
    cmp #'0'
    bne +
    jsr CHRIN
    cmp #'0'
    beq ++
+   sec
    bcs +++
++  clc
+++ php
    jsr CLRCHN
    lda #15
    jsr CLOSE
    plp
    rts

title
    !text $93,$8e,$9f,$12," OMEGATERM ",$92,"  ULTIMATE II+   ",$05,"TCP/IP",13
    !text $9a,"TURBO56K 0.8   /   C64   /   UCI 1.0",13,13
    !text $9f,"QUICK DIAL - RELOAD FOR FULL DIRECTORY",$05,13
    !byte 0
options
    !text 13,$9f,"F1",$05," CONNECT        ",$9f,"1-5",$05," DIAL",13
    !text $9f,"F3",$05," EDIT ENTRY     ",$9f,"D",$05,"   DRIVE ",0
options2
    !text 13,$9f,"F5",$05," SAVE BOOK      ",$9f,"F7",$05,"  LOAD BOOK",13
    !text $9f,"F8",$05," DISCONNECT     ",$9f,"STOP",$05," BASIC",13
    !text $9f,"C",$05,"  COLUMNS        "
widthDigit !text "40",0
toggleHint !text $9f,"  (40/80)",0
wideReload !text $96,"  RELOAD FOR 80",0
options3 !byte 13
    !text $9f,"RETURN",$05,"  REDIAL    ",$9f,"C=+F1",$05," MENU / HANG UP",13,0
ask         !text $9f,"IP OR HOST:PORT   (DEFAULT 6400)",13
            !text "E.G. 192.168.1.50:6400   STOP CANCELS",13,$05,"> ",0
which       !text $9f,"ENTRY 1-5? BLANK CLEARS THE ENTRY",0
connecting  !text $9f,"CONNECTING TO",13,$05,0
badAddress  !text $96,"INVALID HOST OR PORT",0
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
diskError   !text $96,"DISK ERROR OR INVALID PHONE BOOK",0
saved       !text $99,"PHONE BOOK SAVED",0
spaces      !fill 39,32
            !byte 13
            !fill 39,32
            !byte 13
            !fill 39,32
            !byte 0
writeName   !text "@0:RTU.BOOK,S,W"
writeEnd
readName    !text "RTU.BOOK,S,R"
readEnd
entry       !byte 0
used        !byte 0
field       !byte 0
port        !word 0
twice       !word 0
decimal     !byte 0
host        !fill slotSize,0
line        !fill slotSize,0
address     !fill slotSize,0
book        !fill bookSize,0
; The staging bytes are backed up but need no initial image.
staging = *
