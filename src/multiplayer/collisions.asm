; ============================================================================
; mario-2-4p-nes — 4-Player Enemy & Object Collision Dispatcher (PRG Bank 2-3)
; ============================================================================
; Called from CheckObjectCollision_Loop when X == 0 in 2P-4P mode.
; Tests enemy/object slot byte_RAM_12 against ALL active living players in
; fairness-rotated order (MP_CollisionPickBias):
;   - Ultra-fast coarse AABB reject in SoA (~25 cycles per distant player!)
;   - Exact vanilla CheckHitboxCollision + EnemyCollisionBehavior when close
;   - Preserves enemy bounding box across multiple simultaneous player hits
;   - Stops immediately if the object is picked up or destroyed (0 duplication!)
; ============================================================================

MP_CheckAllPlayersObjectCollision:
	; Global collision disables (rocket / world scroll lock)
	LDA PlayerInRocket
	ORA PlayerLock
	BEQ MP_Coll_CheckGrace
	JMP CheckObjectCollision_RestoreObjectSlotExit

MP_Coll_CheckGrace:
	LDY byte_RAM_12
	LDA ObjectProjectileTimer, Y
	BEQ MP_Coll_StartLoop
	CMP #$20
	BCS MP_Coll_StartLoop
	JMP CheckObjectCollision_RestoreObjectSlotExit

MP_Coll_StartLoop:
	LDA MP_NumPlayers
	STA MP_Temp0 ; remaining slots countdown (MP_NumPlayers down to 1)
	LDX MP_CollisionPickBias

MP_Coll_SlotLoop:
	; Both entry paths already establish X as MP_CurrentSlot.

	; Spatial rejection is pure and leaves the ownership and player state
	; untouched. Run it first to avoid state/ownership loads on distant pairs.
	; --- Exact Tight Horizontal AABB Reject (Player Left=+$02, Width=$0B -> Right=+$0D!) ---
	; Overlap requires dx = PlayerX - objLeft in [-14 ($F2), objWidth - 1]!
	LDA IsHorizontalLevel
	BEQ MP_Coll_CheckY
	LDA MP_PlayerXLo, X
	SEC
	SBC byte_RAM_5 ; obj left Lo
	TAY
	LDA MP_PlayerXHi, X
	SBC byte_RAM_1 ; obj left Hi
	BEQ MP_Coll_XRight
	CMP #$FF
	BNE MP_Coll_SkipNear
	; Player is left of obj (dxHi == -1): reject if dxLo < $F0 (-16px)
	CPY #$F0
	BCC MP_Coll_SkipNear
	BCS MP_Coll_CheckY
MP_Coll_XRight:
	; Player is right of obj (dxHi == 0): reject if dxLo >= byte_RAM_9 (obj width!)
	TYA
	CMP byte_RAM_9
	BCS MP_Coll_SkipNear

MP_Coll_CheckY:
	; --- Exact Tight Vertical AABB Reject (Player Top=+$0B/$10, Bottom=+$21!) ---
	; Overlap requires dy = PlayerY - objTop in [-35 ($DD), objHeight - 1]!
	LDA MP_PlayerYLo, X
	SEC
	SBC byte_RAM_7 ; obj top Lo
	TAY
	LDA MP_PlayerYHi, X
	SBC byte_RAM_3 ; obj top Hi
	BEQ MP_Coll_YBelow
	CMP #$FF
	BNE MP_Coll_SkipNear
	; Player is above obj top (dyHi == -1): reject if dyLo < $DC (-36px)
	CPY #$DC
	BCC MP_Coll_SkipNear
	BCS MP_Coll_Eligible
MP_Coll_YBelow:
	; Player is at/below obj top (dyHi == 0): reject if dyLo >= byte_RAM_B (obj height!)
	TYA
	CMP byte_RAM_B
	BCC MP_Coll_Eligible
MP_Coll_SkipNear:
	JMP MP_Coll_NextSlot

MP_Coll_Eligible:
	STX MP_CollisionCandidate
	; Must be Alive and in Normal/Climbing state (< PlayerState_Lifting)
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_Coll_SkipNear
	LDA MP_PlayerState, X
	CMP #PlayerState_Lifting
	BCS MP_Coll_SkipNear

	; Cannot collide with an item this player already owns/carries
	LDY byte_RAM_12
	LDA MP_ObjectOwner, Y
	CMP MP_CollisionCandidate
	BEQ MP_Coll_SkipNear

	; Carried players only collide with the allowed collision class.
	LDA MP_PlayerCarriedBy, X
	BMI MP_Coll_DamageOnly
	LDA ObjectType, Y
	TAY
	LDA EnemyPlayerCollisionTable_RAM, Y
	BNE MP_Coll_SkipNear
