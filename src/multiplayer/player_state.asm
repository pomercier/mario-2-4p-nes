; ============================================================================
; mario-2-4p-nes — Resident 4-Player State & Character Physics Management
; ============================================================================
; Lives in PRG Bank A-B (boot/stats copy) and PRG Bank 0-1 (hot SoA bind/save).
; This file provides the PRG Bank A-B boot helpers; hot gameplay SoA load/save
; lives directly in Bank 0-1 alongside HandlePlayerState to avoid bank switches.
; ============================================================================

; Called from CopyCharacterStatsAndStuff (PRG Bank A-B) so all 4 characters'
; authentic physics tables and palettes are permanently resident in WRAM ($7E00+).
MP_CopyAllCharacterStatsToWRAM:
	; Copy all 92 bytes of CharacterStats (Mario, Toad, Luigi, Princess)
	LDX #(CharacterPalette - CharacterStats - 1)
MP_CopyAllStats_Loop:
	LDA CharacterStats, X
	STA MP_AllCharStats, X
	DEX
	BPL MP_CopyAllStats_Loop

	; Copy StatOffsets (4 bytes)
	LDX #$03
MP_CopyStatOffsets_Loop:
	LDA StatOffsets, X
	STA MP_StatOffsets, X
	DEX
	BPL MP_CopyStatOffsets_Loop

	; Copy CharacterPalette (16 bytes: 4B x 4 characters)
	LDX #$0F
MP_CopyPalettes_Loop:
	LDA CharacterPalette, X
	STA MP_AllCharPalettes, X
	DEX
	BPL MP_CopyPalettes_Loop

	; Copy 256-byte O(1) tile collision flags table into WRAM $7D00-$7DFF once!
	LDX #$00
MP_CopyTileFlags_Loop:
	LDA MP_TileFlags_ROM, X
	STA MP_TileFlags, X
	INX
	BNE MP_CopyTileFlags_Loop

	; Copy the disjoint 73-byte custom sprite renderer flag table into WRAM once.
	LDX #$48
MP_CopyRenderSpec_Loop:
	LDA MP_RenderIsSpecial_ROM, X
	STA MP_RenderIsSpecial, X
	DEX
	BPL MP_CopyRenderSpec_Loop

	; Mark cached stats as matching CurrentCharacter
	LDA CurrentCharacter
	STA MP_CachedStatsChar
	RTS

; Called once on StartGame (PRG Bank A-B) to initialize multiplayer defaults
; cleanly after TitleScreen clears $0200-$07FF.
MP_InitNewGame:
	LDA #$01
	STA MP_NumPlayers
	LDA #$FF
	STA MP_CachedStatsChar
	STA MP_TransitionOwner
	LDA #$00
	STA MP_CharBankMode
	STA MP_MenuInitialized
	STA MP_RenderRotate
	STA MP_CollisionPickBias
	STA MP_CamLockFlags
	STA MP_CamOffscreenMask
	STA MP_CamVertLevel
	STA MP_CamEmergCount
	STA MP_CamEmergLastCause
	STA MP_CamUnblockCount
	LDA #$FF
	STA MP_CamEmergLastSlot

	; Default slot 0..3 identity bindings:
	; controller_id = player_slot, distinct default character cursors (M, L, T, P)
	LDX #$03
MP_InitNewGame_Loop:
	TXA
	STA MP_PlayerCtrlId, X
	LDA MP_DefaultCharOrder, X
	STA MP_PlayerCharId, X
	STA MP_MenuCursor, X
	LDA #$00
	STA MP_PlayerActive, X
	STA MP_MenuConfirmed, X
	STA MP_PlayerRespawnTimer, X
	STA MP_PlayerFlags, X
	STA MP_PlayerCarryKind, X
	STA MP_PlayerLiftTimer, X
	STA MP_PlayerResistCount, X
	STA MP_PlayerResistWin, X
	STA MP_PlayerResistAnim, X
	STA MP_PlayerRecapCooldown, X
	STA MP_PlayerThrownTimer, X
	LDA #$03
	STA MP_PlayerLives, X
	LDA #$FF
	STA MP_MenuCharTaken, X
	STA MP_PlayerCarriedSlot, X
	STA MP_PlayerCarriedBy, X
	STA MP_PlayerThrownBy, X
	STA MP_PlayerStandOn, X
	DEX
	BPL MP_InitNewGame_Loop
IFDEF PAL_TIMING
	LDA #MP_EscapeWindow_PAL
ELSE
	LDA #MP_EscapeWindow_NTSC
ENDIF
	STA MP_EscapeWindowFrames

	; Activate slot 0 by default (1P mode)
	LDA #MP_Active_Alive
	STA MP_PlayerActive + 0

	; Clear object ownership tables ($7E80-$7E91)
	LDX #$08
	LDA #$FF
MP_InitNewGame_ObjLoop:
	STA MP_ObjectOwner, X
	STA MP_ObjectThrower, X
	DEX
	BPL MP_InitNewGame_ObjLoop

	LDA #$5A
	STA MP_BootInitDone
	RTS

; Default character order matching left-to-right portraits: Mario(0), Luigi(3), Toad(2), Princess(1)
MP_DefaultCharOrder:
	.db Character_Mario
	.db Character_Luigi
	.db Character_Toad
	.db Character_Princess

