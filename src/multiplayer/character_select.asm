; ============================================================================
; mario-2-4p-nes — Integrated 1-4 Player Character Select Screen (PRG Bank A-B)
; ============================================================================
; Preserves the original SMB2 Character Select visuals, portraits, font,
; palettes, confirmation poses, and music while adding:
;   - Player count selector (1 PLAYER / 2 PLAYERS / 3 PLAYERS / 4 PLAYERS)
;   - Hardware Four Score gating for 3P/4P (1P/2P work without Four Score)
;   - Independent per-player cursors via controller_id (Left/Right/A/B)
;   - Strict unique character confirmation (no duplicates even on same-frame A)
;   - Clear non-overlapping P1/P2/P3/P4 indicators aligned to the 4 portraits
;   - Preserves prior character assignments between levels
;   - Seamless 1P UX (A confirms & starts immediately, identical to vanilla)
;   - 2P-4P Start on Controller 1 launches once all active players are ready
; ============================================================================

; Character ID order left-to-right on screen:
;   Visual index 0 -> Mario    (char_id = 0, portrait col 9,  OAM offset $00, pal 0)
;   Visual index 1 -> Luigi    (char_id = 3, portrait col 13, OAM offset $10, pal 1)
;   Visual index 2 -> Toad     (char_id = 2, portrait col 17, OAM offset $20, pal 2)
;   Visual index 3 -> Princess (char_id = 1, portrait col 21, OAM offset $30, pal 3)

; Map char_id (0=Mario, 1=Princess, 2=Toad, 3=Luigi) -> visual column offset (low byte)
; Each portrait is 16px (2 tiles) wide; 2-tile "P1".."P4" tags center cleanly above each head!
MP_CS_CharColOffset:
	.db $09 ; Mario    (cols 9..10:  "P1" centered over X=$48-$57)
	.db $15 ; Princess (cols 21..22: "P4" centered over X=$A8-$B7)
	.db $11 ; Toad     (cols 17..18: "P3" centered over X=$88-$97)
	.db $0D ; Luigi    (cols 13..14: "P2" centered over X=$68-$77)

; Map char_id (0..3) -> visual left-to-right slot (0=Mario, 1=Luigi, 2=Toad, 3=Princess)
MP_CS_CharToVis:
	.db $00 ; Mario    -> 0
	.db $03 ; Princess -> 3
	.db $02 ; Toad     -> 2
	.db $01 ; Luigi    -> 1

; Map visual slot (0..3) -> char_id (0..3)
MP_CS_VisToChar:
	.db Character_Mario    ; 0
	.db Character_Luigi    ; 1
	.db Character_Toad     ; 2
	.db Character_Princess ; 3

; Nametable row base (Hi, Lo) indexed by per-portrait stack_idx (0..3):
;   stack_idx 0 (normal): $21E0 (row 15, aligned straight line directly above portraits!)
;   stack_idx 1 (2nd on same portrait): $21C0 (row 14, neatly stacked above)
;   stack_idx 2 (3rd on same portrait): $22C0 (row 22, directly below portrait)
;   stack_idx 3 (4th on same portrait): $22E0 (row 23, below row 22)
MP_CS_RowHi:
	.db $21, $21, $22, $22
MP_CS_RowBaseLo:
	.db $E0, $C0, $C0, $E0

; Digit tiles '1', '2', '3', '4' in SMB2 Character Select font
MP_CS_DigitTiles:
	.db $D1, $D2, $D3, $D4

; Player count banner strings (12 bytes each, drawn at $218A)
; Font: A=$DA..Z=$F3, 0=$D0..9=$D9, '-'=$F4, space=$FB
MP_CS_CountStrings:
	; 0: "- 1 PLAYER -"
	.db $F4, $FB, $D1, $FB, $E9, $E5, $DA, $F2, $DE, $EB, $FB, $F4
	; 1: "-2 PLAYERS-"
	.db $F4, $D2, $FB, $E9, $E5, $DA, $F2, $DE, $EB, $EC, $F4, $FB
	; 2: "-3 PLAYERS-"
	.db $F4, $D3, $FB, $E9, $E5, $DA, $F2, $DE, $EB, $EC, $F4, $FB
	; 3: "-4 PLAYERS-"
	.db $F4, $D4, $FB, $E9, $E5, $DA, $F2, $DE, $EB, $EC, $F4, $FB

