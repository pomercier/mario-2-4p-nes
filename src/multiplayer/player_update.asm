; ============================================================================
; mario-2-4p-nes — Resident 4-Player Update & SoA Context Engine (PRG Bank 0-1)
; ============================================================================
; Executes in PRG Bank 0-1 alongside HandlePlayerState so ALL 1-4 players
; update in a single PRG bank window with ZERO extra PRG bank switches!
;
; Architecture:
;   - 1P mode (MP_NumPlayers == 1): zero-overhead fast path executes vanilla
;     HandlePlayerState directly in place (100% cycle/physics parity).
;   - 2P-4P mode: iterates player_slot 0..MP_NumPlayers-1, binds compact SoA
;     state + cached character physics stats + independent controller_id,
;     runs genuine SMB2 HandlePlayerState, updates per-slot screen position,
;     and saves back to SoA.
; ============================================================================

; ----------------------------------------------------------------------------
; MP_InitAreaPlayers (Bank 0-1 thin wrapper around Bank A-B MP_InitAreaPlayers_Cold)
; ----------------------------------------------------------------------------
MP_InitAreaPlayers:
	JSR MP_InitAreaPlayers_Cold
	LDA MP_NumPlayers
	CMP #$02
	BCS MP_InitArea_BindLeader
	LDX #$00
	JMP MP_SavePlayerContext
MP_InitArea_BindLeader:
	LDX MP_CameraLeaderSlot
	JMP MP_LoadPlayerContext

; ----------------------------------------------------------------------------
; MP_FastTileLookup_Bank0
; 100% behavior-identical inlined replacement for sub_BANK0_924F + sub_BANK0_92C1
; + sub_BANK0_92AA + SetTileOffsetAndAreaPageAddr_Bank1 + SetAreaPageAddr_Bank1.
; Eliminates 4 nested JSR/RTS layers and separates vertical/horizontal paths
; to save ~105 CPU cycles per call (~2,500+ cycles/frame in 4P mode!).
; ----------------------------------------------------------------------------
MP_Mul16_0_9:
	.db $00, $10, $20, $30, $40, $50, $60, $70, $80, $90

; Direction solidness bitmasks matching JumpthroughTileCollisionTable (Y=1 -> $02, Y=2 -> $04)
MP_DirSolidMask:
	.db $04, $04, $02, $02, $04, $04, $04, $04

; (MP_TileFlags 256-byte LUT lives in WRAM $7D00-$7DFF, copied once at boot from Bank A-B!)

MP_FastTileLookup_Bank0:
	; All 4 Bank 0 callers pass X == 0 (Player); use direct 3-cycle ZP reads & restore X=0!
	LDA VerticalTileCollisionHitboxX, Y
	BPL MP_924F_XPos
	CLC
	ADC PlayerXLo
	STA byte_RAM_5
	LDA PlayerXHi
	ADC #$FF
	JMP MP_924F_XHiDone
MP_924F_XPos:
	CLC
	ADC PlayerXLo
	STA byte_RAM_5
	LDA PlayerXHi
	ADC #$00
MP_924F_XHiDone:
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
	BPL MP_924F_YPos
	CLC
	ADC PlayerYLo
	TAY
	LDA PlayerYHi
	ADC #$FF
	JMP MP_924F_YHiDone
MP_924F_YPos:
	CLC
	ADC PlayerYLo
	TAY
	LDA PlayerYHi
	ADC #$00
MP_924F_YHiDone:
	STA byte_RAM_4
	BMI MP_924F_OutOfBounds
	TAX
	TYA
	AND #$F0
	STA byte_RAM_6

	LDY IsHorizontalLevel
	BEQ MP_924F_Vert

	; Horizontal fast-path (straight fallthrough, zero branch taken!)
	; A already holds byte_RAM_6; X holds YHi (must be 0!)
	CPX #$00
	BNE MP_924F_OutOfBounds
	CMP #$F0
	BCS MP_924F_OutOfBounds
	STA byte_RAM_E6
	LDX byte_RAM_2
	CPX #$0B
	BCS MP_924F_OutOfBounds
	STX byte_RAM_E8
	ORA byte_RAM_E5 ; low nibble of A is 0, high nibble of byte_RAM_E5 is 0!
	STA byte_RAM_E7
	TAY
	LDA DecodedLevelPageStartLo_Bank1, X
	STA byte_RAM_1
	LDA DecodedLevelPageStartHi_Bank1, X
	STA byte_RAM_2
	LDA (byte_RAM_1), Y
	STA byte_RAM_0
	LDX #$00
	RTS

MP_924F_Vert:
	; Vertical level: byte_RAM_2 = byte_RAM_3 = 0, page = wrapped YHi (< $0A)
	STY byte_RAM_2 ; Y == 0 here!
	STY byte_RAM_3
	CPX #$0A
	BCS MP_924F_OutOfBounds
	CLC
	ADC MP_Mul16_0_9, X
	BCS MP_924F_VWrap
	CMP #$F0
	BCC MP_924F_VNoWrap