; ----------------------------------------------------------------------------
; MP_BankA_ColdDispatch (Input: A = 0..7, X = caller X, Y = caller Y)
; Dispatches cold inter-level / screen / lifecycle multiplayer helpers in Bank A-B.
; ----------------------------------------------------------------------------
MP_BankA_ColdDispatch:
	; Hot every-frame cases checked FIRST (saves ~140 cycles/frame vs bottom of chain!)
	CMP #$0E
	BNE MP_Cold_NotHotE
	JMP MP_ResolvePlayerPush_BankA
MP_Cold_NotHotE:
	CMP #$0F
	BNE MP_Cold_NotHotF
	JMP MP_DrawHealthHUD_BankA
MP_Cold_NotHotF:
	CMP #$11
	BNE MP_Cold_NotCarry
	JMP MP_CarryPosition_BankA
MP_Cold_NotCarry:
	CMP #$00
	BNE MP_Cold_Not0
	JMP MP_OnContinueGame_BankA
MP_Cold_Not0:
	CMP #$01
	BNE MP_Cold_Not1
	JMP MP_SyncTeamLivesForTitleCard_BankA
MP_Cold_Not1:
	CMP #$02
	BNE MP_Cold_Not2
	JMP MP_AwardBonusChanceLives_BankA
MP_Cold_Not2:
	CMP #$03
	BNE MP_Cold_Not3
	JMP MP_CreditAllActiveCharacters_BankA
MP_Cold_Not3:
	CMP #$04
	BNE MP_Cold_Not4
	JMP MP_ReleaseSlotCarryLinks_BankA
MP_Cold_Not4:
	CMP #$05
	BNE MP_Cold_Not5
	JMP MP_RocketDropAllPlayers_BankA
MP_Cold_Not5:
	CMP #$06
	BNE MP_Cold_Not6
	JMP MP_Award1upMP_BankA
MP_Cold_Not6:
	CMP #$07
	BNE MP_Cold_Not7
	JMP MP_PickupMushroomMP_BankA
MP_Cold_Not7:
	CMP #$08
	BNE MP_Cold_Not8
	JMP MP_TryInvisibleReinsert_BankA
MP_Cold_Not8:
	CMP #$09
	BNE MP_Cold_Not9
	JMP MP_InitLevelPlayers_BankA
MP_Cold_Not9:
	CMP #$0A
	BNE MP_Cold_Not10
	JMP MP_InitAreaPlayers_BankA
MP_Cold_Not10:
	CMP #$0B
	BNE MP_Cold_Not11
	JMP MP_KillCurrentPlayer_BankA
MP_Cold_Not11:
	CMP #$0C
	BNE MP_Cold_Not12
	JMP MP_HandleSlotFinishedDying_BankA
MP_Cold_Not12:
	CMP #$0D
	BNE MP_Cold_Not13
	JMP MP_DoSafeRespawn_BankA
MP_Cold_Not13:
	JMP MP_TPE_DoHit_BankA

; Tables for Bank A-B cold lifecycle & Level 4 vertical reinsertion
; Non-overlapping 14px-spaced horizontal spawn/respawn candidates (fits all 4 on narrow hills!)
MP_SpawnCandDX_BankA:
	.db $F2, $0E, $E4, $1C, $D6, $2A
MP_RespawnCandDX_BankA:
	.db $0E, $F2, $1C, $E4, $00
MP_VertAreaBotHi_BankA:
	.db $00, $01, $02, $03, $04, $05, $06, $07, $08, $09
MP_VertAreaBotLo_BankA:
	.db $F0, $E0, $D0, $C0, $B0, $A0, $90, $80, $70, $60
MP_EmergCandDX_BankA:
	.db $00, $F0, $10, $E0, $20
MP_Mul16_BankA:
	.db $00, $10, $20, $30, $40, $50, $60, $70, $80, $90
MP_DecodedPageLo_BankA:
	.db $00, $F0, $E0, $D0, $C0, $B0, $A0, $90, $80, $70
MP_DecodedPageHi_BankA:
	.db $60, $60, $61, $62, $63, $64, $65, $66, $67, $68
MP_HealthByHearts_BankA:
	.db $1F, $2F, $3F

MP_ResetCarryAndCam_BankA:
	LDX #$03
MP_RCC_Loop:
	LDA #$00
	STA MP_PlayerCarryKind, X
	STA MP_PlayerLiftTimer, X
	STA MP_PlayerResistCount, X
	STA MP_PlayerResistWin, X
	STA MP_PlayerResistAnim, X
	STA MP_PlayerRecapCooldown, X
	STA MP_PlayerThrownTimer, X
	STA MP_CamOffscreenFrames, X
	LDA #$FF
	STA MP_PlayerCarriedSlot, X
	STA MP_PlayerCarriedBy, X
	STA MP_PlayerThrownBy, X
	STA MP_PlayerStandOn, X
	DEX
	BPL MP_RCC_Loop
IFDEF PAL_TIMING
	LDA #MP_EscapeWindow_PAL
ELSE
	LDA #MP_EscapeWindow_NTSC
ENDIF
	STA MP_EscapeWindowFrames
	LDA #$00
	STA MP_CamLockFlags
	STA MP_CamOffscreenMask
	STA MP_CamVertLevel
	STA MP_CamHystDir
	STA MP_CamVertDirHold
	STA MP_CamLastVertDir
	LDY CurrentLevelPages
	CPY #$0A
	BCC MP_RCC_PageOk
	LDY #$09
MP_RCC_PageOk:
	LDA MP_VertAreaBotHi_BankA, Y
	STA MP_CamVertBotHi
	LDA MP_VertAreaBotLo_BankA, Y
	STA MP_CamVertBotLo
	RTS

