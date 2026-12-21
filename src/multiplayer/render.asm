; ============================================================================
; mario-2-4p-nes — Dynamic Multi-Player OAM Sprite Renderer (PRG Bank 0-1)
; ============================================================================
; Renders 1-4 active characters simultaneously on unmodified NES hardware:
;   - 1P mode (MP_CharBankMode == 0): jumps directly to vanilla RenderPlayer
;     (100% pixel-identical to original SMB2).
;   - 2P mode: uses 16-pair large/small combo banks and switches to the
;     shared state bank for death frames.
;   - 3P/4P mode: common all-large bank $88 or ternary state bank $A0-$F0;
;     each character is large, small or dying independently.
;   - Fair per-frame OAM priority rotation (MP_RenderRotate) across the
;     low ($20..$5F) or high ($B0..$EF) body layout. Eye pixels are baked
;     into the existing head tiles, with no separate eye sprites.
;   - Dynamic per-area palette from MP_CharPalette[character_id] (0..3) so
;     Mario=Red, Luigi=Green, Peach=Pink, Toad=White/Cream with zero enemy
;     palette corruption!
; ============================================================================

; Dedicated 4-sprite body OAM offsets (strictly IN FRONT of their own eye backings!)
; Normal 75% player-first frames: Players $20-$5F, Enemies $70-$FF.
; Normal 25% enemy-first frames: Players $B0-$EF, Enemies $20-$AF.
; Fixed large boss rooms always use the low player layout.
MP_RenderBodyOAMSlots:
	.db $20, $30, $40, $50
MP_RenderBodyOAMSlots_Odd:
	.db $B0, $C0, $D0, $E0

; Genuine mirrored SMB2 Duck ($2C) tiles for 4P mode (by character_id: M, P, T, L)
; Stored in verified 100%-all-zero CHR slots ($5E in bank $86, $DF/$F1 in banks $90-$9F)
MP_Duck4PTiles:
	.db $5E, $DF, $F1, $5E

; Fast character tile base LUT for 3P/4P mode (char_id << 4)
MP_CharBase4P:
	.db $00, $10, $20, $30

; --- 3P/4P Mode (8 pairs per char, base = char_id << 4) ---
; Table indexed by anim_frame (0..10): HeadL, HeadR, BodyL, BodyR offsets from char base
; Pair offsets inside each character's 8-pair slice:
;   +$00, +$02: HeadL, HeadR
;   +$04, +$06: BodyWalk1L, BodyWalk1R
;   +$08, +$0A: BodyWalk2L, BodyWalk2R
;   +$0C, +$0E: BodyJumpCarryL, BodyJumpCarryR
MP_Tiles4P_BodyL:
	.db $04, $0C, $08, $08, $08, $08, $0C, $0C, $0C, $04, $0C
; --- 2P Mode (16 pairs per char, base = $00 for MP_2PCharA, $20 for MP_2PCharB) ---
; Pair offsets inside each character's 16-pair slice:
;   +$00,$02 HeadWalk  +$04,$06 Walk1  +$08,$0A Walk2
;   +$0C,$0E HeadCarry +$10,$12 Carry1/Jump  +$14,$16 Carry2
;   +$18,$1A ClimbTop/Bot (mirrored)  +$1C Duck (mirrored)  +$1E Death (mirrored)
MP_Tiles2P_HeadL:
	.db $00, $0C, $00, $0C, $FB, $FB, $0C, $1E, $0C, $00, $18
MP_Tiles2P_HeadR:
	.db $02, $0E, $02, $0E, $FB, $FB, $0E, $1E, $0E, $02, $18
MP_Tiles2P_BodyL:
	.db $04, $10, $08, $14, $1C, $1C, $10, $1E, $10, $04, $1A
MP_Tiles2P_BodyR:
	.db $06, $12, $0A, $16, $1C, $1C, $12, $1E, $12, $06, $1A

; ----------------------------------------------------------------------------
; MP_RenderAllPlayers (PRG Bank 0-1)
; ----------------------------------------------------------------------------
MP_RenderAllPlayers:
	LDA MP_NumPlayers
	CMP #$02
	BCS MP_RenderAll_Multi
	JMP RenderPlayer ; 1P exact vanilla renderer!