; "PRESS START " (12 bytes, drawn at $230A when all 2P-4P players confirmed)
MP_CS_PressStartText:
	.db $E9, $EB, $DE, $EC, $EC, $FB, $EC, $ED, $DA, $EB, $ED, $FB

; 6 unordered 2P character-pair lookup table:
;   Index = (low_char << 2) | high_char -> CHR bank ($80..$85)
MP_2PPairBankTable:
	; low=0 (Mario):    (0,0) (0,1)=$80 (0,2)=$81 (0,3)=$82
	.db $80, $80, $81, $82
	; low=1 (Princess): (1,0) (1,1)     (1,2)=$83 (1,3)=$84
	.db $80, $83, $83, $84
	; low=2 (Toad):     (2,0) (2,1)     (2,2)     (2,3)=$85
	.db $81, $83, $85, $85
	; low=3 (Luigi):
	.db $82, $84, $85, $85

; ----------------------------------------------------------------------------
; Entry point called from DoCharacterSelectMenu (PRG Bank A-B already mapped!)
; ----------------------------------------------------------------------------
MP_DoCharacterSelectMenu:
	; Initialize menu state: preserve previous MP_NumPlayers & cursors between levels
	LDA MP_BootInitDone
	CMP #$5A
	BEQ MP_CS_BootReady
	JSR MP_InitNewGame
MP_CS_BootReady:
	; Ensure Four Score constraint is respected if Four Score was unplugged between levels
	LDA MP_FourScoreDetected
	BNE MP_CS_CheckInit
	LDA MP_NumPlayers
	CMP #$03
	BCC MP_CS_CheckInit
	LDA #$02
	STA MP_NumPlayers

MP_CS_CheckInit:
	; Reset confirmations & claims for this menu session (keep MP_MenuCursor defaults)
	LDX #$03
MP_CS_ResetConfirmLoop:
	LDA #$00
	STA MP_MenuConfirmed, X
	LDA #$FF
	STA MP_MenuCharTaken, X
	LDA MP_MenuInitialized
	BNE MP_CS_KeepCursor
	LDA MP_DefaultCharOrder, X
	STA MP_MenuCursor, X
MP_CS_KeepCursor:
	DEX
	BPL MP_CS_ResetConfirmLoop

	LDA #$01
	STA MP_MenuInitialized
	LDA #$00
	STA MP_MenuNeedsRedraw

	; 2-phase VBlank-safe initial redraw (strictly <1,600 cycles/NMI -> zero screen shake!)
	JSR MP_CS_UpdateVisuals_Phase1
	JSR WaitForNMI_TurnOnPPU
	JSR MP_CS_UpdateVisuals_Phase2
	JSR WaitForNMI_TurnOnPPU

; ============================================================================
; Main Character Select Loop
; ============================================================================
MP_CS_MainLoop:
	JSR WaitForNMI_TurnOnPPU

	; Preserve pending Phase 2 redraw (MP_MenuNeedsRedraw == 1); new inputs set it to 2.
	LDA MP_MenuNeedsRedraw
	CMP #$02
	BCC MP_CS_KeepPhaseState
	LDA #$00
	STA MP_MenuNeedsRedraw
MP_CS_KeepPhaseState:

	; 1. Check Player 1 Up / Down / Select to change player count (when P1 unconfirmed)
	LDA MP_MenuConfirmed + 0
	BNE MP_CS_AfterCountChange

	LDA MP_PadPress + 0
	AND #(ControllerInput_Up | ControllerInput_Down | ControllerInput_Select)
	BEQ MP_CS_AfterCountChange

	; Determine max allowed players: 4 if Four Score detected, else 2
	LDY #$02
	LDA MP_FourScoreDetected
	BEQ MP_CS_MaxCountSet
	LDY #$04
MP_CS_MaxCountSet:
	STY MP_Temp0 ; max players (2 or 4)

	LDA MP_PadPress + 0
	AND #ControllerInput_Up
	BNE MP_CS_DecCount

	; Down or Select -> increment MP_NumPlayers (wrap 1..max)
	INC MP_NumPlayers
	LDA MP_NumPlayers
	CMP MP_Temp0
	BCC MP_CS_CountChanged
	BEQ MP_CS_CountChanged
	LDA #$01
	STA MP_NumPlayers
	BNE MP_CS_CountChanged