; Case 8: Rare Level 4 Invisible Emergency Reinsertion (Bank A-B!)
MP_TryInvisibleReinsert_BankA:
	STX MP_CamScratch0
	LDA ScreenYLo
	SEC
	SBC #$10
	STA MP_CamScratch2
	LDA ScreenYHi
	SBC #$00
	BPL MP_TIRA_YOk
	LDA #$00
	STA MP_CamScratch2
MP_TIRA_YOk:
	STA MP_CamScratch1

	LDY #$00
MP_TIRA_CandLoop:
	CPY #$05
	BCC MP_TIRA_TestCand
	RTS
MP_TIRA_TestCand:
	TYA
	PHA
	LDX MP_CamScratch4
	LDA MP_PlayerXLo, X
	CLC
	ADC MP_EmergCandDX_BankA, Y
	STA MP_Temp0

	LDA MP_CamScratch2
	CLC
	ADC #$10
	STA MP_Temp1
	LDA MP_CamScratch1
	ADC #$00
	JSR MP_CheckVertTileSafe_BankA
	BCC MP_TIRA_Tile1Ok
	JMP MP_TIRA_NextCand
MP_TIRA_Tile1Ok:
	LDA MP_CamScratch2
	CLC
	ADC #$20
	STA MP_Temp1
	LDA MP_CamScratch1
	ADC #$00
	JSR MP_CheckVertTileSafe_BankA
	BCC MP_TIRA_Tile2Ok
	JMP MP_TIRA_NextCand
MP_TIRA_Tile2Ok:
	LDX #$08
MP_TIRA_EnemyCheck:
	LDA EnemyState, X
	BEQ MP_TIRA_EnemyNext
	LDA ObjectYHi, X
	CMP MP_CamScratch1
	BNE MP_TIRA_EnemyNext
	LDA ObjectXLo, X
	SEC
	SBC MP_Temp0
	CLC
	ADC #$18
	CMP #$30
	BCS MP_TIRA_EnemyNext
	LDA ObjectYLo, X
	SEC
	SBC MP_CamScratch2
	CMP #$30
	BCS MP_TIRA_EnemyNext
	JMP MP_TIRA_NextCand
MP_TIRA_EnemyNext:
	DEX
	BPL MP_TIRA_EnemyCheck

	; Section 18: Also verify candidate does not overlap any living teammate!
	LDX #$00
MP_TIRA_TeamCheck:
	CPX MP_NumPlayers
	BCS MP_TIRA_CandAccepted
	CPX MP_CamScratch0
	BEQ MP_TIRA_TeamNext
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_TIRA_TeamNext
	LDA MP_PlayerXLo, X
	SEC
	SBC MP_Temp0
	CLC
	ADC #$0D
	CMP #$1B
	BCS MP_TIRA_TeamNext
	LDA MP_PlayerYLo, X
	SEC
	SBC MP_CamScratch2
	STA byte_RAM_0
	LDA MP_PlayerYHi, X
	SBC MP_CamScratch1
	PHA
	LDA byte_RAM_0
	CLC
	ADC #$18
	STA byte_RAM_0
	PLA
	ADC #$00
	BNE MP_TIRA_TeamNext
	LDA byte_RAM_0
	CMP #$31
	BCC MP_TIRA_NextCand
MP_TIRA_TeamNext:
	INX
	BNE MP_TIRA_TeamCheck

MP_TIRA_CandAccepted:
	PLA
	LDX MP_CamScratch0
	LDA #$00
	STA MP_PlayerXHi, X
	LDA MP_Temp0
	STA MP_PlayerXLo, X
	LDA MP_CamScratch1
	STA MP_PlayerYHi, X
	LDA MP_CamScratch2
	STA MP_PlayerYLo, X
	LDA #$00
	STA MP_PlayerXSub, X
	STA MP_PlayerYSub, X
	STA MP_PlayerXVel, X
	STA MP_PlayerDucking, X
	STA MP_CamOffscreenFrames, X
	LDA MP_PlayerYVel, X
	BMI MP_TIRA_GentleFall
	CMP #$10
	BCS MP_TIRA_VelOk
MP_TIRA_GentleFall:
	LDA #$10
	STA MP_PlayerYVel, X
MP_TIRA_VelOk:
	LDA #$01
	STA MP_PlayerInAir, X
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
	LDA #$04
	STA MP_CamVertLevel
	INC MP_CamEmergCount
	STX MP_CamEmergLastSlot
	LDA MP_CamScratch3
	STA MP_CamEmergLastCause
	RTS
MP_TIRA_NextCand:
	PLA
	TAY
	INY
	JMP MP_TIRA_CandLoop

MP_CheckVertTileSafe_BankA:
	BMI MP_CVTSA_Safe
	CMP #$0A
	BCS MP_CVTSA_Blocked
	TAX
	LDA MP_Temp1
	AND #$F0
	CLC
	ADC MP_Mul16_BankA, X
	BCS MP_CVTSA_Wrap
	CMP #$F0
	BCC MP_CVTSA_NoWrap
MP_CVTSA_Wrap:
	CLC
	ADC #$10
	INX
	CPX #$0A
	BCS MP_CVTSA_Blocked