MP_RenderAll_Multi:
	LDA MP_CurrentSlot
	PHA
	JSR MP_SelectRenderBank
	; Advance OAM priority rotation modulo MP_NumPlayers (0..N-1).
	; On the enemy-first phase advance twice, so a 4-frame priority
	; period cannot permanently assign the same player the back phase.
	; Across 4*N completed frames every player leads equally in both phases.
	LDX MP_RenderRotate
	INX
	LDA byte_RAM_10
	AND #$03
	CMP #$03
	BNE MP_RenderAll_RotStep
	INX
MP_RenderAll_RotStep:
	TXA
	CMP MP_NumPlayers
	BCC MP_RenderAll_RotOk
	SBC MP_NumPlayers
MP_RenderAll_RotOk:
	TAX
	STX MP_RenderRotate

	; Select the OAM layout once for the whole frame. Fixed-size boss
	; renderers need an isolated region even when all four players are drawn.
	LDA CurrentLevel
	CMP #$05
	BNE MP_RenderAll_LayoutWart
	LDA CurrentLevelArea
	CMP #$06
	BEQ MP_RenderAll_LayoutBoss
MP_RenderAll_LayoutWart:
	LDA CurrentLevel
	CMP #$13
	BNE MP_RenderAll_LayoutNormal
	LDA CurrentLevelArea
	CMP #$05
	BEQ MP_RenderAll_LayoutBoss
MP_RenderAll_LayoutNormal:
	LDA byte_RAM_10
	AND #$03
	CMP #$03
	BEQ MP_RenderAll_LayoutHigh
MP_RenderAll_LayoutLow:
	LDA #$00
	BEQ MP_RenderAll_LayoutReady
MP_RenderAll_LayoutBoss:
	LDA #$02
	BNE MP_RenderAll_LayoutReady
MP_RenderAll_LayoutHigh:
	LDA #$01
MP_RenderAll_LayoutReady:
	STA MP_RenderLayout
	LDA #$00
	STA MP_Temp0 ; priority index i = 0..N-1

MP_RenderAll_Loop:
	LDX MP_Temp0
	CPX MP_NumPlayers
	BCC MP_RenderAll_PickSlot
	PLA
	STA MP_CurrentSlot
	RTS

MP_RenderAll_PickSlot:
	; slot = (MP_RenderRotate + i) mod MP_NumPlayers (single conditional subtract!)
	TXA
	CLC
	ADC MP_RenderRotate
	CMP MP_NumPlayers
	BCC MP_RenderAll_HaveSlot
	SBC MP_NumPlayers

MP_RenderAll_HaveSlot:
	TAX ; X = player_slot (0..3)
	STX MP_CurrentSlot

	; Only render Alive or Dying players
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BEQ MP_RenderAll_DrawSlot
	CMP #MP_Active_Dying
	BNE MP_RenderAll_Next

MP_RenderAll_DrawSlot:
	; Store assigned body OAM base offset for this priority rank (MP_Temp0)
	; Reserved heavy boss OAM and the normal alternating layout are selected
	; once above, before rendering any player.
	LDY MP_Temp0
	LDA MP_RenderLayout
	CMP #$01
	BEQ MP_RenderAll_OddOAM
MP_RenderAll_EvenOAM:
	LDA MP_RenderBodyOAMSlots, Y
	STA MP_OAMBase
	STA MP_PlayerRenderSlot, X
	BNE MP_RenderAll_CallOne
MP_RenderAll_OddOAM:
	LDA MP_RenderBodyOAMSlots_Odd, Y
	STA MP_OAMBase
	STA MP_PlayerRenderSlot, X
MP_RenderAll_CallOne:
	JSR MP_RenderOnePlayer

MP_RenderAll_Next:
	INC MP_Temp0
	JMP MP_RenderAll_Loop

; Select a size/state combination once for the entire OAM frame.
MP_StateWeight:
    .db 1,3,9,27
MP_DeathWeight:
    .db 2,6,18,54
MP_2PSmallBanks:
    .db $89,$8A,$8B,$8C,$8D,$8E
    .db $8F,$F1,$F2,$F3,$F4,$F5
    .db $F6,$F7,$F8,$F9,$FA,$FB