MP_CS_DecCount:
	DEC MP_NumPlayers
	BNE MP_CS_CountChanged
	LDA MP_Temp0
	STA MP_NumPlayers

MP_CS_CountChanged:
	; Release any players >= MP_NumPlayers who might have been confirmed
	LDX #$03
MP_CS_ReleaseRemovedLoop:
	CPX MP_NumPlayers
	BCC MP_CS_ReleaseNext
	LDA MP_MenuConfirmed, X
	BEQ MP_CS_ReleaseNext
	LDA #$00
	STA MP_MenuConfirmed, X
	LDY MP_MenuCursor, X
	LDA #$FF
	STA MP_MenuCharTaken, Y
MP_CS_ReleaseNext:
	DEX
	BPL MP_CS_ReleaseRemovedLoop

	LDA #SoundEffect1_CherryGet
	STA SoundEffectQueue1
	LDA #$02
	STA MP_MenuNeedsRedraw

MP_CS_AfterCountChange:
	; 2. Process each active player slot (0 .. MP_NumPlayers - 1) independently!
	LDX #$00
MP_CS_PlayerLoop:
	CPX MP_NumPlayers
	BCC MP_CS_PlayerLoopBody
	JMP MP_CS_PlayerLoopDone
MP_CS_PlayerLoopBody:

	; Read this slot's independent hardware controller (controller_id = MP_PlayerCtrlId[X])
	LDY MP_PlayerCtrlId, X
	LDA MP_PadPress, Y
	STA MP_Temp1 ; newly pressed buttons for this player

	; If already confirmed, only allow B to cancel & release character
	LDA MP_MenuConfirmed, X
	BEQ MP_CS_SlotUnconfirmed

	LDA MP_Temp1
	AND #ControllerInput_B
	BNE MP_CS_DoCancel
	JMP MP_CS_PlayerNext
MP_CS_DoCancel:

	; Cancel confirmation and free character
	LDA #$00
	STA MP_MenuConfirmed, X
	LDY MP_MenuCursor, X
	LDA #$FF
	STA MP_MenuCharTaken, Y
	LDA #SoundEffect1_CherryGet
	STA SoundEffectQueue1
	LDA #$02
	STA MP_MenuNeedsRedraw
	JMP MP_CS_PlayerNext

MP_CS_SlotUnconfirmed:
	; Check Left / Right cursor movement
	LDA MP_Temp1
	AND #(ControllerInput_Left | ControllerInput_Right)
	BEQ MP_CS_CheckConfirmA

	; Convert current char_id -> visual order (0..3) so Right moves visually right.
	; Auto-skip already-confirmed characters (up to 4 tries) for effortless selection!
	LDY MP_MenuCursor, X
	LDA MP_CS_CharToVis, Y
	STA MP_Temp0
	LDA #$04
	STA byte_RAM_0 ; max skip attempts
MP_CS_MoveStep:
	LDA MP_Temp1
	AND #ControllerInput_Right
	BEQ MP_CS_CheckLeft
	INC MP_Temp0
MP_CS_CheckLeft:
	LDA MP_Temp1
	AND #ControllerInput_Left
	BEQ MP_CS_WrapVis
	DEC MP_Temp0
MP_CS_WrapVis:
	LDA MP_Temp0
	AND #$03
	STA MP_Temp0
	TAY
	LDA MP_CS_VisToChar, Y
	TAY
	LDA MP_MenuCharTaken, Y
	CMP #$FF
	BEQ MP_CS_MoveCommit
	DEC byte_RAM_0
	BNE MP_CS_MoveStep
MP_CS_MoveCommit:
	TYA
	STA MP_MenuCursor, X
	LDA #SoundEffect1_CherryGet
	STA SoundEffectQueue1
	LDA #$02
	STA MP_MenuNeedsRedraw
	JMP MP_CS_PlayerNext