MP_924F_VWrap:
	CLC
	ADC #$10
	INX
	CPX #$0A
	BCS MP_924F_OutOfBounds
MP_924F_VNoWrap:
	STA byte_RAM_E6
	STX byte_RAM_E8
	ORA byte_RAM_E5
	STA byte_RAM_E7
	TAY
	LDA DecodedLevelPageStartLo_Bank1, X
	STA byte_RAM_1
	LDA DecodedLevelPageStartHi_Bank1, X
	STA byte_RAM_2
	LDA (byte_RAM_1), Y
	STA byte_RAM_0
	LDX #$00
	RTS

MP_924F_OutOfBounds:
	LDA #$00
	STA byte_RAM_0
	LDX #$00
	RTS

; ----------------------------------------------------------------------------
; MP_FastTileLookup_Player
; Ultra-lean tile probe dedicated to CheckPlayerTileCollision (16 calls/frame!).
; Input:  Y = hitbox index (byte_RAM_8)
; Output: Y = A = byte_RAM_0 = tile ID (0 if out-of-bounds). Skips 7 dead ZP
;         stores and trampoline JMP -> saves ~30 cyc/call (~480 cyc/frame!).
; ----------------------------------------------------------------------------
MP_FastTileLookup_Player:
	LDA IsHorizontalLevel
	BEQ MP_FTP_VertFallback

	; Horizontal fast-path: compute X tile col (0..15) + page (XHi)
	LDA VerticalTileCollisionHitboxX, Y
	BPL MP_FTP_XPos
	CLC
	ADC PlayerXLo
	STA MP_Temp0
	LDA PlayerXHi
	ADC #$FF
	JMP MP_FTP_XDone
MP_FTP_XPos:
	CLC
	ADC PlayerXLo
	STA MP_Temp0
	LDA PlayerXHi
	ADC #$00
MP_FTP_XDone:
	CMP #$0B
	BCS MP_FTP_OOB
	TAX ; X = horizontal page (0..10)
	LDA MP_Temp0
	LSR A
	LSR A
	LSR A
	LSR A
	STA MP_Temp0 ; low nibble = col (0..15)

	; Compute Y tile row (must have YHi == 0 and row < $F0)
	LDA VerticalTileCollisionHitboxY, Y
	BPL MP_FTP_YPos
	CLC
	ADC PlayerYLo
	TAY
	LDA PlayerYHi
	ADC #$FF
	BNE MP_FTP_OOB
	BEQ MP_FTP_YOk
MP_FTP_YPos:
	CLC
	ADC PlayerYLo
	TAY
	LDA PlayerYHi
	ADC #$00
	BNE MP_FTP_OOB
MP_FTP_YOk:
	TYA
	AND #$F0
	CMP #$F0
	BCS MP_FTP_OOB
	ORA MP_Temp0
	TAY ; Y = tile offset (row*16 | col)
	LDA DecodedLevelPageStartLo_Bank1, X
	STA byte_RAM_1
	LDA DecodedLevelPageStartHi_Bank1, X
	STA byte_RAM_2
	LDA (byte_RAM_1), Y
	STA byte_RAM_0
	TAY
	RTS

MP_FTP_OOB:
	LDY #$00
	STY byte_RAM_0
	RTS

MP_FTP_VertFallback:
	JSR MP_FastTileLookup_Bank0
	LDY byte_RAM_0
	RTS

; ----------------------------------------------------------------------------
; MP_EnsureCharacterStats
; Synchronizes CharacterStatsRAM ($0546-$055C) for CurrentCharacter lazily:
;   - Always copies the 5 character-dependent hot physics bytes; common speeds are set once per frame
;   - Copies 7 JumpHeight bytes ONLY on A-button press (bit 7 of Player1JoypadPress)
;   - Copies 3 Quicksand bytes ONLY when QuicksandDepth != 0
;   - Copies 6 PickupSpeedAnimation bytes ONLY when PlayerState == Lifting
; 100% physics-identical to loading all 23 bytes, ~75 cycles faster per player!
; ----------------------------------------------------------------------------
MP_EnsureCharacterStats:
	LDY CurrentCharacter
	LDX MP_StatOffsets, Y

	; Character-dependent hot bytes: Float(+13), Gravity(+14,+15), CarrySpeed(+18,+21)
	LDA MP_AllCharStats + 13, X
	STA CharacterStatsRAM + 13
	LDA MP_AllCharStats + 14, X
	STA CharacterStatsRAM + 14
	LDA MP_AllCharStats + 15, X
	STA CharacterStatsRAM + 15
	LDA MP_AllCharStats + 18, X
	STA CharacterStatsRAM + 18
	LDA MP_AllCharStats + 21, X
	STA CharacterStatsRAM + 21

	; Jump heights (+6..+12) only read by PlayerStartJump when A is pressed!
	BIT Player1JoypadPress
	BPL MP_EnsureStats_CheckQuick
	LDA MP_AllCharStats + 6, X
	STA CharacterStatsRAM + 6
	LDA MP_AllCharStats + 7, X
	STA CharacterStatsRAM + 7
	LDA MP_AllCharStats + 8, X
	STA CharacterStatsRAM + 8
	LDA MP_AllCharStats + 9, X
	STA CharacterStatsRAM + 9
	LDA MP_AllCharStats + 10, X
	STA CharacterStatsRAM + 10
	LDA MP_AllCharStats + 11, X
	STA CharacterStatsRAM + 11
	LDA MP_AllCharStats + 12, X
	STA CharacterStatsRAM + 12