MP_SelectRenderBank:
    LDA MP_CharBankMode
    STA MP_RenderBankMode
    CMP #$01
    BEQ MP_SelectRender2P
    ; Common four-large case (also safe when non-dying slots are waiting).
    LDA MP_PlayerSize
    ORA MP_PlayerSize+1
    ORA MP_PlayerSize+2
    ORA MP_PlayerSize+3
    BNE MP_SelectRenderMixed
    LDA MP_PlayerActive
    AND MP_PlayerActive+1
    AND MP_PlayerActive+2
    AND MP_PlayerActive+3
    AND #$01
    BEQ MP_SelectRenderMixed
    LDA #$88
    STA SpriteCHR1
    RTS
MP_SelectRender2P:
    LDA MP_PlayerActive
    CMP #MP_Active_Dying
    BEQ MP_SelectRenderMixed
    LDA MP_PlayerActive+1
    CMP #MP_Active_Dying
    BEQ MP_SelectRenderMixed
    LDA MP_PlayerSize
    ORA MP_PlayerSize+1
    BEQ MP_SelectRender2PLarge
    ; Sort the size bits using the same character ordering as the combo bank.
    LDA MP_PlayerCharId
    CMP MP_2PCharA
    BNE MP_SelectRender2PSwap
    LDA MP_PlayerSize+1
    ASL A
    ORA MP_PlayerSize
    BNE MP_SelectRender2PMask
MP_SelectRender2PSwap:
    LDA MP_PlayerSize
    ASL A
    ORA MP_PlayerSize+1
MP_SelectRender2PMask:
    SEC
    SBC #$01
    STA MP_Temp1
    ASL A
    CLC
    ADC MP_Temp1
    ASL A
    CLC
    ADC MP_Active2PBank
    SEC
    SBC #$80
    TAY
    LDA MP_2PSmallBanks,Y
    STA SpriteCHR1
    RTS
MP_SelectRender2PLarge:
    LDA MP_Active2PBank
    STA SpriteCHR1
    RTS
MP_SelectRenderMixed:
    LDA #$02
    STA MP_RenderBankMode
    LDA #$00
    STA MP_Temp1
    LDX MP_NumPlayers
    DEX
MP_SelectStateLoop:
    LDY MP_PlayerCharId,X
    LDA MP_PlayerActive,X
    CMP #MP_Active_Dying
    BEQ MP_SelectStateDead
    LDA MP_PlayerSize,X
    BEQ MP_SelectStateNext
    LDA MP_StateWeight,Y
    BNE MP_SelectStateAdd
MP_SelectStateDead:
    LDA MP_DeathWeight,Y
MP_SelectStateAdd:
    CLC
    ADC MP_Temp1
    STA MP_Temp1
MP_SelectStateNext:
    DEX
    BPL MP_SelectStateLoop
    LDA MP_Temp1
    BEQ MP_SelectStateBig
    CLC
    ADC #$A0
    BNE MP_SelectStateStore
MP_SelectStateBig:
    LDA #$88
MP_SelectStateStore:
    STA SpriteCHR1
    RTS

; ----------------------------------------------------------------------------
; MP_RenderOnePlayer
; Input:
;   X = MP_CurrentSlot (player_slot 0..3)
;   MP_OAMBase   = assigned low or high body OAM offset
; Preserves MP_Temp0!
; ----------------------------------------------------------------------------
MP_RenderOnePlayer:
	; 0. Ultra-fast vertical offscreen early-out (M6 offscreen tolerance!):
	;    If completely offscreen vertically (ScreenYHi != 0, and not peeking at top
	;    $FF:$E0..$FF), leave OAM hidden ($F8) with 0 wrap-around & save ~120 cycles!
	LDA MP_PlayerScreenYHi, X
	BEQ MP_R1_VertVis
	CMP #$FF
	BNE MP_R1_VertOffscreen
	LDA MP_PlayerScreenYLo, X
	CMP #$E0
	BCS MP_R1_VertVis