MP_CS_CheckConfirmA:
	LDA MP_Temp1
	AND #ControllerInput_A
	BEQ MP_CS_PlayerNext

	; Verify character is NOT already confirmed by another player
	LDY MP_MenuCursor, X
	LDA MP_MenuCharTaken, Y
	CMP #$FF
	BNE MP_CS_PlayerNext ; Already claimed! Reject cleanly.

	; Claim character for this player_slot
	TXA
	STA MP_MenuCharTaken, Y
	LDA #$01
	STA MP_MenuConfirmed, X
	TYA
	STA MP_PlayerCharId, X
	LDA #SoundEffect1_CherryGet
	STA SoundEffectQueue1
	LDA #$02
	STA MP_MenuNeedsRedraw

MP_CS_PlayerNext:
	INX
	JMP MP_CS_PlayerLoop

MP_CS_PlayerLoopDone:
	; 3. Check if all active players are confirmed
	JSR MP_CS_AreAllConfirmed
	BEQ MP_CS_NotAllReady

	; In 1-Player mode: start immediately on confirmation (exact vanilla SMB2 behavior!)
	LDA MP_NumPlayers
	CMP #$01
	BEQ MP_CS_LaunchGame

	; In 2P-4P mode: check Start on Controller 1
	LDA MP_PadPress + 0
	AND #ControllerInput_Start
	BNE MP_CS_LaunchGame

MP_CS_NotAllReady:
	LDA MP_MenuNeedsRedraw
	BEQ MP_CS_SkipVisuals
	CMP #$02
	BCC MP_CS_RunPhase2
	JSR MP_CS_UpdateVisuals_Phase1
	LDA #$01
	STA MP_MenuNeedsRedraw
	BNE MP_CS_SkipVisuals
MP_CS_RunPhase2:
	JSR MP_CS_UpdateVisuals_Phase2
	LDA #$00
	STA MP_MenuNeedsRedraw
MP_CS_SkipVisuals:
	JMP MP_CS_MainLoop

; ============================================================================
; Launch Game: Finalize Assignments, Configure CHR Mode, Play Confirm Animation
; ============================================================================
MP_CS_LaunchGame:
	; Ensure visuals reflect final confirmed state across 2 VBlank-safe frames
	JSR MP_CS_UpdateVisuals_Phase1
	JSR WaitForNMI_TurnOnPPU
	JSR MP_CS_UpdateVisuals_Phase2
	JSR WaitForNMI_TurnOnPPU

	; Commit active player slots & character assignments
	LDA MP_PlayerCharId + 0
	STA CurrentCharacter

	LDX #$03
MP_CS_CommitLoop:
	CPX MP_NumPlayers
	BCS MP_CS_SlotInactive
	LDA #MP_Active_Alive
	STA MP_PlayerActive, X
	LDA MP_MenuCursor, X
	STA MP_PlayerCharId, X
	JMP MP_CS_CommitNext
MP_CS_SlotInactive:
	LDA #MP_Active_Off
	STA MP_PlayerActive, X
MP_CS_CommitNext:
	DEX
	BPL MP_CS_CommitLoop

	; Configure CHR bank mode for gameplay (1P=0, 2P=1, 3P/4P=2)
	JSR MP_ConfigureCHRBankMode

	; Refresh title card text for the upcoming stage
	LDX CurrentWorld
	LDY CurrentLevel
	JSR DisplayLevelTitleCardText

	; Authentic SMB2 confirmation pose delay ($40 + $40 frames)
	LDA #$40
	STA byte_RAM_10
	JSR WaitForNMI

MP_CS_ConfirmDelay1:
	JSR WaitForNMI
	DEC byte_RAM_10
	BPL MP_CS_ConfirmDelay1

	; Return all portraits to standing pose briefly like vanilla
	LDY #$3F
MP_CS_RestoreStandLoop:
	LDA PlayerSelectMarioSprites1, Y
	STA SpriteDMAArea + $10, Y
	DEY
	BPL MP_CS_RestoreStandLoop

	LDA #$40
	STA byte_RAM_10
MP_CS_ConfirmDelay2:
	JSR WaitForNMI
	DEC byte_RAM_10
	BPL MP_CS_ConfirmDelay2

	LDA #Music2_StopMusic
	STA MusicQueue2
	RTS

; ----------------------------------------------------------------------------
; Returns A=1 (Z=0) if all active slots 0..MP_NumPlayers-1 are confirmed, else A=0 (Z=1)
; ----------------------------------------------------------------------------
MP_CS_AreAllConfirmed:
	LDX #$00