MP_CVTSA_NoWrap:
	STA byte_RAM_0
	LDA MP_Temp0
	CLC
	ADC #$08
	LSR A
	LSR A
	LSR A
	LSR A
	ORA byte_RAM_0
	TAY
	LDA MP_DecodedPageLo_BankA, X
	STA byte_RAM_1
	LDA MP_DecodedPageHi_BankA, X
	STA byte_RAM_2
	LDA (byte_RAM_1), Y
	TAY
	LDA MP_TileFlags, Y
	AND #$14
	BNE MP_CVTSA_Blocked
MP_CVTSA_Safe:
	CLC
	RTS
MP_CVTSA_Blocked:
	SEC
	RTS

; Case 9: MP_InitLevelPlayers (cold once per level)
MP_InitLevelPlayers_BankA:
	LDX #$03
MP_InitLvlA_Loop:
	LDA #PlayerHealth_2_HP
	STA MP_PlayerHealth, X
	LDA #$00
	STA MP_PlayerMaxHealth, X
	STA MP_PlayerSize, X
	STA MP_PlayerDamageInvuln, X
	STA MP_PlayerStarTimer, X
	STA MP_PlayerHoldingItem, X
	STA MP_PlayerRespawnTimer, X
	STA MP_PlayerFlags, X
	LDA #$FF
	STA MP_PlayerCarriedIdx, X
	CPX MP_NumPlayers
	BCS MP_InitLvlA_Off
	LDA MP_PlayerLives, X
	BEQ MP_InitLvlA_Out
	LDA #MP_Active_Alive
	BNE MP_InitLvlA_SetAct
MP_InitLvlA_Out:
	LDA #MP_Active_Out
	BNE MP_InitLvlA_SetAct
MP_InitLvlA_Off:
	LDA #MP_Active_Off
MP_InitLvlA_SetAct:
	STA MP_PlayerActive, X
	DEX
	BPL MP_InitLvlA_Loop
	LDA #$FF
	STA MP_TransitionOwner
	JMP MP_ResetCarryAndCam_BankA

; Case 10: MP_InitAreaPlayers_Cold (cold once per area transition)
MP_InitAreaPlayers_BankA:
	LDX #$08
	LDA #$FF
MP_InitAreaA_ClearObj:
	STA MP_ObjectOwner, X
	STA MP_ObjectThrower, X
	DEX
	BPL MP_InitAreaA_ClearObj
	STA MP_TransitionOwner
	LDA #$00
	STA MP_TransitionTimer
	JSR MP_ResetCarryAndCam_BankA

	LDA MP_NumPlayers
	CMP #$02
	BCS MP_InitAreaA_Multi
	LDA #MP_Active_Alive
	STA MP_PlayerActive + 0
	RTS

MP_InitAreaA_Multi:
	LDX #$00
MP_InitAreaA_Loop:
	CPX MP_NumPlayers
	BCC MP_InitAreaA_CheckSlot
	JMP MP_InitAreaA_Done
MP_InitAreaA_CheckSlot:
	LDA MP_PlayerActive, X
	CMP #MP_Active_Out
	BNE MP_InitAreaA_NotOut
	JMP MP_InitAreaA_Next
MP_InitAreaA_NotOut:
	CMP #MP_Active_Off
	BNE MP_InitAreaA_NotOff
	JMP MP_InitAreaA_Next
MP_InitAreaA_NotOff:
	LDA #MP_Active_Alive
	STA MP_PlayerActive, X

	; Default position = vanilla (PlayerX, PlayerY)
	LDA PlayerYHi
	STA MP_PlayerYHi, X
	LDA PlayerYLo
	STA MP_PlayerYLo, X
	LDA PlayerXLo
	STA MP_PlayerXLo, X
	LDA PlayerXHi
	STA MP_PlayerXHi, X

	; Slot 0 keeps exact vanilla spawn; slots 1..3 pick geometry-safe non-overlapping positions!
	CPX #$00
	BEQ MP_InitAreaA_PosReady
	LDA InSubspaceOrJar
	BNE MP_InitAreaA_PosReady ; Jar ($01) or mirrored Subspace ($02): spawn safely at door!
	LDA PlayerState
	CMP #PlayerState_Climbing
	BEQ MP_InitAreaA_PosReady
	CMP #PlayerState_ClimbingAreaTransition
	BEQ MP_InitAreaA_PosReady
	CMP #PlayerState_ExitingJar
	BEQ MP_InitAreaA_PosReady

	; Probe 6 non-overlapping 16px horizontal candidates (-16,+16,-32,+32,-48,+48)
	; validating bounds, teammate separation >= 14px, wall clearance, and floor support!
	JSR MP_FindSafeSpawnPos_BankA
MP_InitAreaA_PosReady:
	LDA #$00
	STA MP_PlayerXSub, X
	STA MP_PlayerYSub, X
	STA MP_PlayerXVel, X
	STA MP_PlayerXAcc, X
	STA MP_PlayerYAcc, X
	STA MP_PlayerCollision, X
	STA MP_PlayerAttributes, X
	STA MP_PlayerMoveDir, X
	STA MP_PlayerStateTimer, X
	STA MP_PlayerWalkCounter, X
	STA MP_PlayerDamageInvuln, X
	STA MP_PlayerDucking, X
	STA MP_PlayerWalkFrame, X
	STA MP_PlayerHoldingItem, X
	STA MP_PlayerRidingTimer, X
	STA MP_PlayerLock, X
	STA MP_PlayerRidingCarpet, X
	STA MP_PlayerInRocket, X
	STA MP_PlayerFloatTimer, X
	STA MP_PlayerCrouchTimer, X
	STA MP_PlayerQuicksand, X
	STA MP_PlayerQuicksand4EB, X

	LDA PlayerYVelocity
	STA MP_PlayerYVel, X
	LDA PlayerState
	STA MP_PlayerState, X
	LDA PlayerInAir
	STA MP_PlayerInAir, X
	LDA PlayerDirection
	STA MP_PlayerDirection, X
	LDA PlayerAnimationFrame
	STA MP_PlayerAnimFrame, X
	LDA #$FF
	STA MP_PlayerCarriedIdx, X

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

	LDA MP_PlayerHealth, X
	BNE MP_InitAreaA_Next
	LDA #PlayerHealth_2_HP
	STA MP_PlayerHealth, X
