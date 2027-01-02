; Original C64 workspace layout and KERNAL symbols
	RXBYTE		= $C004
	TEMPCNT1	= $C006
	BYTECNT		= $61
	BORDERCLR	= $C009
	FLAGS1		= $C00A
	STREAMFLAG	= $C00D
	TIMER1		= $C016
	CRSRTIMER	= $C017
	CRSRCHAR	= $C019
	STREAMBM	= $C01A
	STREAMCNT	= $C01E
	CRSRCOLOR   = $C01F
	SNDSTATUS	= $C020
	WTOP		= $C021
	WBOTTOM		= $C022
	TEMPCNT2	= $C023
	BLOCKPTR	= $C024
    SPLITRST    = $c026
    activeSplit = $c027     ; current frame, latched by the upper IRQ
    UPBGC       = $c028
    BTBGC       = $c029
    VMODE       = $c02a
	SIDREG = $D400
	VICREG = $D000
	COLORMEM = $D800
	CURRLINEPTR = $D1
	PRNINT	= $BDCD
	STROUT = $AB1E
	BASWRM	= $E386
	KRNPLOT = $E50A
	CLRSCRN	= $E544
	CHKCOL	= $E8CB
	MOVLINE = $E9C8
	LINSTRT = $E9F0
	CLRLINE = $E9FF
	SYNCCOL = $EA24
	KRNIRQ	= $EA31
	IRQEXIT	= $EA81
	READKB	= $F142
	NMITRAN = $FE43
	SECLSN	= $FF93
	UNLSN	= $FFAE
	LISTEN	= $FFB1
	READST	= $FFB7
	SETLFS	= $FFBA
	SETNAM 	= $FFBD
	OPEN	= $FFC0
	CLOSE	= $FFC3
	CHKOUT	= $FFC9
	CLRCHN	= $FFCC
	CHROUT	= $FFD2
	PLOT	= $FFF0
	SIDREGS = $02A7
	XPOS	= $2AD
	YPOS	= $2AF
	XDES	= $2B1
	YDES	= $2B3
	BMPTR	= $8C
	CCOL	= $9E
	MAXCMD = $B7

CURRCOLUMN = $d3
CURRLINE = $d6
rxBase = $fc00
pcmRing = $f400
packetSize = 892
netPtr = $f7   ; UCI copy pointer. Never use $fb-$fe (download CRC and length).
srcPtr = $f9
directoryBase = $4d00
catalog = directoryBase
directoryCode = catalog + 160*64
CHKIN = $ffc6
CHRIN = $ffcf
muH = $67
muHow = $68
muRetired = $c00e
directoryReleased = $c00c   ; resident workspace, initially zero
slotSize = 36
!if rxBase+packetSize > $fffa { !error "RX overlaps interrupt vectors" }
!if pcmRing+$800 > rxBase { !error "PCM overlaps RX" }

; First byte of the 80-column display. A longer download retires it.
!if SERIAL = 0 { wideFirst = $7c00 } else { wideFirst = $8000 }
!if SERIAL = 0 {
    digiPeriod = $67
    ; Shared with the drawing workspace, never live during graphics.
    pcmReady = $69
    pcmRunning = $6a
}