MP_CS_AllConfLoop:
	CPX MP_NumPlayers
	BCS MP_CS_AllConfYes
	LDA MP_MenuConfirmed, X
	BEQ MP_CS_AllConfNo
	INX
	BNE MP_CS_AllConfLoop
MP_CS_AllConfYes:
	LDA #$01
	RTS
MP_CS_AllConfNo:
	LDA #$00
	RTS

; ----------------------------------------------------------------------------
; Configure MP_CharBankMode, MP_Active2PBank, MP_2PCharA, MP_2PCharB
; ----------------------------------------------------------------------------
MP_ConfigureCHRBankMode:
	LDA MP_NumPlayers
	CMP #$01
	BNE MP_CfgCHR_Not1P
	LDA #$00
	STA MP_CharBankMode
	RTS

MP_CfgCHR_Not1P:
	CMP #$02
	BNE MP_CfgCHR_3or4P
	LDA #$01
	STA MP_CharBankMode

	; Sort the 2 active character IDs so MP_2PCharA < MP_2PCharB
	LDA MP_PlayerCharId + 0
	CMP MP_PlayerCharId + 1
	BCC MP_CfgCHR_Ordered
	; Swap
	TAX
	LDA MP_PlayerCharId + 1
	STA MP_2PCharA
	STX MP_2PCharB
	JMP MP_CfgCHR_Lookup2P
MP_CfgCHR_Ordered:
	STA MP_2PCharA
	LDA MP_PlayerCharId + 1
	STA MP_2PCharB
MP_CfgCHR_Lookup2P:
	LDA MP_2PCharA
	ASL A
	ASL A
	ORA MP_2PCharB
	TAX
	LDA MP_2PPairBankTable, X
	STA MP_Active2PBank
	RTS

MP_CfgCHR_3or4P:
	LDA #$02
	STA MP_CharBankMode
	RTS

; ----------------------------------------------------------------------------
; Update Character Select PPU buffer ($0301), portrait poses (OAM), and palettes
; Total PPUBuffer_301 size <= 95 bytes -> transfers cleanly in a single VBlank!
; ----------------------------------------------------------------------------
MP_CS_UpdateVisuals_Phase1:
	LDY #$00 ; write cursor in PPUBuffer_301

	; (A) Fix nametable attributes at $23DA..$23DD so the entire "N PLAYERS" banner
	;     ($218A, row 12 cols 10..21) uses crisp white palette 2 (matching PLEASE SELECT)
	;     while keeping P1..P4 indicator rows (rows 14-15, high nibble = 0) gold!
	LDA #$23
	STA PPUBuffer_301, Y
	INY
	LDA #$DA
	STA PPUBuffer_301, Y
	INY
	LDA #$04
	STA PPUBuffer_301, Y
	INY
	LDA #$08 ; cols 8-9 gold, cols 10-11 white (top); bottom gold
	STA PPUBuffer_301, Y
	INY
	LDA #$0A ; cols 12-15 white (top); bottom gold
	STA PPUBuffer_301, Y
	INY
	LDA #$0A ; cols 16-19 white (top); bottom gold
	STA PPUBuffer_301, Y
	INY
	LDA #$02 ; cols 20-21 white, cols 22-23 gold (top); bottom gold
	STA PPUBuffer_301, Y
	INY

	; (A2) Player count string at $218A (12 tiles)
	LDA #$21
	STA PPUBuffer_301, Y
	INY
	LDA #$8A
	STA PPUBuffer_301, Y
	INY
	LDA #$0C
	STA PPUBuffer_301, Y
	INY
	; Offset = (MP_NumPlayers - 1) * 12
	LDX MP_NumPlayers
	DEX
	TXA
	ASL A
	ASL A       ; *4
	STA MP_Temp0
	ASL A       ; *8
	CLC
	ADC MP_Temp0 ; *12
	TAX
	LDA #$0C
	STA MP_Temp0
MP_CS_CopyCountStr:
	LDA MP_CS_CountStrings, X
	STA PPUBuffer_301, Y
	INY
	INX
	DEC MP_Temp0
	BNE MP_CS_CopyCountStr

	; (C) Status prompt at $230A: "PRESS START " if 2P-4P & all confirmed, else blank
	LDA #$23
	STA PPUBuffer_301, Y
	INY
	LDA #$0A
	STA PPUBuffer_301, Y
	INY
	LDA MP_NumPlayers
	CMP #$02
	BCC MP_CS_ClearPrompt
	JSR MP_CS_AreAllConfirmed
	BEQ MP_CS_ClearPrompt

	LDA #$0C
	STA PPUBuffer_301, Y
	INY
	LDX #$00