MP_EnsureStats_CheckQuick:
	LDA QuicksandDepth
	BEQ MP_EnsureStats_CheckLift
	LDA MP_AllCharStats + 16, X
	STA CharacterStatsRAM + 16
	LDA MP_AllCharStats + 19, X
	STA CharacterStatsRAM + 19
	LDA MP_AllCharStats + 22, X
	STA CharacterStatsRAM + 22

MP_EnsureStats_CheckLift:
	LDA PlayerState
	CMP #PlayerState_Lifting
	BNE MP_EnsureStats_Done
	LDA MP_AllCharStats + 0, X
	STA CharacterStatsRAM + 0
	LDA MP_AllCharStats + 1, X
	STA CharacterStatsRAM + 1
	LDA MP_AllCharStats + 2, X
	STA CharacterStatsRAM + 2
	LDA MP_AllCharStats + 3, X
	STA CharacterStatsRAM + 3
	LDA MP_AllCharStats + 4, X
	STA CharacterStatsRAM + 4
	LDA MP_AllCharStats + 5, X
	STA CharacterStatsRAM + 5

MP_EnsureStats_Done:
	RTS

; ----------------------------------------------------------------------------
; MP_LoadPlayerContext
; Input: X = player_slot (0..3)
; Compact unrolled load of ONLY the fields actually used by HandlePlayerState.
; Preserves X!
; ----------------------------------------------------------------------------
MP_LoadPlayerContext:
	LDA MP_PlayerCharId, X
	STA CurrentCharacter
	LDA MP_PlayerXHi, X
	STA PlayerXHi
	LDA MP_PlayerYHi, X
	STA PlayerYHi
	LDA MP_PlayerXLo, X
	STA PlayerXLo
	LDA MP_PlayerYLo, X
	STA PlayerYLo
	LDA MP_PlayerXSub, X
	STA PlayerXSubpixel
	LDA MP_PlayerYSub, X
	STA PlayerYSubpixel
	LDA MP_PlayerXVel, X
	STA PlayerXVelocity
	LDA MP_PlayerYVel, X
	STA PlayerYVelocity
	LDA MP_PlayerXAcc, X
	STA PlayerXAcceleration
	LDA MP_PlayerYAcc, X
	STA PlayerYAcceleration
	LDA MP_PlayerState, X
	STA PlayerState
	LDA MP_PlayerCollision, X
	STA PlayerCollision
	LDA MP_PlayerMoveDir, X
	STA PlayerMovementDirection
	LDA MP_PlayerStateTimer, X
	STA PlayerStateTimer
	LDA MP_PlayerWalkCounter, X
	STA PlayerWalkFrameCounter
	LDA MP_PlayerDamageInvuln, X
	STA DamageInvulnTime
	LDA MP_PlayerInAir, X
	STA PlayerInAir
	LDA MP_PlayerDucking, X
	STA PlayerDucking
	LDA MP_PlayerWalkFrame, X
	STA PlayerWalkFrame
	LDA MP_PlayerHoldingItem, X
	STA HoldingItem
	LDA MP_PlayerDirection, X
	STA PlayerDirection
	LDA MP_PlayerAnimFrame, X
	STA PlayerAnimationFrame
	LDA MP_PlayerCarriedIdx, X
	STA ObjectBeingCarriedIndex
	LDA MP_PlayerRidingCarpet, X
	STA PlayerRidingCarpet
	LDA MP_PlayerHealth, X
	STA PlayerHealth
	LDA MP_PlayerFloatTimer, X
	STA JumpFloatTimer
	LDA MP_PlayerCrouchTimer, X
	STA CrouchJumpTimer
	LDA MP_PlayerQuicksand, X
	STA QuicksandDepth
	BEQ MP_LoadCtx_SkipQuick4EB
	LDA MP_PlayerQuicksand4EB, X
	STA byte_RAM_4EB
MP_LoadCtx_SkipQuick4EB:
	LDA MP_PlayerStarTimer, X
	STA StarInvincibilityTimer
	LDA MP_PlayerSize, X
	STA PlayerCurrentSize
	; ScreenYHi/Lo are only read in special states (Dying/ClimbingAreaTransition/etc.)
	LDA PlayerState
	CMP #$03
	BCC MP_LoadCtx_Done
	LDA MP_PlayerScreenYHi, X
	STA PlayerScreenYHi
	LDA MP_PlayerScreenYLo, X
	STA PlayerScreenYLo
