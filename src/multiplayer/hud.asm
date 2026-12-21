; ============================================================================
; mario-2-4p-nes — Multiplayer HUD, Campaign Lives, Hawkmouth & Credits (Bank E-F)
; ============================================================================
; Placed in Fixed Bank E-F right after controllers.asm (zero PRG bank switches!).
; ============================================================================

; Normal rooms use a 75% player-first / 25% enemy-first OAM layout:
;   Player-first: HUD $00-$1F | Players $20-$5F | Enemies $70-$FF
;   Enemy-first: HUD $00-$1F | Enemies $20-$AF | Players $B0-$EF
; Fixed large boss rooms reserve $60-$9F for the boss and use the low
; player layout, without overlapping HUD or player body blocks.
MP_SpriteFlickerDMAOffset:
	.db $F0, $A0, $B0, $80, $D0, $70, $E0, $90, $C0
	.db $F0, $A0, $B0, $80, $D0, $70, $E0, $90
; Helper (Fixed Bank E-F): Returns enemy OAM offset in A for flicker table index Y.
;   - Fixed large boss rooms: $A0-$F0, disjoint from boss OAM $60-$9F.
;   - All other rooms: 75% Player-first ($70-$F0) / 25% Enemy-first ($20-$A0 on frame%4 == 3).
; Preserves X and Y!
MP_GetEnemyDMAOffset:
    LDA MP_RenderLayout
    CMP #$02
    BEQ MP_GetEnemyDMA_FixedBoss
    CMP #$01
    BEQ MP_GetEnemyDMA_Odd
    LDA MP_SpriteFlickerDMAOffset,Y
    RTS
MP_GetEnemyDMA_FixedBoss:
	LDA MP_SpriteFlickerDMAOffset, Y
	CMP #$A0
	BCS MP_GetEnemyDMA_Ret
	ADC #$30 ; $70->$A0, $80->$B0, $90->$C0 (strictly disjoint from Wart $60-$9F!)
MP_GetEnemyDMA_Ret:
	RTS
MP_GetEnemyDMA_Odd:
	; The previous duplicate odd table was exactly the low table - $50.
	LDA MP_SpriteFlickerDMAOffset, Y
	SEC
	SBC #$50
	RTS

; ----------------------------------------------------------------------------
; Bank A-B helpers trampoline (PRG Bank A-B has 10+ KB free!)
; Preserves MMC3PRGBankTemp, X, and Y across the call (never touches MP_Temp0/1!).
; ----------------------------------------------------------------------------
MP_OnContinueGame:
	LDA #$00
	BEQ MP_CallBankA_Cold
MP_SyncTeamLivesForTitleCard:
	LDA #$01
	BNE MP_CallBankA_Cold
MP_AwardBonusChanceLives:
	LDA #$02
	BNE MP_CallBankA_Cold
MP_CreditAllActiveCharacters:
	LDA #$03
	BNE MP_CallBankA_Cold
MP_ReleaseSlotCarryLinks_BankF:
	LDA #$04
	BNE MP_CallBankA_Cold
MP_RocketDropAllPlayers:
	LDA #$05
	BNE MP_CallBankA_Cold
MP_Award1upMP:
	LDA #$06
	BNE MP_CallBankA_Cold
MP_PickupMushroomMP:
	LDA #$07
	BNE MP_CallBankA_Cold
MP_TryInvisibleReinsert:
	LDA #$08
	BNE MP_CallBankA_Cold
MP_InitLevelPlayers:
	LDA #$09
	BNE MP_CallBankA_Cold
MP_InitAreaPlayers_Cold:
	LDA #$0A
	BNE MP_CallBankA_Cold
MP_KillCurrentPlayer:
	LDA #$0B
	BNE MP_CallBankA_Cold
MP_HandleSlotFinishedDying:
	LDA #$0C
	BNE MP_CallBankA_Cold
MP_DoSafeRespawn:
	LDA #$0D
	BNE MP_CallBankA_Cold