MP_CS_CopyStartText:
	LDA MP_CS_PressStartText, X
	STA PPUBuffer_301, Y
	INY
	INX
	CPX #$0C
	BCC MP_CS_CopyStartText
	BCS MP_CS_WritePalettes

MP_CS_ClearPrompt:
	LDA #$4C ; repeat $FB 12 times
	STA PPUBuffer_301, Y
	INY
	LDA #$FB
	STA PPUBuffer_301, Y
	INY

MP_CS_WritePalettes:
	; (D) Build live sprite palettes ($3F10, 16 bytes) + update portrait OAM poses:
	;     For each visual portrait (0=Mario, 1=Luigi, 2=Toad, 3=Princess):
	;       - If confirmed -> lit color palette + raised-hands pose (Sprites2)
	;       - Else if hovered by any active player -> lit color palette + standing pose (Sprites1)
	;       - Else -> dark palette ($0F,$22,$12,$01) + standing pose (Sprites1)
	LDA #$3F
	STA PPUBuffer_301, Y
	INY
	LDA #$10
	STA PPUBuffer_301, Y
	INY
	LDA #$10
	STA PPUBuffer_301, Y
	INY

	LDX #$00 ; visual index 0=Mario, 1=Luigi, 2=Toad, 3=Princess
MP_CS_PortraitLoop:
	STX MP_Temp0 ; save visual index
	LDA MP_CS_VisToChar, X
	STA MP_Temp1 ; char_id for this portrait

	; Check if confirmed
	TAX
	LDA MP_MenuCharTaken, X
	CMP #$FF
	BNE MP_CS_PortraitConfirmed

	; Not confirmed -> copy standing pose (PlayerSelect*Sprites1) to OAM
	JSR MP_CS_CopyStandingOAM

	; Check if any active player is hovering over char_id (MP_Temp1)
	LDX #$00
MP_CS_HoverScan:
	CPX MP_NumPlayers
	BCS MP_CS_PortraitDark
	LDA MP_MenuCursor, X
	CMP MP_Temp1
	BEQ MP_CS_PortraitLit
	INX
	BNE MP_CS_HoverScan

MP_CS_PortraitConfirmed:
	; Copy confirmed celebration pose (PlayerSelect*Sprites2) to OAM
	JSR MP_CS_CopyConfirmedOAM

MP_CS_PortraitLit:
	; Write lit 4-byte palette for char_id (MP_Temp1) from PlayerSelectSpritePalettes
	LDX MP_Temp1
	LDA PlayerSelectPaletteOffsets, X
	TAX
	; PlayerSelectSpritePalettes entry has 3 header bytes ($3F,$1x,$04) then 4 palette bytes
	LDA PlayerSelectSpritePalettes + 3, X
	STA PPUBuffer_301, Y
	INY
	LDA PlayerSelectSpritePalettes + 4, X
	STA PPUBuffer_301, Y
	INY
	LDA PlayerSelectSpritePalettes + 5, X
	STA PPUBuffer_301, Y
	INY
	LDA PlayerSelectSpritePalettes + 6, X
	STA PPUBuffer_301, Y
	INY
	JMP MP_CS_PortraitNext

MP_CS_PortraitDark:
	LDA #$0F
	STA PPUBuffer_301, Y
	INY
	LDA #$22
	STA PPUBuffer_301, Y
	INY
	LDA #$12
	STA PPUBuffer_301, Y
	INY
	LDA #$01
	STA PPUBuffer_301, Y
	INY

MP_CS_PortraitNext:
	LDX MP_Temp0
	INX
	CPX #$04
	BCC MP_CS_PortraitLoop

	; Terminate Phase 1 PPU buffer (44 PPU bytes total -> well inside VBlank!)
	LDA #$00
	STA PPUBuffer_301, Y
	RTS

