; OmegaTerm phone book. This extension is active only while the region
; $4d00-$bfff is intact. Each page contains five 64-byte records.
; Address first for compatibility with the native dialer, then the name.
bookPage     !byte 0
groupNo      !byte 0
slotNo       !byte 0
editLength   !byte 0
searchStart  !byte 0
matchNo      !byte $ff
needle       !fill 28,0
typedName    !fill 28,0
groupPages   !byte 0,2,17,19,22,25
groupLo      !byte <gRetro,<gC64,<gOther,<gAmiga,<gIssues,<gPersonal
groupHi      !byte >gRetro,>gC64,>gOther,>gAmiga,>gIssues,>gPersonal
gRetro       !text "RETROBBS",0
gC64         !text "C64 / 128",0
gOther       !text "MORE PETSCII",0
gAmiga       !text "AMIGA",0
gIssues      !text "LOGIN / CONNECT ISSUES",0
gPersonal    !text "PERSONAL",0

; Return $fb/$fc -> selected record, slotNo -> absolute zero-based index.
recordPtr
    lda bookPage
    asl
    asl
    clc
    adc bookPage
    adc entry
absPtr
    sta slotNo
    lsr
    lsr
    clc
    adc #>catalog
    sta $fc
    lda slotNo
    !for k,1,6 { asl }
    sta $fb
    rts
showField
    clc
    adc $fb
    ldy $fc
    jmp STROUT

renderDirectory
    lda widthDigit
    sta selectedWidth
    +StringOut otBanner
    ldx #5
-   lda bookPage
    cmp groupPages,x
    bcs +
    dex
    bpl -
+   stx groupNo
    lda groupLo,x
    ldy groupHi,x
    jsr STROUT
    +SetCursor 27,2
    +StringOut pageLabel
    ldx bookPage
    inx
    cpx #10
    bcs +
    lda #'0'
    jsr CHROUT
    ldx bookPage
    inx
+   lda #0
    jsr PRNINT
    +StringOut pageTotal
    lda #0
    sta entry
drawContact
    jsr recordPtr
    lda slotNo
    cmp matchNo
    bne +
    lda #$9e
    bne ++
+   lda #$9f
++  jsr CHROUT
    lda #$12
    jsr CHROUT
    lda entry
    clc
    adc #'1'
    jsr CHROUT
    lda #$92
    jsr CHROUT
    lda #32
    jsr CHROUT
    jsr recordPtr
    ldy #0
    lda ($fb),y
    bne +
    +StringOut emptySlot
    jmp endContact
+   lda #36
    jsr showField
    +StringOut indent
    jsr recordPtr
    lda #0
    jsr showField
endContact
    lda #13
    jsr CHROUT
    inc entry
    lda entry
    cmp #5
    bne drawContact
    +StringOut keysA
    lda #0
    ldx bookDrive
    jsr PRNINT
    +StringOut keysB
    +StringOut address
    +SetCursor 0,23
    +StringOut keysC
    rts

otBanner
    !text $93,$8e,$9f,$12," OMEGATERM ",$92,"  1.0   ",$05,"ULTIMATE II+ TCP/IP",13
    !text $9a,"BY EMANUELELAFACE     TURBO56K 0.8 UCI",13,$9e,0
pageLabel !text $9a,"PAGE ",$05,0
pageTotal !text $9a,"/32",13,0
indent    !text 13,$05,"  ",0
emptySlot !text $9b,"- EMPTY -",13,0
keysA
    !text $9f,"+/-",$05," PAGE  ",$9f,"SPACE",$05," GROUP  ",$9f,"P",$05," PERSONAL",13
    !text $9f,"1-5",$05," DIAL  ",$9f,"F1",$05," CONNECT   ",$9f,"F3",$05," EDIT",13
    !text $9f,"F5",$05," SAVE   ",$9f,"F7",$05," LOAD      ",$9f,"D",$05," DRIVE ",0
keysB
    !text 13,$9f,"C",$05," COLUMNS "
selectedWidth !text "40    ",$9f,"S",$05," FIND   ",$9f,"N",$05," NEXT",13
    !text $9f,"RETURN",$05," REDIAL   ",$9f,"C=+F1",$05," MENU / HANG UP",13,$9a,0
keysC
    !text $9f,"HOME",$05," TOP  ",$9f,"L",$05," OLD BOOK  ",$9f,"STOP",$05," BASIC",0