MP_InitAreaA_Next:
	INX
	JMP MP_InitAreaA_Loop

MP_InitAreaA_Done:
	LDX #$00
MP_InitAreaA_FindAlive:
	CPX MP_NumPlayers
	BCS MP_InitAreaA_Fallback0
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BEQ MP_InitAreaA_StoreLeader
	INX
	BNE MP_InitAreaA_FindAlive
MP_InitAreaA_Fallback0:
	LDX #$00
MP_InitAreaA_StoreLeader:
	STX MP_CameraLeaderSlot
	RTS

; Case 11: MP_KillCurrentPlayer (cold on pit death)
MP_KillCurrentPlayer_BankA:
	LDX MP_CurrentSlot
	LDA #PlayerState_Dying
	STA PlayerState
	LDA #MP_Active_Dying
	STA MP_PlayerActive, X
	LDA #$00
	STA PlayerHealth
	STA CrouchJumpTimer
	STA StarInvincibilityTimer
	LDA #SpriteAnimation_Dead
	STA PlayerAnimationFrame
	LDA #$C0
	STA PlayerYVelocity
	LDA HoldingItem
	BEQ MP_KillA_AfterDrop
	DEC HoldingItem
	LDY ObjectBeingCarriedIndex
	BMI MP_KillA_AfterDrop
	CPY #$09
	BCS MP_KillA_AfterDrop
	LDA #$FF
	STA MP_ObjectOwner, Y
	LDA #$00
	STA ObjectBeingCarriedTimer, Y
	STA ObjectXVelocity, Y
	LDA #$10
	STA ObjectProjectileTimer, Y
	LDA #$E0
	STA ObjectYVelocity, Y
	LDA #$FF
	STA ObjectBeingCarriedIndex
MP_KillA_AfterDrop:
	LDX MP_CurrentSlot
	JSR MP_ReleaseSlotCarryLinks_BankA
	LDA #DPCM_PlayerDeath
	STA DPCMQueue
	RTS

; Case 12: MP_HandleSlotFinishedDying (X = player_slot)
MP_HandleSlotFinishedDying_BankA:
	JSR MP_ReleaseSlotCarryLinks_BankA
	DEC MP_PlayerLives, X
	BEQ MP_SlotOutA
	LDA #MP_Active_Respawn
	STA MP_PlayerActive, X
	LDA #$5A
	STA MP_PlayerRespawnTimer, X
	JMP MP_CheckDefeatA
MP_SlotOutA:
	LDA #MP_Active_Out
	STA MP_PlayerActive, X
MP_CheckDefeatA:
	LDY #$00
MP_DefeatScanA:
	CPY MP_NumPlayers
	BCS MP_AllDownA
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BEQ MP_StillTeamA
	CMP #MP_Active_Dying
	BEQ MP_StillTeamA
	INY
	BNE MP_DefeatScanA
MP_AllDownA:
	LDY #$00
MP_LivesScanA:
	CPY MP_NumPlayers
	BCS MP_GameOverA
	LDA MP_PlayerLives, Y
	BNE MP_RetryAreaA
	INY
	BNE MP_LivesScanA
MP_RetryAreaA:
	LDA #Music2_DeathJingle
	STA MusicQueue2
	LDA #$01
	STA GameMode
	RTS
MP_GameOverA:
	LDA #Music2_DeathJingle
	STA MusicQueue2
	LDA #$02
	STA GameMode
MP_StillTeamA:
	RTS

; Case 13: MP_DoSafeRespawn (X = player_slot)
MP_DoSafeRespawn_BankA:
	LDY #$00
MP_RespFindA:
	CPY MP_NumPlayers
	BCS MP_RespDelayA
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BEQ MP_RespAtYA
	INY
	BNE MP_RespFindA
MP_RespDelayA:
	RTS
MP_RespAtYA:
	; Pick a tile-safe, non-overlapping spawn position near living teammate Y!
	LDA MP_PlayerYHi, Y
	STA MP_PlayerYHi, X
	LDA MP_PlayerYLo, Y
	SEC
	SBC #$10
	BCS MP_RespYOkA
	DEC MP_PlayerYHi, X