MP_LoadCtx_Done:
	RTS

; ----------------------------------------------------------------------------
; MP_SavePlayerContext
; Input: X = player_slot (0..3)
; Compact unrolled commit back into resident SoA. Preserves X!
; ----------------------------------------------------------------------------
MP_SavePlayerContext:
	LDA PlayerXHi
	STA MP_PlayerXHi, X
	LDA PlayerYHi
	STA MP_PlayerYHi, X
	LDA PlayerXLo
	STA MP_PlayerXLo, X
	LDA PlayerYLo
	STA MP_PlayerYLo, X
	LDA PlayerXSubpixel
	STA MP_PlayerXSub, X
	LDA PlayerYSubpixel
	STA MP_PlayerYSub, X
	LDA PlayerXVelocity
	STA MP_PlayerXVel, X
	LDA PlayerYVelocity
	STA MP_PlayerYVel, X
	LDA PlayerXAcceleration
	STA MP_PlayerXAcc, X
	LDA PlayerYAcceleration
	STA MP_PlayerYAcc, X
	LDA PlayerCollision
	STA MP_PlayerCollision, X
	LDA PlayerMovementDirection
	STA MP_PlayerMoveDir, X
	LDA PlayerStateTimer
	STA MP_PlayerStateTimer, X
	LDA PlayerWalkFrameCounter
	STA MP_PlayerWalkCounter, X
	LDA DamageInvulnTime
	STA MP_PlayerDamageInvuln, X
	LDA PlayerInAir
	STA MP_PlayerInAir, X
	LDA PlayerDucking
	STA MP_PlayerDucking, X
	LDA PlayerWalkFrame
	STA MP_PlayerWalkFrame, X
	LDA HoldingItem
	STA MP_PlayerHoldingItem, X
	LDA PlayerDirection
	STA MP_PlayerDirection, X
	LDA PlayerAnimationFrame
	STA MP_PlayerAnimFrame, X
	LDA ObjectBeingCarriedIndex
	STA MP_PlayerCarriedIdx, X
	; Sync MP_PlayerCarryKind strictly with HoldingItem & MP_PlayerCarriedSlot
	LDA MP_PlayerCarriedSlot, X
	BPL MP_SaveCtx_KindPlayer
	LDA HoldingItem
	BEQ MP_SaveCtx_KindStore
	LDA #MP_CarryKind_Object
	BNE MP_SaveCtx_KindStore
MP_SaveCtx_KindPlayer:
	LDA #MP_CarryKind_Player
MP_SaveCtx_KindStore:
	STA MP_PlayerCarryKind, X
	LDA PlayerHealth
	STA MP_PlayerHealth, X
	LDA JumpFloatTimer
	STA MP_PlayerFloatTimer, X
	LDA CrouchJumpTimer
	STA MP_PlayerCrouchTimer, X
	LDA StarInvincibilityTimer
	STA MP_PlayerStarTimer, X
	LDA QuicksandDepth
	STA MP_PlayerQuicksand, X
	BEQ MP_SaveCtx_SkipQuick4EB
	LDA byte_RAM_4EB
	STA MP_PlayerQuicksand4EB, X
MP_SaveCtx_SkipQuick4EB:
	; Always commit PlayerCurrentSize (ChangingSize clears PlayerState to 0 on its final frame!)
	LDA PlayerCurrentSize
	STA MP_PlayerSize, X
	LDA PlayerState
	STA MP_PlayerState, X
	; HandlePlayerState resets attributes before dispatch. Commit even when
	; returning to Normal, so a prior jar/door attribute never leaks.
	LDA PlayerAttributes
	STA MP_PlayerAttributes, X
MP_SaveCtx_NormalDone:
	RTS

; ----------------------------------------------------------------------------
; MP_UpdateAllPlayers (PRG Bank 0-1)
; Called once per frame from RunFrame_Horizontal / RunFrame_Vertical.
;   - 1P mode: runs original HandlePlayerState directly in place (zero swap!).
;   - 2P-4P mode: runs each active player independently with their own
;     controller_id and authentic character_id physics!
; ----------------------------------------------------------------------------
MP_UpdateAllPlayers:
	LDA MP_NumPlayers
	CMP #$02
	BCS MP_UpdateAll_Multi

	; --- 1-Player Zero-Overhead Fast Path ---
	LDA MusicPlaying2
	CMP #Music2_BossClearFanfare
	BEQ MP_UpdateAll_1PDone
	LDA PlayerLock
	BNE MP_UpdateAll_1PDone
	JMP HandlePlayerState
MP_UpdateAll_1PDone:
	RTS