MP_Coll_DamageOnly:
	; A normal damage-only bubble contact cannot change anything while
	; this player has damage invulnerability. Keep star and thrown hits
	; on the full collision path (they can still affect the enemy).
	LDA MP_PlayerDamageInvuln, X
	BEQ MP_Coll_ExactCheck
	LDA MP_PlayerStarTimer, X
	ORA MP_PlayerThrownTimer, X
	BNE MP_Coll_ExactCheck
	LDY byte_RAM_12
	LDA ObjectType, Y
	CMP #Enemy_WartBubble
	BNE MP_Coll_ExactCheck
	LDA EnemyArray_46E, Y
	AND #SpriteFlags46E_Damage
	BNE MP_Coll_SkipNear
MP_Coll_ExactCheck:
	; Build exact player bounding box DIRECTLY from SoA WITHOUT binding 32 fields first!
	; (Player Left=$02 and Top=$0B/$10 are always positive -> zero sign-extension branches!)
	LDY MP_PlayerDucking, X ; PlayerHitbox == PlayerDucking (0 or 1)
	LDA ObjectCollisionHitboxWidth_RAM, Y
	STA byte_RAM_A
	LDA MP_PlayerXLo, X
	CLC
	ADC ObjectCollisionHitboxLeft_RAM, Y
	STA byte_RAM_6
	LDA MP_PlayerXHi, X
	ADC #$00
	STA byte_RAM_2
	LDA IsHorizontalLevel
	BNE MP_Coll_PHeight
	STA byte_RAM_2
MP_Coll_PHeight:
	LDA ObjectCollisionHitboxHeight_RAM, Y
	STA byte_RAM_C
	LDA MP_PlayerYLo, X
	CLC
	ADC ObjectCollisionHitboxTop_RAM, Y
	STA byte_RAM_8
	LDA MP_PlayerYHi, X
	ADC #$00
	STA byte_RAM_4

	LDX #$00
	STX byte_RAM_ED
	JSR CheckHitboxCollision
	LDX MP_CollisionCandidate
	BCS MP_Coll_NextSlot ; Carry set = no overlap -> skipped 340-cyc context bind!

	; --- Confirmed Hit! NOW bind player context & preserve enemy bbox ---
	STX MP_CurrentSlot
	JSR MP_BindPlayerForCollision
	LDA MP_Temp0
	PHA
	LDA byte_RAM_1
	PHA
	LDA byte_RAM_3
	PHA
	LDA byte_RAM_5
	PHA
	LDA byte_RAM_7
	PHA
	LDA byte_RAM_9
	PHA
	LDA byte_RAM_B
	PHA

	LDX #$00
	STX byte_RAM_ED
	JSR EnemyCollisionBehavior

	; Commit modified player state back to MP_Player*[MP_CurrentSlot]
	LDX MP_CurrentSlot
	JSR MP_CommitPlayerAfterCollision

	; Restore enemy bbox & loop index
	PLA
	STA byte_RAM_B
	PLA
	STA byte_RAM_9
	PLA
	STA byte_RAM_7
	PLA
	STA byte_RAM_5
	PLA
	STA byte_RAM_3
	PLA
	STA byte_RAM_1
	PLA
	STA MP_Temp0

	; Stop testing more players if this object was destroyed or picked up!
	LDY byte_RAM_12
	LDA EnemyState, Y
	BEQ MP_Coll_DoneAll
	LDA ObjectBeingCarriedTimer, Y
	BNE MP_Coll_DoneAll

MP_Coll_NextSlot:
	DEC MP_Temp0
	BEQ MP_Coll_DoneAll
	INX
	CPX MP_NumPlayers
	BCC MP_Coll_WrapOk
	LDX #$00
MP_Coll_WrapOk:
	JMP MP_Coll_SlotLoop

MP_Coll_DoneAll:
	; Restore Controller 1 joypad mirrors
	LDA MP_PadPress + 0
	STA Player1JoypadPress
	LDA MP_PadHeld + 0
	STA Player1JoypadHeld
	JMP CheckObjectCollision_RestoreObjectSlotExit

; ----------------------------------------------------------------------------
; MP_ThrownPlayerHitEnemy (PRG Bank 2-3, M5B)
; Called from CheckCollisionWithPlayer_NotWart when MP_PlayerThrownTimer[X] != 0.
; Input: X = MP_CurrentSlot (thrown player), Y = byte_RAM_12 (enemy slot).
; Applies deterministic single-impact projectile damage to regular enemies /
; damageable bosses (respecting ObjectFlashTimer, zero double-hits, never
; destroying the thrown player or dealing friendly-fire damage!).
; ----------------------------------------------------------------------------
MP_TPE_NormalFallthrough:
	LDX byte_RAM_ED
	LDA ObjectType, Y
	JMP CheckCollisionWithPlayer_NotThrownMP