MP_RespYOkA:
	STA MP_PlayerYLo, X
	; Default X = teammate Y's X
	LDA MP_PlayerXHi, Y
	STA MP_PlayerXHi, X
	LDA MP_PlayerXLo, Y
	STA MP_PlayerXLo, X
	JSR MP_FindSafeRespawnX_BankA
	LDA #$00
	STA MP_PlayerXVel, X
	STA MP_PlayerYVel, X
	STA MP_PlayerXSub, X
	STA MP_PlayerYSub, X
	STA MP_PlayerState, X
	STA MP_PlayerStateTimer, X
	STA MP_PlayerAttributes, X
	STA MP_PlayerCollision, X
	STA MP_PlayerWalkCounter, X
	STA MP_PlayerDucking, X
	STA MP_PlayerHoldingItem, X
	STA MP_PlayerQuicksand, X
	STA MP_PlayerCrouchTimer, X
	STA MP_PlayerFloatTimer, X
	STA MP_PlayerSize, X
	STA MP_PlayerLock, X
	STA MP_PlayerCarryKind, X
	STA MP_PlayerLiftTimer, X
	STA MP_PlayerResistCount, X
	STA MP_PlayerResistWin, X
	STA MP_PlayerResistAnim, X
	STA MP_PlayerRecapCooldown, X
	STA MP_PlayerThrownTimer, X
	STA MP_CamOffscreenFrames, X
    LDA #SpriteAnimation_Standing
    STA MP_PlayerAnimFrame,X
	LDA #$01
	STA MP_PlayerInAir, X
	LDA #$FF
	STA MP_PlayerCarriedIdx, X
	STA MP_PlayerCarriedSlot, X
	STA MP_PlayerCarriedBy, X
	STA MP_PlayerThrownBy, X
	STA MP_PlayerStandOn, X
	LDY MP_PlayerMaxHealth, X
	LDA MP_HealthByHearts_BankA, Y
	STA MP_PlayerHealth, X
	LDA #$7F
	STA MP_PlayerDamageInvuln, X
	LDA #MP_Active_Alive
	STA MP_PlayerActive, X
	RTS

; Case 4: Atomically sever BOTH sides of any M5B player-to-player carry involving X
MP_ReleaseSlotCarryLinks_BankA:
	LDY MP_PlayerCarriedSlot, X
	BMI MP_RelLinkA_CheckBy
	JSR MP_RelLinkA_ClearPair
	LDA #$01
	STA MP_PlayerInAir, Y
	LDA #MP_RecaptureCooldown
	STA MP_PlayerRecapCooldown, Y
MP_RelLinkA_CheckBy:
	LDY MP_PlayerCarriedBy, X
	BMI MP_RelLinkA_Done
	TXA
	PHA
	TYA
	TAX
	PLA
	TAY
	JSR MP_RelLinkA_ClearPair
	LDA MP_PlayerState, X
	CMP #PlayerState_Lifting
	BNE MP_RelLinkA_RestoreX
	LDA #$00
	STA MP_PlayerState, X
	STA MP_PlayerStateTimer, X
MP_RelLinkA_RestoreX:
	TYA
	TAX
MP_RelLinkA_Done:
	RTS

MP_RelLinkA_ClearPair:
	LDA #$FF
	STA MP_PlayerCarriedSlot, X
	STA MP_PlayerCarriedIdx, X
	STA MP_PlayerCarriedBy, Y
	LDA #$00
	STA MP_PlayerCarryKind, X
	STA MP_PlayerHoldingItem, X
	STA MP_PlayerLiftTimer, Y
	STA MP_PlayerResistCount, Y
	STA MP_PlayerResistWin, Y
	STA MP_PlayerResistAnim, Y
	RTS

; Case 5: Sync all living players to rocket landing site & clear carry state
MP_RocketDropAllPlayers_BankA:
	LDA MP_NumPlayers
	CMP #$02
	BCC MP_RockA_Done
	LDY MP_NumPlayers
	DEY
MP_RockA_Loop:
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_RockA_Next
	LDA PlayerXHi
	STA MP_PlayerXHi, Y
	LDA PlayerXLo
	STA MP_PlayerXLo, Y
	LDA PlayerYHi
	STA MP_PlayerYHi, Y
	LDA PlayerYLo
	STA MP_PlayerYLo, Y
	LDA #$00
	STA MP_PlayerXVel, Y
	STA MP_PlayerHoldingItem, Y
	STA MP_PlayerCarryKind, Y
	STA MP_PlayerLiftTimer, Y
	STA MP_PlayerThrownTimer, Y
	LDA #$FF
	STA MP_PlayerCarriedIdx, Y
	STA MP_PlayerCarriedSlot, Y
	STA MP_PlayerCarriedBy, Y
MP_RockA_Next:
	DEY
	BPL MP_RockA_Loop
MP_RockA_Done:
	RTS

; Case 6: Credit +1 life to exact player_slot who pulled the 1-UP Mushroom (X = obj slot)
MP_Award1upMP_BankA:
	INC Mushroom1upPulled
	LDY MP_ObjectThrower, X
	BPL MP_1upA_Valid
	LDY #$00
MP_1upA_Valid:
	LDA MP_PlayerLives, Y
	CLC
	ADC #$01
	BEQ MP_1upA_Sound
	STA MP_PlayerLives, Y
	CPY #$00
	BNE MP_1upA_Sound
	STA ExtraLives
MP_1upA_Sound:
	LDA #SoundEffect1_1UP
	STA SoundEffectQueue1
	RTS

; Case 7: Credit MaxHealth + full heal to exact player_slot who pulled Mushroom
MP_PickupMushroomMP_BankA:
	LDX EnemyVariable
	INC Mushroom1Pulled, X
	LDX byte_RAM_12
	LDY MP_ObjectThrower, X
	BPL MP_PickMushA_Valid
	LDY #$00
MP_PickMushA_Valid:
	LDA MP_PlayerMaxHealth, Y
	CLC
	ADC #$01
	CMP #$03
	BCC MP_PickMushA_CapOk
	LDA #$02