MP_UpdateAll_Multi:
	; If global world-scroll PlayerLock or BossClearFanfare is active, freeze ALL players
	; cleanly (exact vanilla vertical-scroll pan behavior — also saves ~4000 cycles/frame!)
	LDA MusicPlaying2
	CMP #Music2_BossClearFanfare
	BEQ MP_UpdateAll_LockedExit
	LDA PlayerLock
	BEQ MP_UpdateAll_Unlocked
MP_UpdateAll_LockedExit:
	RTS

MP_UpdateAll_Unlocked:
	; All four supplied characters share the unladen running speeds.
	LDA MP_AllCharStats + 17
	STA CharacterStatsRAM + 17
	LDA MP_AllCharStats + 20
	STA CharacterStatsRAM + 20
	; Save P1 raw joypad registers so per-slot binding never corrupts P1 pause/menu reads
	LDA Player1JoypadPress
	STA MP_P1JoyPressSave
	LDA Player1JoypadHeld
	STA MP_P1JoyHeldSave

	; Reset per-frame living player count & advance M5B monotonic frame tick
	INC MP_FrameTick
	LDA #$00
	STA MP_LivingCount
	LDA #$FF
	STA MP_CameraLeaderSlot

	; Rotate simultaneous-action fairness bias modulo MP_NumPlayers once per frame
	LDX MP_CollisionPickBias
	INX
	CPX MP_NumPlayers
	BCC MP_UpdateAll_BiasOk
	LDX #$00
MP_UpdateAll_BiasOk:
	STX MP_CollisionPickBias

	; Save pre-Phase-1 XLo for moving head-stand support follow (M5C)
	LDA MP_PlayerXLo + 0
	STA MP_PlayerPrevXLo + 0
	LDA MP_PlayerXLo + 1
	STA MP_PlayerPrevXLo + 1
	LDA MP_PlayerXLo + 2
	STA MP_PlayerPrevXLo + 2
	LDA MP_PlayerXLo + 3
	STA MP_PlayerPrevXLo + 3

	LDX #$00
MP_UpdateAll_Loop:
	CPX MP_NumPlayers
	BCC MP_UpdateAll_SlotCheck
	JMP MP_UpdateAll_LoopEnd

MP_UpdateAll_SlotCheck:
	STX MP_CurrentSlot
	LDA MP_PlayerActive, X
	CMP #MP_Active_Off
	BNE MP_UpdateAll_NotOff
	JMP MP_UpdateAll_Next
MP_UpdateAll_NotOff:
	CMP #MP_Active_Out
	BNE MP_UpdateAll_NotOut
	JMP MP_UpdateAll_Next
MP_UpdateAll_NotOut:
	CMP #MP_Active_Respawn
	BNE MP_UpdateAll_ActiveSlot

	; Handle respawn countdown timer
	JSR MP_TickPlayerRespawn
	JMP MP_UpdateAll_Next

MP_UpdateAll_ActiveSlot:
	; Tick down M5B recapture cooldown & thrown-player projectile timer
	LDA MP_PlayerRecapCooldown, X
	BEQ MP_Upd_NoRecapCD
	DEC MP_PlayerRecapCooldown, X
MP_Upd_NoRecapCD:
	LDA MP_PlayerThrownTimer, X
	BEQ MP_Upd_CheckCarriedFast
	DEC MP_PlayerThrownTimer, X
	; Clear thrown projectile status if player landed on ground or hit a side wall
	LDA MP_PlayerCollision, X
	AND #(CollisionFlags_Down | CollisionFlags_Left | CollisionFlags_Right)
	BEQ MP_Upd_CheckCarriedFast
	LDA #$00
	STA MP_PlayerThrownTimer, X

MP_Upd_CheckCarriedFast:
	; M5B Fast-Path: if player X is currently carried by a teammate, skip full
	; HandlePlayerState & CheckPlayerTileCollision (saves ~1,500 cycles/carried player!).
	; Position tracking, feet-kick resistance, and double-jump escape run in Phase 2!
	LDA MP_PlayerCarriedBy, X
	BMI MP_Upd_FreePlayer
	INC MP_LivingCount
	; Still tick personal damage invuln / Star timers while carried
	LDA MP_PlayerDamageInvuln, X
	BEQ MP_Upd_CarNoInv
	DEC MP_PlayerDamageInvuln, X
MP_Upd_CarNoInv:
	LDA MP_PlayerStarTimer, X
	BEQ MP_Upd_CarSkipDone
	LDA byte_RAM_10
	AND #$07
	BNE MP_Upd_CarSkipDone
	DEC MP_PlayerStarTimer, X
MP_Upd_CarSkipDone:
	JMP MP_UpdateAll_Next