; ----------------------------------------------------------------------------
; Phase 2 (next VBlank): Clear indicator rows & draw crisp aligned "P1".."P4"
; No leading dot ($F6)! All distinct-character players sit on ONE straight row
; ($21E0) directly centered above their portrait; only overlapping cursors on
; the same portrait stack onto $21C0 / $22C0 / $22E0. (<=72 PPU bytes -> 0 shake!)
; ----------------------------------------------------------------------------
MP_CS_UpdateVisuals_Phase2:
	LDY #$00 ; write cursor in PPUBuffer_301

	; Clear only the 2 top indicator rows ($21E8, $21C8 = 32 PPU bytes total!)
	; Keeps total Phase 2 PPU payload <= 40 bytes (<1,200 NMI cycles -> ZERO VBlank shake!)
	LDX #$00
MP_CS_ClearRowLoop:
	LDA MP_CS_RowHi, X
	STA PPUBuffer_301, Y
	INY
	LDA MP_CS_RowBaseLo, X
	ORA #$08
	STA PPUBuffer_301, Y
	INY
	LDA #$50 ; repeat $FB 16 times
	STA PPUBuffer_301, Y
	INY
	LDA #$FB
	STA PPUBuffer_301, Y
	INY
	INX
	CPX #$02
	BCC MP_CS_ClearRowLoop

	; Draw clean 2-tile "P1".."P4" for each active player slot (0 .. MP_NumPlayers-1)
	LDX #$00
MP_CS_DrawTagLoop:
	CPX MP_NumPlayers
	BCS MP_CS_Phase2Done

	; Compute stack_idx (0..3) = count of earlier players (0..X-1) on same char_id
	STX MP_Temp0 ; save player slot X
	LDA MP_MenuCursor, X
	STA MP_Temp1 ; target char_id (0..3)
	LDA #$00
	STA byte_RAM_0 ; stack_idx = 0
	DEX
	BMI MP_CS_HaveStackIdx
MP_CS_CountStackLoop:
	LDA MP_MenuCursor, X
	CMP MP_Temp1
	BNE MP_CS_CountStackNext
	INC byte_RAM_0
MP_CS_CountStackNext:
	DEX
	BPL MP_CS_CountStackLoop

MP_CS_HaveStackIdx:
	; Write PPU address: RowHi[stack_idx], RowBaseLo[stack_idx] | CharColOffset[char_id]
	LDX byte_RAM_0
	LDA MP_CS_RowHi, X
	STA PPUBuffer_301, Y
	INY
	LDA MP_CS_RowBaseLo, X
	LDX MP_Temp1
	ORA MP_CS_CharColOffset, X
	STA PPUBuffer_301, Y
	INY
	LDA #$02 ; 2 clean tiles: 'P', '1'..'4' (no leading dot!)
	STA PPUBuffer_301, Y
	INY
	LDA #$E9 ; 'P'
	STA PPUBuffer_301, Y
	INY
	LDX MP_Temp0 ; restore player slot
	LDA MP_CS_DigitTiles, X ; '1'..'4'
	STA PPUBuffer_301, Y
	INY

	INX
	JMP MP_CS_DrawTagLoop

MP_CS_Phase2Done:
	LDA #$00
	STA PPUBuffer_301, Y
	RTS

; Copy 16 bytes of standing OAM for visual index MP_Temp0 (0..3 -> offset $00/$10/$20/$30)
; Preserves Y!
MP_CS_CopyStandingOAM:
	TYA
	PHA
	LDA MP_Temp0
	ASL A
	ASL A
	ASL A
	ASL A
	TAY
	LDX #$0F
MP_CS_StandOAMLoop:
	LDA PlayerSelectMarioSprites1, Y
	STA SpriteDMAArea + $10, Y
	INY
	DEX
	BPL MP_CS_StandOAMLoop
	PLA
	TAY
	RTS

; Copy 16 bytes of confirmed OAM for visual index MP_Temp0 (0..3)
; Preserves Y!
MP_CS_CopyConfirmedOAM:
	TYA
	PHA
	LDA MP_Temp0
	ASL A
	ASL A
	ASL A
	ASL A
	TAY
	LDX #$0F
MP_CS_ConfOAMLoop:
	LDA PlayerSelectMarioSprites2, Y
	STA SpriteDMAArea + $10, Y
	INY
	DEX
	BPL MP_CS_ConfOAMLoop
	PLA
	TAY
	RTS
