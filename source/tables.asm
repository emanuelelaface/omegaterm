; OmegaTerm C64 / tables
; Derived from retroterm_univ.asm by Jorge Castillo and Pablo Roldán. See LICENSE.

CmdTable:
    !word Cmd80,Cmd81,Cmd82,Cmd83,Cmd84,Cmd85,Cmd86,Cmd87,CmdFE,mahoneyCmd,CmdFE,CmdFE,CmdFE,CmdFE,CmdFE,CmdFE
    !word Cmd90,Cmd91,Cmd92,Cmd93,CmdFE,CmdFE,CmdFE,CmdFE,Cmd98,Cmd99,Cmd9A,Cmd9B,Cmd9C,Cmd9D,Cmd9E,CmdFE
    !word CmdA0,CmdA1,CmdA2,CmdA3,CmdA4,CmdFE,CmdFE,CmdFE,CmdFE,CmdFE,CmdFE,CmdFE,CmdFE,CmdFE,CmdFE,CmdFE
    !word CmdB0,CmdB1,CmdB2,CmdB3,CmdB4,CmdB5,CmdB6,CmdB7

; Command parameter number table.
; bit-7 = 1 : Parameter not implemented
; $88 was a 22 kHz profile of $87. $89 took its place.
!if SERIAL = 0 {
    mahoney = $01
    mahoneyCmd = Cmd89
} else {
    mahoney = $80
    mahoneyCmd = CmdFE
}
CmdParTable:
	!byte $02  ,$01  ,$02  ,$00  ,$00  ,$19  ,$00  ,mahoney,$80  ,mahoney,$80  ,$80  ,$80  ,$80  ,$80  ,$80
	!byte $03  ,$02  ,$03  ,$80  ,$80  ,$80  ,$80  ,$80  ,$00  ,$02  ,$05  ,$09  ,$0A  ,$09  ,$05  ,$80
	!byte $00  ,$00  ,$00  ,$01  ,$01  ,$80  ,$80  ,$80  ,$80  ,$80  ,$80  ,$80  ,$80  ,$80  ,$80  ,$80
	!byte $02  ,$02  ,$01  ,$02  ,$00  ,$02  ,$01  ,$01

A4offsets:
!byte _sub0-A4array,_sub1-A4array,_sub2-A4array,_sub3-A4array
!byte _sub4-A4array,_sub5-A4array,_sub6-A4array,_subnull-A4array

; CmdA4 subsystems response array
A4array:
_sub0
	!byte $01,$00			; $00: Platform/Refresh rate
_sub1
	!byte $02,$28,$19		; $01: Text screen dimensions
_sub2
!if SERIAL = 0 {
    !byte $01,$00              ; network
} else {
    !if SERIAL = 38 {
        !byte $01,$0a          ; 38400
    } else {
        !byte $01,$0b          ; 57600
    }
}
_sub3
	!byte $02				; $03: RAM size
	!word $0040
_sub4
	!byte $02
	!word $0000				; $04: VRAM size
_sub5
	!byte $01,$00			; $05: Graphic modes
_sub6
!if SERIAL = 0 {
	!byte $02,$00,%00010001	; $06: Audio
} else {
    !byte $02,$00,$09         ; four-bit mono PCM clocked by the link
}
_subnull
    !byte $00