MP_Upd_FreePlayer:
	; Bind this player_slot into vanilla simulation window
	JSR MP_LoadPlayerContext

	; Bind this player's independent hardware controller_id BEFORE lazy stats!
	LDY MP_PlayerCtrlId, X
	LDA MP_PadPress, Y
	STA Player1JoypadPress
	LDA MP_PadHeld, Y
	STA Player1JoypadHeld

	JSR MP_EnsureCharacterStats

	; Decrement this player's personal timers (mirrors vanilla RunFrame_Common)
	LDA PlayerStateTimer
	BEQ MP_Upd_NoStateTimer
	DEC PlayerStateTimer
MP_Upd_NoStateTimer:
	LDA DamageInvulnTime
	BEQ MP_Upd_NoInvuln
	DEC DamageInvulnTime
MP_Upd_NoInvuln:
	LDA StarInvincibilityTimer
	BEQ MP_Upd_NoStar
	LDA byte_RAM_10
	AND #$07
	BNE MP_Upd_NoStar
	DEC StarInvincibilityTimer
	LDA StarInvincibilityTimer
	CMP #$07
	BNE MP_Upd_NoStar
	LDY CurrentMusicIndex
	LDA LevelMusicIndexes, Y
	STA MusicQueue1
MP_Upd_NoStar:

	; Execute genuine SMB2 player physics, movement, jumps, float, tile collisions!
	JSR HandlePlayerState

	; Sync MP_PlayerActive if HandlePlayerState transitioned player into Dying
	LDX MP_CurrentSlot
	LDA PlayerState
	CMP #PlayerState_Dying
	BNE MP_Upd_CheckAlive
	LDA #MP_Active_Dying
	STA MP_PlayerActive, X
	JSR MP_ReleaseSlotCarryLinks_BankF
	JMP MP_Upd_AfterHandle

MP_Upd_CheckAlive:
	LDA #MP_Active_Alive
	STA MP_PlayerActive, X
	INC MP_LivingCount
	LDA MP_CameraLeaderSlot
	BPL MP_Upd_AfterHandle
	STX MP_CameraLeaderSlot

MP_Upd_AfterHandle:
	; Save updated player state back to resident SoA
	LDX MP_CurrentSlot
	JSR MP_SavePlayerContext

	; If this player triggered an area/subspace/jar/mode transition, exit loop cleanly right away!
	LDA AreaInitialized
	BEQ MP_UpdateAll_LoopEnd
	LDA DoAreaTransition
	ORA GameMode
	BNE MP_UpdateAll_LoopEnd

MP_UpdateAll_Next:
	LDX MP_CurrentSlot
	INX
	JMP MP_UpdateAll_Loop

MP_UpdateAll_LoopEnd:
	; Cooperative PvP Bump/Push/Head-Stand + M5B Phases 2 & 3 (skip if transitioning!)
	LDA AreaInitialized
	BEQ MP_UpdateAll_RestoreP1
	LDA DoAreaTransition
	ORA GameMode
	BNE MP_UpdateAll_RestoreP1
	JSR MP_ResolvePlayerPush
	JSR MP_UpdateAllCarriedPlayers
	JSR MP_ResolvePlayerLifts

MP_UpdateAll_RestoreP1:
	; Restore Controller 1 joypad mirrors (MP_SetAllPlayersScreenPosition binds leader next!)
	LDA MP_P1JoyPressSave
	STA Player1JoypadPress
	LDA MP_P1JoyHeldSave
	STA Player1JoypadHeld
	RTS

; ----------------------------------------------------------------------------
; MP_SetAllPlayersScreenPosition (PRG Bank 0-1)
; Updates ScreenX, ScreenYHi, ScreenYLo for every active player AFTER camera
; scroll is applied, checks bottomless pits / jar exit / vine climb per player.
; ----------------------------------------------------------------------------
MP_SetAllPlayersScreenPosition:
	LDA MP_NumPlayers
	CMP #$02
	BCS MP_SetScr_Multi
	JMP SetPlayerScreenPosition ; 1P exact vanilla path

MP_SetScr_Multi:
	LDX #$00
MP_SetScr_Loop:
	CPX MP_NumPlayers
	BCC MP_SetScr_CheckSlot
	JMP MP_SetScr_Done
MP_SetScr_CheckSlot:
	STX MP_CurrentSlot

	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BEQ MP_SetScr_DoAlive
	CMP #MP_Active_Dying
	BEQ MP_SetScr_DoSlot
	JMP MP_SetScr_Next

MP_SetScr_DoAlive:
	; M5B Pass A: defer carried players to Pass B so they anchor to carrier's FINAL
	; post-platform/post-carpet/post-clamp position with zero 1-frame lag!
	LDA MP_PlayerCarriedBy, X
	BMI MP_SetScr_FreeAlive
	JMP MP_SetScr_Next