MP_PickMushA_CapOk:
	STA MP_PlayerMaxHealth, Y
	TAX
	LDA PlayerHealthValueByHeartCount, X
	STA MP_PlayerHealth, Y
	CPY MP_CurrentSlot
	BNE MP_PickMushA_Music
	STA PlayerHealth
	STX PlayerMaxHealth
MP_PickMushA_Music:
	LDX byte_RAM_12
	LDA #Music2_MushroomGetJingle
	STA MusicQueue2
	RTS

MP_OnContinueGame_BankA:
	LDX #$03
MP_Cont_Loop:
	LDA #$00
	STA MP_PlayerCarryKind, X
	STA MP_PlayerLiftTimer, X
	STA MP_PlayerResistCount, X
	STA MP_PlayerResistWin, X
	STA MP_PlayerResistAnim, X
	STA MP_PlayerRecapCooldown, X
	STA MP_PlayerThrownTimer, X
	LDA #$FF
	STA MP_PlayerCarriedSlot, X
	STA MP_PlayerCarriedBy, X
	STA MP_PlayerThrownBy, X
	LDA #$03
	STA MP_PlayerLives, X
	CPX MP_NumPlayers
	BCS MP_Cont_Off
	LDA #MP_Active_Alive
	BNE MP_Cont_Store
MP_Cont_Off:
	LDA #MP_Active_Off
MP_Cont_Store:
	STA MP_PlayerActive, X
	DEX
	BPL MP_Cont_Loop
	RTS

MP_SyncTeamLivesForTitleCard_BankA:
	LDA MP_NumPlayers
	CMP #$02
	BCC MP_SyncLives_Done
	LDA #$01 ; floor at 1 so TitleCard DEY never underflows to 255
	LDX MP_NumPlayers
	DEX
MP_SyncLives_Loop:
	CMP MP_PlayerLives, X
	BCS MP_SyncLives_Next
	LDA MP_PlayerLives, X
MP_SyncLives_Next:
	DEX
	BPL MP_SyncLives_Loop
	STA ExtraLives
MP_SyncLives_Done:
	RTS

MP_AwardBonusChanceLives_BankA:
	LDA MP_NumPlayers
	CMP #$02
	BCC MP_Bonus_Done
	TYA
	BEQ MP_Bonus_Done
	STA MP_Temp0
	LDX MP_NumPlayers
	DEX
MP_Bonus_Loop:
	LDA MP_PlayerLives, X
	CLC
	ADC MP_Temp0
	BCC MP_Bonus_NoWrap
	LDA #$FF
MP_Bonus_NoWrap:
	STA MP_PlayerLives, X
	LDA MP_PlayerActive, X
	CMP #MP_Active_Out
	BNE MP_Bonus_Next
	LDA #MP_Active_Alive
	STA MP_PlayerActive, X
MP_Bonus_Next:
	DEX
	BPL MP_Bonus_Loop
	JMP MP_SyncTeamLivesForTitleCard_BankA
MP_Bonus_Done:
	RTS

MP_CreditAllActiveCharacters_BankA:
	LDA MP_NumPlayers
	CMP #$02
	BCC MP_Credit_1P
	LDX MP_NumPlayers
	DEX
MP_Credit_Loop:
	LDY MP_PlayerCharId, X
	LDA CharacterLevelsCompleted, Y
	CLC
	ADC #$01
	STA CharacterLevelsCompleted, Y
	DEX
	BPL MP_Credit_Loop
	RTS
MP_Credit_1P:
	LDX CurrentCharacter
	INC CharacterLevelsCompleted, X
	RTS

; Exact 256-byte precomputed tile flags derived from vanilla TileSolidnessTable + ClimbableTiles:
;   bit 0 ($01): solid to mushroom blocks (Y=0)
;   bit 1 ($02): solid on top / jumpthrough (Y=1)
;   bit 2 ($04): solid on all sides (Y=2)
;   bit 3 ($08): climbable (Vine/Ladder/Chain)
;   bit 4 ($10): interactive (Spikes / JumpThroughIce / ConveyorLeft / ConveyorRight)
MP_TileFlags_ROM:
	.db $00, $01, $01, $01, $01, $01, $01, $09, $01, $01, $01, $01, $01, $01, $01, $01
	.db $01, $01, $03, $03, $03, $03, $13, $0B, $07, $07, $17, $07, $07, $07, $07, $07
	.db $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07
	.db $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07
	.db $00, $00, $00, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01
	.db $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01
	.db $03, $03, $03, $03, $03, $03, $03, $13, $13, $07, $07, $07, $07, $07, $07, $07
	.db $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07
	.db $09, $09, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01
	.db $01, $03, $03, $03, $0B, $0B, $03, $03, $07, $07, $07, $07, $07, $07, $07, $07
	.db $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07
	.db $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07
	.db $01, $01, $09, $09, $09, $01, $01, $01, $01, $01, $03, $03, $03, $03, $03, $03
	.db $03, $03, $03, $03, $0B, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07
	.db $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07
	.db $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07, $07