MP_R1_VertOffscreen:
	; Explicitly hide body OAM bytes ($F8) even during PlayerLock frames!
	LDA #$F8
	LDY MP_OAMBase
	STA SpriteDMAArea + $00, Y
	STA SpriteDMAArea + $04, Y
	STA SpriteDMAArea + $08, Y
	STA SpriteDMAArea + $0C, Y
	RTS
MP_R1_VertVis:
	; Cache hot per-slot character_id (MP_Temp1) & anim_frame (byte_RAM_4) in ZP once!
	LDA MP_PlayerCharId, X
	STA MP_Temp1
	LDA MP_PlayerAnimFrame, X
	STA byte_RAM_4
    ; Alive slots use their cached animation. Dying slots always use
    ; the dedicated death pose and the same horizontal clip path.
    LDA MP_PlayerActive,X
    CMP #MP_Active_Alive
    BNE MP_R1_DyingPose
    LDA byte_RAM_4
    CMP #SpriteAnimation_Dead
    BNE MP_R1_CheckBlink
    LDA #SpriteAnimation_Standing
    STA byte_RAM_4
    BNE MP_R1_CheckBlink
MP_R1_DyingPose:
    LDA #SpriteAnimation_Dead
    STA byte_RAM_4
	LDA IsHorizontalLevel
	BEQ MP_R1_CheckBlink
	LDA MP_PlayerXLo, X
	SEC
	SBC ScreenBoundaryLeftLo
	LDA MP_PlayerXHi, X
	SBC ScreenBoundaryLeftHi
	BEQ MP_R1_CheckBlink
	RTS ; Offscreen horizontally -> skip drawing so sprites never wrap!

MP_R1_CheckBlink:
    LDA MP_PlayerStarTimer,X
    BNE MP_R1_StarPal
    LDA MP_PlayerState,X
    CMP #PlayerState_ChangingSize
    BNE MP_R1_NormalPal

MP_R1_StarPal:
	; Rainbow palette cycle during Star invincibility / size change
	LDA byte_RAM_10
	LDY MP_PlayerStarTimer, X
	CPY #$18
	BCS MP_R1_StarFast
	LSR A
	LSR A
MP_R1_StarFast:
	AND #$03
	STA byte_RAM_2 ; final palette (0..3)
	JMP MP_R1_CheckCrouchFlash

MP_R1_NormalPal:
	; Lookup assigned area palette for cached character_id
	LDY MP_Temp1
	LDA MP_CharPalette, Y
	STA byte_RAM_2

MP_R1_CheckCrouchFlash:
	; Flash palette bit when crouch-jump is fully charged ($3C)
	LDA MP_PlayerCrouchTimer, X
	CMP #$3C
    BCS MP_R1_CrouchFlash
    LDA MP_PlayerAttributes,X
    ORA MP_PlayerQuicksand,X
    BEQ MP_R1_AfterAttrib
    BNE MP_R1_BuildAttrib
MP_R1_CrouchFlash:
	LDA byte_RAM_10
	AND #$02
	EOR byte_RAM_2
	AND #$03
	STA byte_RAM_2

MP_R1_BuildAttrib:
	; Merge base attributes (e.g. behind-BG in jars/quicksand) with palette
	LDA MP_PlayerAttributes, X
	AND #%00100000 ; Flips derive only from the selected pose
	ORA byte_RAM_2
	LDY MP_PlayerQuicksand, X
	BEQ MP_R1_NoQuickBG
	ORA #ObjAttrib_BehindBackground
MP_R1_NoQuickBG:
	STA byte_RAM_2 ; byte_RAM_2 = unflipped OAM attribute byte
MP_R1_AfterAttrib:

	; 3. Compute Y positions (byte_RAM_0 = topY, byte_RAM_1 = topYHi)
    LDA MP_PlayerScreenYLo, X
    STA byte_RAM_0
    LDA MP_PlayerScreenYHi, X
    STA byte_RAM_1
    ; Small source banks have eight transparent bottom rows; lower the
    ; complete pose by eight pixels, exactly as the solo renderer does.
    LDA byte_RAM_4
    CMP #SpriteAnimation_Dead
    BEQ MP_R1_AfterBob
    CMP #SpriteAnimation_Ducking
    BEQ MP_R1_AfterBob
    CMP #SpriteAnimation_5
    BEQ MP_R1_AfterBob
    LDA MP_PlayerSize,X
    BEQ MP_R1_BigAlign
    LDA byte_RAM_0
    CLC
    ADC #$08
    STA byte_RAM_0
    BCC MP_R1_AfterBob
    INC byte_RAM_1
    JMP MP_R1_AfterBob