MP_SetScr_FreeAlive:
	; Inline horizontal screen-bounds clamp: [ScreenLeft + $08, ScreenLeft + $E8]
	; ONLY blocks outbound position/velocity; inward motion, jumps, actions & carry remain free!
	LDA IsHorizontalLevel
	BEQ MP_SetScr_DoSlot
	LDA MP_PlayerXLo, X
	SEC
	SBC ScreenBoundaryLeftLo
	TAY ; Y = tentative ScreenX
	LDA MP_PlayerXHi, X
	SBC ScreenBoundaryLeftHi
	BNE MP_SetScr_ClampNeeded
	CPY #MP_CamMarginLeft
	BCC MP_SetScr_ClampLeft
	CPY #(MP_CamMarginRight + 1)
	BCC MP_SetScr_ScreenXReady ; In bounds (99% fast path!)
	BCS MP_SetScr_ClampRight
MP_SetScr_ClampNeeded:
	BMI MP_SetScr_ClampLeft
MP_SetScr_ClampRight:
	LDA ScreenBoundaryLeftLo
	CLC
	ADC #MP_CamMarginRight
	STA MP_PlayerXLo, X
	LDA ScreenBoundaryLeftHi
	ADC #$00
	STA MP_PlayerXHi, X
	LDA MP_PlayerXVel, X
	BMI MP_SetScr_RightDone
	LDA #$00
	STA MP_PlayerXVel, X
MP_SetScr_RightDone:
	LDY #MP_CamMarginRight
	BNE MP_SetScr_ScreenXReady
MP_SetScr_ClampLeft:
	LDA ScreenBoundaryLeftLo
	CLC
	ADC #MP_CamMarginLeft
	STA MP_PlayerXLo, X
	LDA ScreenBoundaryLeftHi
	ADC #$00
	STA MP_PlayerXHi, X
	LDA MP_PlayerXVel, X
	BPL MP_SetScr_LeftDone
	LDA #$00
	STA MP_PlayerXVel, X
MP_SetScr_LeftDone:
	LDY #MP_CamMarginLeft
MP_SetScr_ScreenXReady:
	TYA
	STA MP_PlayerScreenX, X
	JMP MP_SetScr_DoY

MP_SetScr_DoSlot:
	; Compute screen X/Y directly in SoA (vertical level or dying player)
	LDA MP_PlayerXLo, X
	SEC
	SBC ScreenBoundaryLeftLo
	STA MP_PlayerScreenX, X

MP_SetScr_DoY:
	LDA MP_PlayerYLo, X
	CLC
	SBC ScreenYLo
	STA MP_PlayerScreenYLo, X
	LDA MP_PlayerYHi, X
	SBC ScreenYHi
	STA MP_PlayerScreenYHi, X

	; Check bottomless pit for alive players in normal/climbing state
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BEQ MP_SetScr_IsAliveY
	JMP MP_SetScr_CheckDyingOffscreen
MP_SetScr_IsAliveY:

	LDA MP_PlayerState, X
	CMP #PlayerState_Lifting
	BCC MP_SetScr_CanPitCheck
	JMP MP_SetScr_Next
MP_SetScr_CanPitCheck:

	LDA MP_PlayerScreenYHi, X
	BEQ MP_SetScr_CheckClimb
	BMI MP_SetScr_CheckAboveJar

	; M6: Strictly distinguish temporary vertical offscreen from REAL lethal bottomless pit!
	; - Horizontal level -> ScreenYHi > 0 is ALWAYS a real bottomless pit.
	; - Vertical level   -> ONLY lethal if WorldY >= MP_CamVertBot (past bottom of last page!).
	LDA IsHorizontalLevel
	BNE MP_SetScr_RealPitKill
	LDA MP_PlayerYHi, X
	CMP MP_CamVertBotHi
	BCC MP_SetScr_Next ; safely inside vertical area (temporary offscreen below!)
	BNE MP_SetScr_RealPitKill
	LDA MP_PlayerYLo, X
	CMP MP_CamVertBotLo
	BCC MP_SetScr_Next ; safely inside vertical area!

MP_SetScr_RealPitKill:
	; Fell into real lethal bottomless pit -> kill ONLY this player (do NOT kill teammates!)
	JSR MP_LoadPlayerContext
	LDA #$00
	STA PlayerStateTimer
	JSR MP_KillCurrentPlayer
	LDX MP_CurrentSlot
	JSR MP_SavePlayerContext
	JMP MP_SetScr_Next

MP_SetScr_CheckAboveJar:
	; Check jumping out of a jar (shared transition)
	LDA MP_PlayerYHi, X
	BPL MP_SetScr_Next
	LDA InJarType
	BEQ MP_SetScr_CheckClimb
	LDA MP_PlayerYLo, X
	CMP #$F0
	BCS MP_SetScr_Next

	; Trigger jar exit for whole party
	JSR MP_LoadPlayerContext
	JSR SetPlayerScreenPosition_Above
	LDX MP_CurrentSlot
	JSR MP_SavePlayerContext
	JMP MP_SetScr_Done