; Exact 73-byte ($00..$48) O(1) custom-renderer dispatch table:
;   0     = RenderSprite_CommonFast (all 52 regular enemy/projectile/veggie/bubble types)
;   1..19 = 1-based index into RenderSprite_SpecialTable in Bank 2-3!
;   1:Heart($00) 2:Porcupo($04) 3:Ostro($08) 4:Albatoss($0A-$0C) 5:Pidgit($12)
;   6:Pokey($1A) 7:Birdo($1C) 8:Mouser($1D) 9:Tryclyde($1F) 10:Clawgrip($21)
;   11:ClawgripRock($22) 12:Autobomb($26) 13:WhaleSpout($28) 14:Fryguy($2A)
;   15:Wart($2C) 16:HawkmouthBoss($2D) 17:VegetableLarge($33) 18:Rocket($38)
;   19:HawkmouthLeft($43)
MP_RenderIsSpecial_ROM:
	.db  1,  0,  0,  0,  2,  0,  0,  0,  3,  0,  4,  4,  4,  0,  0,  0 ; $00-$0F
	.db  0,  0,  5,  0,  0,  0,  0,  0,  0,  0,  6,  0,  7,  8,  0,  9 ; $10-$1F
	.db  0, 10, 11,  0,  0,  0, 12,  0, 13,  0, 14,  0, 15, 16,  0,  0 ; $20-$2F
	.db  0,  0,  0, 17,  0,  0,  0,  0, 18,  0,  0,  0,  0,  0,  0,  0 ; $30-$3F
	.db  0,  0,  0, 19,  0,  0,  0,  0,  0                             ; $40-$48

; Cold thrown-player damage path moved out of the tight object bank.
MP_TPE_DoHit_BankA:
	; Consume thrown projectile timer IMMEDIATELY -> strictly 1 hit, 0 double-hits!
	LDA #$00
	STA MP_PlayerThrownTimer, X

	; Authentic SMB2 thrown-projectile damage (mirrors loc_BANK3_B7A4..B7D6!)
	LDA EnemyHP, Y
	SEC
	SBC #$01
	STA EnemyHP, Y
	BMI MP_TPE_KillEnemy

	; Multi-HP boss damaged once with authentic flash/stun immunity window!
	LDA #DPCM_BossHurt
	STA DPCMQueue
	LDA #$21
	STA ObjectFlashTimer, Y
	LSR A
	STA ObjectStunTimer, Y
	BNE MP_TPE_BouncePlayer

MP_TPE_KillEnemy:
	LDA EnemyCollision, Y
	ORA #CollisionFlags_Damage
	STA EnemyCollision, Y
	LDA #$E0
	STA ObjectYVelocity, Y
	LDA #SoundEffect1_EnemyHit
	STA SoundEffectQueue1

MP_TPE_BouncePlayer:
	; Safe upward bounce for the thrown player (never destroyed, brief grace!)
	LDA #$E4
	STA PlayerYVelocity
	LDA #$00
	STA PlayerXVelocity
	LDA #$01
	STA PlayerInAir
	LDA DamageInvulnTime
	BNE MP_TPE_Exit
	LDA #$10
	STA DamageInvulnTime
MP_TPE_Exit:
	LDX byte_RAM_ED
	RTS


; Object-position-only carry helper. Use source-defined small and large
; geometry; the caller renders in the object bank after restoring mapping.
MP_CarryCrouch_BankA:
    .db $0A,$0E,$0A,$0D,$04,$07,$04,$06
MP_CarryFinalLo_BankA:
    .db $FA,$F6,$FC,$F7,$02,$FE,$04,$FF
MP_CarryFinalHi_BankA:
    .db $FF,$FF,$FF,$FF,$00,$FF,$00,$FF
MP_CarryPosition_BankA:
    LDY MP_ObjectOwner,X
    LDA MP_PlayerDirection,Y
    EOR #$01
    CLC
    ADC #$01
    STA EnemyMovementDirection,X
    LDA MP_PlayerXLo,Y
    STA ObjectXLo,X
    LDA MP_PlayerXHi,Y
    STA ObjectXHi,X
    LDA MP_PlayerYLo,Y
    STA byte_RAM_6
    LDA MP_PlayerYHi,Y
    STA byte_RAM_7
    LDA ObjectHitbox,X
    CMP #$02
    BEQ MP_CarryPos_Size
    CMP #$03
    BEQ MP_CarryPos_Size
    LDA byte_RAM_6
    SEC
    SBC #$0E
    STA byte_RAM_6
    BCS MP_CarryPos_Size
    DEC byte_RAM_7
MP_CarryPos_Size:
    LDA MP_PlayerCharId,Y
    LDX MP_PlayerSize,Y
    BEQ MP_CarryPos_Char
    ORA #$04
MP_CarryPos_Char:
    TAX
    LDA MP_PlayerAnimFrame,Y
    CMP #SpriteAnimation_Ducking
    BNE MP_CarryPos_Timer
    LDA byte_RAM_6
    CLC
    ADC MP_CarryCrouch_BankA,X
    STA byte_RAM_6
    BCC MP_CarryPos_Timer
    INC byte_RAM_7
MP_CarryPos_Timer:
    LDY byte_RAM_12
    LDA ObjectBeingCarriedTimer,Y
    CMP #$01
    BNE MP_CarryPos_Mid
    LDA byte_RAM_6
    CLC
    ADC MP_CarryFinalLo_BankA,X
    STA ObjectYLo,Y
    LDA byte_RAM_7
    ADC MP_CarryFinalHi_BankA,X
    STA ObjectYHi,Y
    RTS
MP_CarryPos_Mid:
    CPX #$04
    BCC MP_CarryPos_MidBig
    CLC
    ADC #$07
MP_CarryPos_MidBig:
    TAX
    LDA byte_RAM_6
    CLC
    ADC ItemCarryYOffsetsRAM-1,X
    STA ObjectYLo,Y
    LDA byte_RAM_7
    ADC ItemCarryYOffsetsRAM+$0D,X
    STA ObjectYHi,Y
    RTS