MP_R1_BigAlign:
MP_R1_AfterBob:

	; 4. Write X positions into body OAM block (Y = MP_OAMBase)
	LDY MP_OAMBase
	LDA MP_PlayerScreenX, X
	STA SpriteDMAArea + $03, Y ; Top-Left X
	STA SpriteDMAArea + $0B, Y ; Bot-Left X
	CLC
	ADC #$08
	STA SpriteDMAArea + $07, Y ; Top-Right X
	STA SpriteDMAArea + $0F, Y ; Bot-Right X

	; 5. Write Y positions (clipped if YHi != 0)
	LDA byte_RAM_4 ; cached anim_frame
	CMP #SpriteAnimation_Ducking
	BEQ MP_R1_CheckDuck4P
	CMP #SpriteAnimation_5
	BNE MP_R1_NormalY
MP_R1_CheckDuck4P:
	LDA MP_RenderBankMode
	CMP #$02
	BNE MP_R1_NormalY
	; Genuine mirrored SMB2 Duck ($2C) at BotY = topY + $10 (flush on floor, full crouched body!)
	LDA byte_RAM_0
	CLC
	ADC #$10
	STA byte_RAM_6
	LDA byte_RAM_1
	ADC #$00
	BNE MP_R1_Duck4PClipped
	LDA byte_RAM_6
	STA SpriteDMAArea + $08, Y
	STA SpriteDMAArea + $0C, Y
	JMP MP_R1_Duck4PWriteTiles
MP_R1_Duck4PClipped:
	JMP MP_R1_VertOffscreen

MP_R1_NormalY:
	LDA byte_RAM_1
	BNE MP_R1_SkipTopY
	LDA byte_RAM_0
	STA SpriteDMAArea + $00, Y ; Top-Left Y
	STA SpriteDMAArea + $04, Y ; Top-Right Y
MP_R1_SkipTopY:
	LDA byte_RAM_0
	CLC
	ADC #$10
	STA byte_RAM_6 ; save BotY temporarily
	LDA byte_RAM_1
	ADC #$00
	BNE MP_R1_AfterY
	LDA byte_RAM_6
	STA SpriteDMAArea + $08, Y ; Bot-Left Y
	STA SpriteDMAArea + $0C, Y ; Bot-Right Y
MP_R1_AfterY:

	; 6. Compute H-flip bit from PlayerDirection (0=left -> $00, 1=right -> $40)
	LDA MP_PlayerDirection, X
	LSR A
	ROR A
	ROR A ; bit 6 = direction ($00 or $40)
	STA byte_RAM_3 ; H-flip mask

	; All 4 characters now have solid eye whites baked directly into their MP CHR head tiles
	; (Mario, Princess, Luigi baked; Toad has zero white eye pixels) -> zero separate eye OAM
	; sprites needed! 4 players = exactly 8 sprites wide (zero player-on-player scanline drop!)
	; 7. Select body/head tiles based on MP_CharBankMode (1=2P, 2=3P/4P)
MP_R1_BodyTiles:
	LDY MP_OAMBase

	; Compute effective animation index (0..10), folding HoldingItem into Walk/Stand/Duck
	LDA byte_RAM_4
	CMP #$06
	BCS MP_R1_ClampAnimIdx
	ORA MP_PlayerHoldingItem, X
MP_R1_ClampAnimIdx:
	CMP #$0B
	BCC MP_R1_HaveAnimIdx
	LDA #$02 ; defensive fallback to Standing if anim_frame ever exceeds 10
MP_R1_HaveAnimIdx:
	STA byte_RAM_4 ; effective anim index (0..10)

	; Determine character base tile offset in byte_RAM_5
	LDA MP_RenderBankMode
	CMP #$01
	BNE MP_R1_Tiles4P
	JMP MP_R1_Tiles2P