directoryKey
    cmp #'+'
    beq nextBookPage
    cmp #$1d
    beq nextBookPage
    cmp #'-'
    beq prevPage
    cmp #$9d
    beq prevPage
    cmp #$13
    beq firstPage
    cmp #'P'
    beq personalPage
    cmp #32
    beq nextGroup
    cmp #'S'
    bne +
    jmp findText
+   cmp #'N'
    bne +
    jmp findNext
+   cmp #'L'
    bne +
    jmp confirmImport
+   jmp standardKey
firstPage
    lda #0
    beq selectPage
personalPage
    lda #25
    bne selectPage
nextGroup
    ldx groupNo
    inx
    cpx #6
    beq firstPage
    lda groupPages,x
    bne selectPage
nextBookPage
    ldx bookPage
    inx
    jmp wrapPage
prevPage
    ldx bookPage
    dex
wrapPage
    txa
    and #31
selectPage
    sta bookPage
    lda #$ff
    sta matchNo
    jmp Redraw

; Input is kept off the directory until both fields are accepted.
saveNamed
    lda line
    beq eraseRecord
    jsr promptRow
    +StringOut namePrompt
    jsr readLabel
    bcs abandonEdit
    jsr recordPtr
    ldy #35
-   lda line,y
    sta ($fb),y
    dey
    bpl -
    lda typedName
    bne copyLabel
    ldy #36
    lda ($fb),y
    bne changedRecord
    ldx #customEnd-custom-1
-   lda custom,x
    sta typedName,x
    dex
    bpl -
copyLabel
    ldx #27
    ldy #63
-   lda typedName,x
    sta ($fb),y
    dey
    dex
    bpl -
changedRecord
    jmp bookChanged
abandonEdit
    jmp Redraw
eraseRecord
    jsr recordPtr
    lda #0
    ldy #63
-   sta ($fb),y
    dey
    bpl -
    jmp bookChanged
namePrompt !text $9f,"NAME  (RETURN KEEPS CURRENT NAME)",13,$05,"> ",0
custom !text "CUSTOM BBS",0
customEnd

readLabel
    lda #0
    sta editLength
    ldx #27
-   sta typedName,x
    dex
    bpl -
labelKey
    jsr awaitKey
    cmp #3
    bne +
    sec
    rts
+   cmp #13
    bne +
    clc
    rts
+   cmp #$14
    bne +
    ldx editLength
    beq labelKey
    dex
    stx editLength
    lda #0
    sta typedName,x
    lda #$14
    jsr CHROUT
    jmp labelKey
+   cmp #32
    bcc labelKey
    cmp #$5b
    bcs labelKey
    cmp #34
    beq labelKey
    ldx editLength
    cpx #27
    bcs labelKey
    sta typedName,x
    inc editLength
    jsr CHROUT
    jmp labelKey

; Case-insensitive substring search across the name and host:port.
findText
    jsr promptRow
    +StringOut searchPrompt
    jsr readLabel
    bcs cancelFind
    lda typedName
    bne +
cancelFind
    jmp Redraw
+
    ldx #27
-   lda typedName,x
    sta needle,x
    dex
    bpl -
    lda #$ff
    sta matchNo
findNext
    lda needle
    beq findText
    lda matchNo
    clc
    adc #1
    cmp #160
    bcc +
    lda #0
+   sta searchStart
findRecord
    jsr absPtr
    ldy #0
findByte
    sty field
    ldx #0
-   lda needle,x
    beq foundRecord
    cmp ($fb),y
    bne +
    iny
    inx
    bne -
+   ldy field
    iny
    cpy #64
    bne findByte
    lda slotNo
    clc
    adc #1
    cmp #160
    bcc +
    lda #0
+   cmp searchStart
    bne findRecord
    jsr promptRow
    +StringOut noMatch
    jmp menuWait
foundRecord
    lda slotNo
    sta matchNo
    ldx #0
-   cmp #5
    bcc +
    sbc #5
    inx
    bne -
+   stx bookPage
    jmp Redraw
searchPrompt !text $9f,"FIND NAME OR ADDRESS",13,$05,"> ",0
noMatch !text $96,"NO MATCH",0

; L is an explicit, confirmed import of a five-entry RTU.BOOK.
confirmImport
    jsr promptRow
    +StringOut legacyQuestion
    jsr awaitKey
    cmp #'Y'
    bne cancelImport
    jmp loadLegacy
cancelImport
    jmp Redraw
legacyQuestion !text $9f,"REPLACE PERSONAL 26 WITH RTU.BOOK? Y/N",0
importFive
    lda #25
    sta bookPage
    lda #0
    sta entry
    sta used
-   jsr recordPtr
    ldy #63
    lda #0