MP_SetScr_CheckClimb:
	; Check vine/ladder area transition
	LDA MP_PlayerState, X
	CMP #PlayerState_Climbing
	BNE MP_SetScr_Next
	LDA InSubspaceOrJar
	CMP #$02
	BEQ MP_SetScr_Next
	LDA ClimbSpeedUp
	LDY MP_PlayerYHi, X
	BMI MP_SetScr_ClimbTrans
	LDA MP_PlayerScreenYLo, X
	CMP #$B8
	BCC MP_SetScr_Next
	LSR MP_PlayerYLo, X
	SEC
	ROL MP_PlayerYLo, X
	LDA ClimbSpeedDown
MP_SetScr_ClimbTrans:
	; Guard simultaneous vine climb transitions atomically via MP_TransitionOwner
	LDY MP_TransitionOwner
	BPL MP_SetScr_Next
	STX MP_TransitionOwner
	STA MP_PlayerYVel, X
	LDA #PlayerState_ClimbingAreaTransition
	STA MP_PlayerState, X
	JMP MP_SetScr_Next

MP_SetScr_CheckDyingOffscreen:
	; Dying player: when ScreenYHi reaches 2, decrement THEIR lives and enter respawn/out!
	LDA MP_PlayerScreenYHi, X
	CMP #$02
	BNE MP_SetScr_Next
	JSR MP_HandleSlotFinishedDying

MP_SetScr_Next:
	LDX MP_CurrentSlot
	INX
	JMP MP_SetScr_Loop

MP_SetScr_Done:
	; M6: Run vertical offscreen tolerance & rare Level 4 invisible reinsertion BEFORE Pass B
	; so if a carrier is reinserted, Pass B immediately re-anchors their carried teammate!
	LDA IsHorizontalLevel
	BNE MP_SetScr_PassB
	LDA AreaInitialized
	BEQ MP_SetScr_PassB
	LDA DoAreaTransition
	ORA GameMode
	BNE MP_SetScr_PassB
	JSR MP_VerticalOffscreenManage

MP_SetScr_PassB:
	; M5B Pass B: re-anchor every carried player to carrier's final clamped/platform
	; position and compute their ScreenX/ScreenY (carried players never pit-die directly!).
	LDX #$00
MP_SetScr_CarLoop:
	CPX MP_NumPlayers
	BCS MP_SetScr_CarDone
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_SetScr_CarNext
	LDY MP_PlayerCarriedBy, X
	BMI MP_SetScr_CarNext
	JSR MP_AnchorCarriedPlayerPos
	LDA MP_PlayerXLo, X
	SEC
	SBC ScreenBoundaryLeftLo
	STA MP_PlayerScreenX, X
	LDA MP_PlayerYLo, X
	CLC
	SBC ScreenYLo
	STA MP_PlayerScreenYLo, X
	LDA MP_PlayerYHi, X
	SBC ScreenYHi
	STA MP_PlayerScreenYHi, X
MP_SetScr_CarNext:
	INX
	BNE MP_SetScr_CarLoop

MP_SetScr_CarDone:
	; Lean re-bind of active transition owner (Door/Jar/Vine/Subspace/Hawkmouth) or
	; camera leader world/screen fields needed by AreaMainRoutine & FollowCurrentAreaPointer!
	LDX MP_TransitionOwner
	BPL MP_SetScr_Rebind
	LDX MP_CameraLeaderSlot
	BPL MP_SetScr_Rebind
	LDX #$00
MP_SetScr_Rebind:
	STX MP_CurrentSlot
	LDA MP_PlayerCharId, X
	STA CurrentCharacter
	LDA MP_PlayerXHi, X
	STA PlayerXHi
	LDA MP_PlayerXLo, X
	STA PlayerXLo
	LDA MP_PlayerYHi, X
	STA PlayerYHi
	LDA MP_PlayerYLo, X
	STA PlayerYLo
	LDA MP_PlayerScreenX, X
	STA PlayerScreenX
	LDA MP_PlayerScreenYHi, X
	STA PlayerScreenYHi
	LDA MP_PlayerScreenYLo, X
	STA PlayerScreenYLo
	LDA MP_PlayerState, X
	STA PlayerState
	LDA MP_PlayerMoveDir, X
	STA PlayerMovementDirection
	LDA MP_PlayerHealth, X
	STA PlayerHealth
	LDA MP_PlayerSize, X
	STA PlayerCurrentSize
	LDA MP_PlayerHoldingItem, X
	STA HoldingItem
	RTS

; ----------------------------------------------------------------------------
; MP_TickPlayerRespawn (X = player_slot in MP_Active_Respawn)
; Hot 7-byte countdown; delegates cold spawn to Bank A-B MP_DoSafeRespawn!
; ----------------------------------------------------------------------------
MP_TickPlayerRespawn:
	LDA MP_PlayerRespawnTimer, X
	BEQ MP_TickResp_Spawn
	DEC MP_PlayerRespawnTimer, X
	RTS
MP_TickResp_Spawn:
	JMP MP_DoSafeRespawn