MP_R1_Tiles4P:

	; --- 3P/4P Mode (bank $88: base = MP_CharBase4P[char_id]) ---
	LDX MP_Temp1
	LDA MP_CharBase4P, X
	STA byte_RAM_5 ; char base ($00, $10, $20, $30)

    LDX byte_RAM_4
    CPX #SpriteAnimation_Dead
    BEQ MP_R1_4PDeath
    LDA byte_RAM_2
    ORA byte_RAM_3
	STA SpriteDMAArea + $02, Y
	STA SpriteDMAArea + $06, Y
	STA SpriteDMAArea + $0A, Y
	STA SpriteDMAArea + $0E, Y

	; HeadL = base, HeadR = base|$02, BodyL = base|Tiles4P_BodyL, BodyR = BodyL|$02
	LDA MP_Tiles4P_BodyL, X
	ORA byte_RAM_5

	; Authentic Princess floating skirt ($B4/$B6 in CommonEnemies2!) when jumping!
	CPX #SpriteAnimation_Jumping
	BNE MP_R1_4PCommitDirect
	LDX MP_Temp1
	CPX #Character_Princess
	BNE MP_R1_4PCommitDirect
	LDX MP_CurrentSlot
	LDY MP_PlayerSize,X
	BNE MP_R1_4PSmallSkirt
	LDA #$B4
MP_R1_4PSmallSkirt:
	LDY MP_OAMBase

MP_R1_4PCommitDirect:
    ; Ordinary directional poses use their actual selected source bank.
MP_R1_4PUpright:
	; A = BodyL, A|$02 = BodyR, byte_RAM_5 = HeadL, byte_RAM_5|$02 = HeadR!
	BIT byte_RAM_3
	BVS MP_R1_4PCommitRight
	STA SpriteDMAArea + $09, Y
	ORA #$02
	STA SpriteDMAArea + $0D, Y
	LDA byte_RAM_5
	STA SpriteDMAArea + $01, Y
	ORA #$02
	STA SpriteDMAArea + $05, Y
	RTS
MP_R1_4PCommitRight:
	STA SpriteDMAArea + $0D, Y
	ORA #$02
	STA SpriteDMAArea + $09, Y
	LDA byte_RAM_5
	STA SpriteDMAArea + $05, Y
	ORA #$02
	STA SpriteDMAArea + $01, Y
	RTS

MP_R1_4PDeath:
    ; Death source is already the correct pose. Mirror left/right only.
    LDA byte_RAM_2
    AND #$23
    STA SpriteDMAArea+$02,Y
    STA SpriteDMAArea+$0A,Y
    ORA #$40
    STA SpriteDMAArea+$06,Y
    STA SpriteDMAArea+$0E,Y
    LDA byte_RAM_5
    STA SpriteDMAArea+$01,Y
    STA SpriteDMAArea+$05,Y
    ORA #$02
    STA SpriteDMAArea+$09,Y
    STA SpriteDMAArea+$0D,Y
    RTS

	; Genuine mirrored SMB2 Duck ($2C) in 4P mode: hide top, mirror Duck tile L/R
MP_R1_Duck4PWriteTiles:
	LDA #$F8
	LDY MP_OAMBase
	STA SpriteDMAArea + $00, Y
	STA SpriteDMAArea + $04, Y
	; Left half unflipped, right half H-flipped (exact vanilla Duck symmetry!)
	LDA byte_RAM_2
	STA SpriteDMAArea + $0A, Y
	ORA #$40
	STA SpriteDMAArea + $0E, Y
	LDX MP_Temp1 ; cached char_id (0..3)
	LDA MP_Duck4PTiles, X
	STA SpriteDMAArea + $09, Y
	STA SpriteDMAArea + $0D, Y
	LDX MP_CurrentSlot
	RTS

	; --- 2P Mode (banks $80-$85: base = $00 for MP_2PCharA, $20 for MP_2PCharB) ---
MP_R1_Tiles2P:
	LDA #$00
	LDY MP_PlayerCharId, X
	CPY MP_2PCharA
	BEQ MP_R1_2PBaseOk
	LDA #$20
