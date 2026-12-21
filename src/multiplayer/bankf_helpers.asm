; ============================================================================
; mario-2-4p-nes — Fixed-Bank Multiplayer Helpers (PRG Bank E-F, $EE24-$F000)
; ============================================================================
; Accessible from any PRG bank (0-1, 2-3, 6-7, A-B) with zero bank switches!
; ============================================================================

; ----------------------------------------------------------------------------
; MP_ReleaseObjectOwner
; Input: X = object slot (0..8). Preserves X and Y!
; Releases object X from its owning player_slot (clears HoldingItem, CarriedIdx,
; and MP_ObjectOwner[X] = $FF).
; ----------------------------------------------------------------------------
MP_ReleaseObjectOwner:
	LDA MP_NumPlayers
	CMP #$02
	BCC MP_RelOwner_1P
	TYA
	PHA
	LDY MP_ObjectOwner, X
	BMI MP_RelOwner_Clear
	LDA #$00
	STA MP_PlayerHoldingItem, Y
	STA MP_PlayerCarryKind, Y
	LDA #$FF
	STA MP_PlayerCarriedIdx, Y
	CPY MP_CurrentSlot
	BNE MP_RelOwner_Clear
	LDA #$00
	STA HoldingItem
	LDA #$FF
	STA ObjectBeingCarriedIndex
MP_RelOwner_Clear:
	LDA #$FF
	STA MP_ObjectOwner, X
	PLA
	TAY
	RTS
MP_RelOwner_1P:
	LDA #$00
	STA HoldingItem
	RTS

; ----------------------------------------------------------------------------
; MP_BindPlayerForCollision
; Input: X = player_slot (0..3). Preserves X!
; Loads player fields needed by CheckHitboxCollision & EnemyCollisionBehavior.
; ----------------------------------------------------------------------------
MP_BindPlayerForCollision:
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
	LDA MP_PlayerStateTimer, X
	STA PlayerStateTimer
	LDA MP_PlayerCollision, X
	STA PlayerCollision
	LDA MP_PlayerMoveDir, X
	STA PlayerMovementDirection
	LDA MP_PlayerDirection, X
	STA PlayerDirection
	LDA MP_PlayerInAir, X
	STA PlayerInAir
	LDA MP_PlayerDucking, X
	STA PlayerDucking
	LDA MP_PlayerAnimFrame, X
	STA PlayerAnimationFrame
	LDA MP_PlayerHoldingItem, X
	STA HoldingItem
	LDA MP_PlayerCarriedIdx, X
	STA ObjectBeingCarriedIndex
	LDA MP_PlayerHealth, X
	STA PlayerHealth
	LDA MP_PlayerMaxHealth, X
	STA PlayerMaxHealth
	LDA MP_PlayerSize, X
	STA PlayerCurrentSize
	LDA MP_PlayerDamageInvuln, X
	STA DamageInvulnTime
	LDA MP_PlayerStarTimer, X
	STA StarInvincibilityTimer
	LDA MP_PlayerCrouchTimer, X
	STA CrouchJumpTimer
	LDA MP_PlayerScreenX, X
	STA PlayerScreenX
	LDA MP_PlayerScreenYHi, X
	STA PlayerScreenYHi
	LDA MP_PlayerScreenYLo, X
	STA PlayerScreenYLo
	LDA MP_PlayerRidingCarpet, X
	STA PlayerRidingCarpet
	; Bind this player's independent controller_id (so B lifts enemies!)
	LDY MP_PlayerCtrlId, X
	LDA MP_PadPress, Y
	STA Player1JoypadPress
	LDA MP_PadHeld, Y
	STA Player1JoypadHeld
	RTS

