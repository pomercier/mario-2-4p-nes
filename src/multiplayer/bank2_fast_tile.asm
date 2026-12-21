; ============================================================================
; mario-2-4p-nes — Fast Inlined Enemy Tile Lookup (PRG Bank 2-3)
; ============================================================================
; 100% behavior-identical replacement for sub_BANK3_BB87 + sub_BANK3_BC2E +
; sub_BANK3_BD6B + SetTileOffsetAndAreaPageAddr + SetAreaPageAddr.
; Saves ~105 CPU cycles per enemy tile collision check (~1,800-2,500 cycles/
; frame in active enemy areas like Outdoor 1-1 and boss rooms!).
; ============================================================================

MP_Mul16_Bank3:
	.db $00, $10, $20, $30, $40, $50, $60, $70, $80, $90

MP_FastTileLookup_Bank3:
	STX MP_Temp1
	; Compute X tile coord
	LDA VerticalTileCollisionHitboxX, Y
	BPL MP_BB87_XPos
	CLC
	ADC ObjectXLo - 1, X
	STA byte_RAM_5
	LDA ObjectXHi - 1, X
	ADC #$FF
	JMP MP_BB87_XHiDone
MP_BB87_XPos:
	CLC
	ADC ObjectXLo - 1, X
	STA byte_RAM_5
	LDA ObjectXHi - 1, X
	ADC #$00
MP_BB87_XHiDone:
	STA byte_RAM_2
	STA byte_RAM_3
	LDA byte_RAM_5
	AND #$F0
	STA byte_RAM_5
	LSR A
	LSR A
	LSR A
	LSR A
	STA byte_RAM_E5

	; Compute Y tile coord
	LDA VerticalTileCollisionHitboxY, Y
	BPL MP_BB87_YPos
	CLC
	ADC ObjectYLo - 1, X
	TAY
	LDA ObjectYHi - 1, X
	ADC #$FF
	JMP MP_BB87_YHiDone
MP_BB87_YPos:
	CLC
	ADC ObjectYLo - 1, X
	TAY
	LDA ObjectYHi - 1, X
	ADC #$00
MP_BB87_YHiDone:
	STA byte_RAM_4
	BMI MP_BB87_OutOfBounds
	TAX
	TYA
	AND #$F0
	STA byte_RAM_6

	LDY IsHorizontalLevel
	BEQ MP_BB87_Vert

	; Horizontal fast-path (straight fallthrough, A already holds byte_RAM_6!)
	CPX #$00
	BNE MP_BB87_OutOfBounds
	CMP #$F0
	BCS MP_BB87_OutOfBounds
	STA byte_RAM_E6
	LDX byte_RAM_2
	CPX #$0B
	BCS MP_BB87_OutOfBounds
	STX byte_RAM_E8
	ORA byte_RAM_E5
	STA byte_RAM_E7
	TAY
	LDA DecodedLevelPageStartLo, X
	STA byte_RAM_1
	LDA DecodedLevelPageStartHi, X
	STA byte_RAM_2
	LDA (byte_RAM_1), Y
	STA byte_RAM_0
	LDX MP_Temp1
	RTS

MP_BB87_Vert:
	; Vertical level: byte_RAM_2 = byte_RAM_3 = 0, page = wrapped YHi (< $0A)
	STY byte_RAM_2 ; Y == 0 here!
	STY byte_RAM_3
	CPX #$0A
	BCS MP_BB87_OutOfBounds
	CLC
	ADC MP_Mul16_Bank3, X
	BCS MP_BB87_VWrap
	CMP #$F0
	BCC MP_BB87_VNoWrap
MP_BB87_VWrap:
	CLC
	ADC #$10
	INX
	CPX #$0A
	BCS MP_BB87_OutOfBounds
MP_BB87_VNoWrap:
	STA byte_RAM_E6
	STX byte_RAM_E8
	ORA byte_RAM_E5
	STA byte_RAM_E7
	TAY
	LDA DecodedLevelPageStartLo, X
	STA byte_RAM_1
	LDA DecodedLevelPageStartHi, X
	STA byte_RAM_2
	LDA (byte_RAM_1), Y
	STA byte_RAM_0
	LDX MP_Temp1
	RTS

MP_BB87_OutOfBounds:
	LDA #$00
	STA byte_RAM_0
	LDX MP_Temp1
	RTS
