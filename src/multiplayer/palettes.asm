; ============================================================================
; mario-2-4p-nes — Dynamic Per-Area Multiplayer Palette Matcher (PRG Bank 6-7)
; ============================================================================
; Called at the end of ApplyPalette (Bank 6-7) when PPUBuffer_301 already holds
; the area's 32-byte BG + Sprite palette ($3F00-$3F1F):
;   PPUBuffer_301 + $13..$16 : Sprite Palette 0 (dedicated to players!)
;   PPUBuffer_301 + $17..$1A : Sprite Palette 1 (untouched enemy palette 1)
;   PPUBuffer_301 + $1B..$1E : Sprite Palette 2 (untouched enemy palette 2)
;   PPUBuffer_301 + $1F..$22 : Sprite Palette 3 (untouched enemy palette 3)
;
; In 1-Player mode: leaves Palette 0 untouched (exact vanilla colors) and sets
; MP_CharPalette[0..3] = 0.
;
; In 2P-4P mode: leaves ALL enemy palettes 1..3 100% untouched, assigns each
; character (Mario=0, Princess=1, Toad=2, Luigi=3) its best matching palette
; among 0..3, and programs Palette 0 (and RestorePlayerPalette1..3 so bomb
; flashes restore cleanly!) in [skin, color, dark] order matching the 1<->3
; remapped multiplayer CHR banks.
; ============================================================================

; Swapped [skin, color, dark] palettes for Palette 0 when programmed in MP mode
MP_Pal0_Luigi:
	.db $36, $2A, $01 ; Light skin, Luigi green, dark blue
MP_Pal0_Toad:
	.db $27, $30, $01 ; Warm skin, white mushroom cap, dark blue
MP_Pal0_Princess:
	.db $36, $25, $06 ; Light skin, Peach pink, brown hair
MP_Pal0_Mario:
	.db $27, $16, $01 ; Warm skin, Mario red, dark blue

MP_AssignAreaPalettes:
	LDA MP_NumPlayers
	CMP #$02
	BCS MP_AssignPal_Multi

	; 1P mode: exact vanilla palette 0 for all
	LDA #$00
	STA MP_CharPalette + 0
	STA MP_CharPalette + 1
	STA MP_CharPalette + 2
	STA MP_CharPalette + 3
	RTS

MP_AssignPal_Multi:
	; Character Select colors take priority in EVERY world (Worlds 1-7)!
	;   Mario    (0) -> Pal 1 ($30, $16 red,   $0F)
	;   Princess (1) -> Pal 3 ($30, $25 pink,  $0F) [or Pal 0 in Wart's room]
	;   Toad     (2) -> Pal 0 ($27, $30 WHITE, $01 dark blue — exact Character Select!)
	;   Luigi    (3) -> Pal 2 ($38/$36, $2A green, $0F) [or Pal 3 in Wart's room]
	LDA #$01
	STA MP_CharPalette + Character_Mario
	LDA #$03
	STA MP_CharPalette + Character_Princess
	LDA #$00
	STA MP_CharPalette + Character_Toad
	LDA #$02
	STA MP_CharPalette + Character_Luigi

	; Check if Enemy Palette 3 has green ($2A — World 7 Wart boss room)
	LDA PPUBuffer_301 + $21
	CMP #$2A
	BNE MP_AssignPal_NotWart

	; Wart's room: Luigi uses Wart's green Pal 3, Princess uses dedicated Pal 0 pink,
	; and Toad gets exact Character Select colors ($27, $30, $01) in Pal 2!
	LDA #$03
	STA MP_CharPalette + Character_Luigi
	LDA #$00
	STA MP_CharPalette + Character_Princess
	LDA #$02
	STA MP_CharPalette + Character_Toad
	LDA #$27
	STA PPUBuffer_301 + $1C
	LDA #$30
	STA PPUBuffer_301 + $1D
	LDA #$01
	STA PPUBuffer_301 + $1E
	LDX #$06 ; offset to MP_Pal0_Princess
	JMP MP_AssignPal_WritePal0

MP_AssignPal_NotWart:
	; Ensure Enemy Palette 2 mid-color is Luigi green ($2A) so Luigi is always green
	; while Toad ALWAYS keeps his authentic Character Select white/blue Pal 0!
	LDA #$2A
	STA PPUBuffer_301 + $1D
	LDX #$03 ; offset to MP_Pal0_Toad ($27, $30, $01)

MP_AssignPal_WritePal0:
	; Write chosen 3 colors into PPUBuffer_301+$14..$16 AND RestorePlayerPalette1..3
	LDA MP_Pal0_Luigi, X
	STA PPUBuffer_301 + $14
	STA RestorePlayerPalette1
	LDA MP_Pal0_Luigi + 1, X
	STA PPUBuffer_301 + $15
	STA RestorePlayerPalette2
	LDA MP_Pal0_Luigi + 2, X
	STA PPUBuffer_301 + $16
	STA RestorePlayerPalette3
	RTS