MP_R1_2PBaseOk:
	STA byte_RAM_5

	LDY MP_OAMBase
	LDX byte_RAM_4

	; Mirrored symmetric poses in 2P: Duck(4/5), Climb(10). Dying slots use the state bank.
	CPX #SpriteAnimation_Ducking
	BEQ MP_R1_2PMirrored
	CPX #SpriteAnimation_5
	BEQ MP_R1_2PMirrored
	CPX #SpriteAnimation_Dead
	BEQ MP_R1_2PMirrored
	CPX #SpriteAnimation_Climbing
	BEQ MP_R1_2PMirrored

	; Standard directional 2P pose
	LDA byte_RAM_2
	ORA byte_RAM_3
	STA SpriteDMAArea + $02, Y
	STA SpriteDMAArea + $06, Y
	STA SpriteDMAArea + $0A, Y
	STA SpriteDMAArea + $0E, Y

	LDA MP_Tiles2P_HeadL, X
	CLC
	ADC byte_RAM_5
	STA byte_RAM_6
	LDA MP_Tiles2P_HeadR, X
	CLC
	ADC byte_RAM_5
	STA byte_RAM_7
	LDA MP_Tiles2P_BodyL, X
	CLC
	ADC byte_RAM_5
	STA byte_RAM_8
	LDA MP_Tiles2P_BodyR, X
	CLC
	ADC byte_RAM_5
	STA byte_RAM_9

	; Authentic Princess floating skirt ($B4/$B6)
	LDX MP_CurrentSlot
	LDA MP_PlayerCharId, X
	CMP #Character_Princess
	BNE MP_R1_Commit4Tiles
	LDA MP_PlayerSize,X
	BNE MP_R1_Commit4Tiles
	LDA MP_PlayerAnimFrame, X
	CMP #SpriteAnimation_Jumping
	BNE MP_R1_Commit4Tiles
	LDA #$B4
	STA byte_RAM_8
	LDA #$B6
	STA byte_RAM_9
	JMP MP_R1_Commit4Tiles

MP_R1_2PMirrored:
	; Left half unflipped, right half H-flipped for symmetric poses.
	LDA byte_RAM_2
	STA SpriteDMAArea + $02, Y
	STA SpriteDMAArea + $0A, Y
	ORA #$40
	STA SpriteDMAArea + $06, Y
	STA SpriteDMAArea + $0E, Y

	LDA MP_Tiles2P_HeadL, X
	CMP #$FB
	BEQ MP_R1_2PHideTop
	CLC
	ADC byte_RAM_5
	STA SpriteDMAArea + $01, Y
	STA SpriteDMAArea + $05, Y
	JMP MP_R1_2PMirBot
MP_R1_2PHideTop:
	LDA #$F8
	STA SpriteDMAArea + $00, Y
	STA SpriteDMAArea + $04, Y
MP_R1_2PMirBot:
	LDA MP_Tiles2P_BodyL, X
	CLC
	ADC byte_RAM_5
	STA SpriteDMAArea + $09, Y
	STA SpriteDMAArea + $0D, Y
	LDX MP_CurrentSlot
	RTS

MP_R1_Commit4Tiles:
	LDX MP_CurrentSlot
MP_R1_CommitUpright:
	LDA MP_PlayerDirection, X
	BNE MP_R1_CommitRight
	; Facing left: TL=HeadL, TR=HeadR, BL=BodyL, BR=BodyR
	LDA byte_RAM_6
	STA SpriteDMAArea + $01, Y
	LDA byte_RAM_7
	STA SpriteDMAArea + $05, Y
	LDA byte_RAM_8
	STA SpriteDMAArea + $09, Y
	LDA byte_RAM_9
	STA SpriteDMAArea + $0D, Y
	RTS

MP_R1_CommitRight:
	; Facing right (H-flipped): swap Left & Right tiles
	LDA byte_RAM_7
	STA SpriteDMAArea + $01, Y
	LDA byte_RAM_6
	STA SpriteDMAArea + $05, Y
	LDA byte_RAM_9
	STA SpriteDMAArea + $09, Y
	LDA byte_RAM_8
	STA SpriteDMAArea + $0D, Y
	RTS