; Fast every-frame Bank A-B trampoline (skips X/Y stack save/reload -> saves ~90 cyc/frame!)
MP_ResolvePlayerPush:
	LDA MMC3PRGBankTemp
	PHA
	LDA #PRGBank_A_B
	JSR ChangeMappedPRGBank
	JSR MP_ResolvePlayerPush_BankA
	PLA
	JMP ChangeMappedPRGBank

MP_DrawHealthHUD:
	LDA MMC3PRGBankTemp
	PHA
	LDA #PRGBank_A_B
	JSR ChangeMappedPRGBank
	JSR MP_DrawHealthHUD_BankA
	PLA
	JMP ChangeMappedPRGBank

MP_CallBankA_Cold:
	STA MP_CarryScratch2
	TXA
	PHA
	TYA
	PHA
	LDA MMC3PRGBankTemp
	PHA
	LDA #PRGBank_A_B
	JSR ChangeMappedPRGBank
	; Reload caller X and Y from stack before dispatching into Bank A-B!
	TSX
	LDA $0103, X ; caller X
	PHA
	LDA $0102, X ; caller Y
	TAY
	PLA
	TAX
	LDA MP_CarryScratch2
	JSR MP_BankA_ColdDispatch
	PLA
	JSR ChangeMappedPRGBank
	PLA
	TAY
	PLA
	TAX
	RTS

; ----------------------------------------------------------------------------
; MP_HawkmouthCheckAllPlayers (Input: X = Hawkmouth object slot, A = mode: 0=regular, 1=boss)
; Checks if ANY active living player is grounded, empty-handed, and at the open
; Hawkmouth. If found, transitions that player into PlayerState_HawkmouthEating
; and sets Carry = 1 (else Carry = 0). Preserves X!
; ----------------------------------------------------------------------------
MP_HawkmouthCheckAllPlayers:
	STA MP_Temp1 ; 0 = regular Hawkmouth (check Y > ObjectYLo), 1 = HawkmouthBoss
	STX MP_Temp0 ; save Hawkmouth object slot
	LDY #$00
MP_Hawk_Scan:
	CPY MP_NumPlayers
	BCS MP_Hawk_NotFound
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_Hawk_Next
	LDA MP_PlayerHoldingItem, Y
	BNE MP_Hawk_Next
	LDA MP_PlayerCarriedBy, Y
	BPL MP_Hawk_Next
	; Require horizontal proximity to Hawkmouth ([-24, +23] px)
	LDA MP_PlayerXLo, Y
	SEC
	SBC ObjectXLo, X
	CLC
	ADC #$18
	CMP #$30
	BCS MP_Hawk_Next
	LDA MP_Temp1
	BNE MP_Hawk_Found ; HawkmouthBoss: PlayerInsideMaybe + empty hands is enough!
	; Regular Hawkmouth: must be grounded & lower than ObjectYLo
	LDA MP_PlayerCollision, Y
	AND #CollisionFlags_Down
	BEQ MP_Hawk_Next
	LDA ObjectYLo, X
	CMP MP_PlayerYLo, Y
	BCS MP_Hawk_Next
MP_Hawk_Found:
	; Start Hawkmouth eating this player & lock transition ownership!
	STY MP_TransitionOwner
	LDA #PlayerState_HawkmouthEating
	STA MP_PlayerState, Y
	STA PlayerState
	LDA #$30
	STA MP_PlayerStateTimer, Y
	STA PlayerStateTimer
	LDA #$FC
	STA MP_PlayerYVel, Y
	STA PlayerYVelocity
	LDA #$00
	STA MP_PlayerCollision, Y
	STA PlayerCollision
	LDX MP_Temp0
	SEC
	RTS
MP_Hawk_Next:
	INY
	BNE MP_Hawk_Scan
MP_Hawk_NotFound:
	LDX MP_Temp0
	CLC
	RTS