importClear
    sta ($fb),y
    dey
    bpl importClear
    ldy #0
    ldx used
importNext
    lda book,x
    sta ($fb),y
    inx
    iny
    cpy #36
    bne importNext
    stx used
    ldy #0
    lda ($fb),y
    beq +
    ldy #36
    ldx #0
importLabel
    lda imported,x
    sta ($fb),y
    iny
    inx
    cpx #9
    bne importLabel
    lda entry
    clc
    adc #'1'
    sta ($fb),y
+   inc entry
    lda entry
    cmp #5
    bne -
    jmp bookChanged
imported !text "IMPORTED "

; Record format: 36 bytes for HOST:PORT and 28 for the display name.
; Stage F7 below the inactive wide bitmap and under BASIC. Neither an
; interrupted read nor an invalid file can partially replace the live book.
bookDirty !byte 0
bookChanged
    lda #1
    sta bookDirty
    jmp Redraw
saveAll
    jsr promptRow
    +StringOut saving
    lda #fullWriteEnd-fullWrite
    ldx #<fullWrite
    ldy #>fullWrite
    jsr openBook
    bcs fullError
    ldx #2
    jsr CHKOUT
    bcs fullError
    lda #>catalog
    sta saveByte+2
    lda #0
    sta used
saveLoop
    ldx used
saveByte
    lda catalog,x
    jsr CHROUT
    jsr READST
    bne fullError
    inc used
    bne saveLoop
    inc saveByte+2
    lda saveByte+2
    cmp #$80
    bne saveLoop
    jsr closeBook
    jsr driveStatus
    bcc +
    jmp ioFail
+   lda #0
    sta bookDirty
    jsr promptRow
    +StringOut saved
    jmp menuWait
fullError
    jmp fileError
loadAll
    lda bookDirty
    beq +
    jsr promptRow
    +StringOut discardQ
    jsr awaitKey
    cmp #'Y'
    beq +
    jmp Redraw
+   jsr promptRow
    +StringOut loading
    lda #fullReadEnd-fullRead
    ldx #<fullRead
    ldy #>fullRead
    jsr openBook
    bcs fullError
    ldx #2
    jsr CHKIN
    bcs fullError
    lda #$88
    sta stageStore+2
    lda #0
    sta used
stageLoop
    jsr CHRIN
    ldx used
stageStore
    sta $8800,x
    cmp #0
    beq validField
    ; The last byte of both fields must be zero. No PETSCII controls
    ; or double quotes may reach the KERNAL through a directory label.
    pha
    txa
    and #63
    cmp #63
    beq badField
    cmp #35
    beq badField
    bcc checkHost
    pla
    cmp #32
    bcc fullError
    cmp #96
    bcs fullError
    cmp #34
    beq fullError
    bne validField
badField
    pla
    jmp fileError
checkHost
    pla
    jsr legal
    bcs fullError
validField
    jsr READST
    tax
    inc used
    bne moreBytes
    inc stageStore+2
    lda stageStore+2
    cmp #$90
    bne +
    lda #$a0
    sta stageStore+2
+   cmp #$c0
    beq lastByte
moreBytes
    cpx #0
    beq stageLoop
    jmp fileError
lastByte
    cpx #$40
    beq +
    jmp fileError
+   jsr closeBook
    ; Check the complete address grammar, including the port range.
    lda #$36
    sta $01
    lda #0
    sta verifySlot
validateRecord
    lda verifySlot
    jsr absPtr
    lda $fc
    clc
    adc #$30
    cmp #$90
    bcc +
    adc #$0f                ; carry is set for the second staging range
+   sta $fc
    ldy #35
-   lda ($fb),y
    sta line,y
    dey
    bpl -
    lda line
    beq +
    jsr parseLine
    bcs badBook
+   inc verifySlot
    lda verifySlot
    cmp #160
    bne validateRecord
    +Move $8800,catalog,$9000
    +Move $a000,catalog+$800,$c000
    +EnKernal a
    lda #0
    sta bookDirty
    jmp firstPage
badBook
    +EnKernal a
    jmp ioFail
verifySlot !byte 0
fullWrite !text "@0:OMEGA.BOOK,S,W"
fullWriteEnd
fullRead !text "OMEGA.BOOK,S,R"
fullReadEnd
saving !text $9f,"SAVING 160 SLOTS TO OMEGA.BOOK",0
loading !text $9f,"LOADING OMEGA.BOOK",0
discardQ !text $9f,"DISCARD UNSAVED CHANGES? Y/N",0
