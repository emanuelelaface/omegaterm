; Disk-backed directory. Five 64-byte records per page, editable in RAM.
; This code must not run after BASIC or a download takes over $4d00-$7fff.
; Keep the five two-line entries vertically centered between header and footer.
firstEntryRow = 3+(commandRow-3-10)/2
entry        !byte 0
field        !byte 0
directoryPage     !byte 0
groupNo      !byte 0
slotNo       !byte 0
editLength   !byte 0
searchStart  !byte 0
matchNo      !byte $ff
needle       !fill 28,0
typedName    !fill 28,0
groupPages   !byte 0,2,17,19,22,25   ; from the list, see loadBook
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
    lda directoryPage
    asl
    asl
    clc
    adc directoryPage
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

renderDirectory
    ldx #5
-   lda directoryPage
    cmp groupPages,x
    bcs +
    dex
    bpl -
+   stx groupNo
    lda groupLo,x
    ldy groupHi,x
    jsr menuString
    +SetCursor 27,2
    +MenuOut pageLabel
    ldx directoryPage
    inx
    cpx #10
    bcs +
    lda #'0'
    jsr CHROUT
    ldx directoryPage
    inx
+   lda #0
    jsr PRNINT
    +MenuOut pageTotal
    jsr bookControls
    +SetCursor 0,firstEntryRow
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
    +MenuOut emptySlot
    jmp endContact
+   ldy #slotSize
    jsr menuField
    +MenuOut addressIndent
    jsr recordPtr
    ldy #0
    jsr menuField
endContact
    lda #13
    jsr CHROUT
    inc entry
    lda entry
    cmp #5
    bne drawContact
    +SetCursor 0,commandRow
    +MenuOut directoryKeys
    rts

pageLabel !text $9a,"PAGE ",$05,0
pageTotal !text $9a,"/32",0
; A two-column indent lines the address up with the name after the slot number.
addressIndent !text 13,$05,"  ",0
emptySlot !text $9b,"- EMPTY -",13,0
directoryKeys
    !text $9f,"+/-",$05," PAGE    ",$9f,"SPACE",$05," GROUP  ",$9f,"P",$05," PERSONAL",13
    !text $9f,"1-5",$05," DIAL    ",$9f,"F1",$05," CONNECT   ",$9f,"F3",$05," EDIT (RAM)",13
    !text $9f,"S",$05," FIND      ",$9f,"N",$05," NEXT       ",$9f,"HOME",$05," TOP",0

directoryKey
    cmp #$88                ; F7
    beq +
    cmp #'L'
    bne ++
+   jmp loadBook
++  cmp #'D'
    bne +
    jmp changeDrive
+
    cmp #'+'
    beq nextDirPage
    cmp #$1d
    beq nextDirPage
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
+   cmp #$86
    beq edit
    cmp #'1'
    bcc +
    cmp #'6'
    bcs +
    sec
    sbc #'1'
    sta entry
    jsr recordPtr
    ldy #0
    lda ($fb),y
    bne dialSlot
    jmp menuWait
dialSlot
-   lda ($fb),y
    sta line,y
    iny
    cpy #slotSize
    bne -
    jmp tryLine
+   jmp standardKey
firstPage
    lda #0
    beq selectPage
personalPage
    lda groupPages+5
    bne selectPage
nextGroup
    ldx groupNo
    inx
    cpx #6
    beq firstPage
    lda groupPages,x
    bne selectPage
nextDirPage
    ldx directoryPage
    inx
    jmp wrapPage
prevPage
    ldx directoryPage
    dex
wrapPage
    txa
    and #31
selectPage
    sta directoryPage
    lda #$ff
    sta matchNo
    jmp Redraw

; Only update a record after both fields are accepted.
edit
    jsr promptRow
    +MenuOut which
    jsr awaitKey
    sec
    sbc #'1'
    cmp #5
    bcs abandonEdit
    sta entry
    jsr input
    bcs abandonEdit
    lda line
    beq eraseRecord
    jsr parseLine
    bcc +
    jmp invalid
+
    jsr promptRow
    +MenuOut namePrompt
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
    bne edited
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
edited
    lda #1
    sta bookDirty
    lda #$ff
    sta matchNo
abandonEdit
    jmp Redraw
eraseRecord
    jsr recordPtr
    lda #0
    ldy #63
-   sta ($fb),y
    dey
    bpl -
    jmp edited
which !text $9f,"ENTRY 1-5? BLANK CLEARS THE ENTRY",0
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
    jsr menuChar
    jmp labelKey

; Case-insensitive substring search across the name and host:port.
findText
    jsr promptRow
    +MenuOut searchPrompt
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
    +MenuOut noMatch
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
+   stx directoryPage
    jmp Redraw
searchPrompt !text $9f,"FIND NAME OR ADDRESS",13,$05,"> ",0
noMatch !text $96,"NO MATCH",0