; ----------------------------------------------------------------------------
; MP_CommitPlayerAfterCollision
; Input: X = player_slot (0..3). Preserves X!
; Commits fields modified by EnemyCollisionBehavior back into resident SoA.
; ----------------------------------------------------------------------------
MP_CommitPlayerAfterCollision:
	LDA PlayerXHi
	STA MP_PlayerXHi, X
	LDA PlayerXLo
	STA MP_PlayerXLo, X
	LDA PlayerYHi
	STA MP_PlayerYHi, X
	LDA PlayerYLo
	STA MP_PlayerYLo, X
	LDA PlayerXVelocity
	STA MP_PlayerXVel, X
	LDA PlayerYVelocity
	STA MP_PlayerYVel, X
	LDA PlayerXAcceleration
	STA MP_PlayerXAcc, X
	LDA PlayerYAcceleration
	STA MP_PlayerYAcc, X
	LDA PlayerState
	STA MP_PlayerState, X
	LDA PlayerStateTimer
	STA MP_PlayerStateTimer, X
	LDA PlayerCollision
	STA MP_PlayerCollision, X
	LDA PlayerInAir
	STA MP_PlayerInAir, X
	LDA PlayerDucking
	STA MP_PlayerDucking, X
	LDA PlayerAnimationFrame
	STA MP_PlayerAnimFrame, X
	LDA HoldingItem
	STA MP_PlayerHoldingItem, X
	LDA ObjectBeingCarriedIndex
	STA MP_PlayerCarriedIdx, X
	; Keep MP_PlayerCarryKind strictly synced with HoldingItem & MP_PlayerCarriedSlot!
	LDA MP_PlayerCarriedSlot, X
	BPL MP_Commit_KindPlayer
	LDA HoldingItem
	BEQ MP_Commit_KindStore
	LDA #MP_CarryKind_Object
	BNE MP_Commit_KindStore
MP_Commit_KindPlayer:
	LDA #MP_CarryKind_Player
MP_Commit_KindStore:
	STA MP_PlayerCarryKind, X
	LDA PlayerHealth
	STA MP_PlayerHealth, X
	LDA PlayerMaxHealth
	STA MP_PlayerMaxHealth, X
	LDA DamageInvulnTime
	STA MP_PlayerDamageInvuln, X
	LDA StarInvincibilityTimer
	STA MP_PlayerStarTimer, X
	LDA CrouchJumpTimer
	STA MP_PlayerCrouchTimer, X
	LDA PlayerRidingCarpet
	STA MP_PlayerRidingCarpet, X
	RTS

; ----------------------------------------------------------------------------
; MP_CheckPhantoKey (X = Phanto slot)
; Checks if ANY active living player is carrying Enemy_Key.
; Output: Y = 1 (move away) if nobody holds key; else binds key-holder X/Y into
; PlayerX/Y, updates PhantoActivateTimer, and returns Y = 0 (chase key-holder!).
; ----------------------------------------------------------------------------
MP_CheckPhantoKey:
	LDY #$00
MP_Phanto_Scan:
	CPY MP_NumPlayers
	BCS MP_Phanto_NoKey
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_Phanto_Next
	LDA MP_PlayerHoldingItem, Y
	BEQ MP_Phanto_Next
	LDX MP_PlayerCarriedIdx, Y
	BMI MP_Phanto_Next
	LDA ObjectType, X
	CMP #Enemy_Key
	BEQ MP_Phanto_FoundKey
MP_Phanto_Next:
	INY
	BNE MP_Phanto_Scan
MP_Phanto_NoKey:
	LDX byte_RAM_12
	LDY #$01
	RTS
MP_Phanto_FoundKey:
	LDA MP_PlayerXLo, Y
	STA PlayerXLo
	LDA MP_PlayerXHi, Y
	STA PlayerXHi
	LDA MP_PlayerYLo, Y
	STA PlayerYLo
	LDA MP_PlayerYHi, Y
	STA PlayerYHi
	LDX byte_RAM_12
	LDA PhantoActivateTimer
	CMP #$A0
	BNE MP_Phanto_Chase
	DEC PhantoActivateTimer
MP_Phanto_Chase:
	LDY #$00
	RTS
