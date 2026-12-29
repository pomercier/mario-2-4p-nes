; ============================================================================
; mario-2-4p-nes — M5B: Player Lift, Carry, Resist, Double-Jump Escape & Throw
; (PRG Bank 0-1, resident alongside HandlePlayerState & MP_UpdateAllPlayers)
; ============================================================================
; Native integration with SMB2's lift/carry/throw & M5 ownership system:
;   - ALL 1-4 players (Mario, Luigi, Peach, Toad) can lift, carry, and throw
;     ALL other players regardless of controller/slot/character permutation.
;   - Reciprocal direct references:
;       MP_PlayerCarryKind[C] == MP_CarryKind_Player && MP_PlayerCarriedSlot[C] == T
;       <=> MP_PlayerCarriedBy[T] == C && MP_PlayerLiftTimer[T] >= 1
;   - Forbids self-carry, multi-carrier, recursive stacks, and cycles.
;   - Supports 2 simultaneous carried pairs (e.g. P1->P2 and P3->P4) and
;     mixed combos (player + enemy + vegetable).
;   - Carried player retains independent controller input for animated feet-kick
;     resistance (zero movement, zero control leakage) and double-jump (2 rising-edge A
;     presses within a sliding 0.5-second window: 30f NTSC / 25f PAL) to escape
;     with a hop and 30-frame recapture cooldown (0 damage to either player).
; ============================================================================

; Overhead vertical offsets for a 32px tall carried player (by carrier char_id: M, P, T, L)
; Places carried player's feet cleanly on carrier's raised hands!
MP_PlayerCarryYOffBig:
	.db $E3, $E1, $E5, $E1 ; -29, -31, -27, -31 (Big carrier)
MP_PlayerCarryYOffSmall:
	.db $EB, $E9, $ED, $E9 ; -21, -23, -19, -23 (Small carrier)

; Progressive lift Y offsets for MP_PlayerLiftTimer = 2..7 (indexed by timer - 2)
MP_PlayerLiftYOff:
	.db $E6, $EA, $EF, $F5, $FA, $00 ; -26, -22, -17, -11, -6, 0

; Crouch delta added when carrier is ducking (by carrier char_id + (size ? 4 : 0))
MP_PlayerCarryCrouchY:
	.db $07, $07, $07, $07, $05, $05, $05, $05

; Authentic throw velocities: [standing_left, standing_right, moving_left, moving_right]
MP_PlayerThrowXVel:
	.db $DC, $24, $D0, $30
MP_PlayerThrowYVel:
	.db $EC, $E4 ; [standing, moving]

; Slot -> base offset (0, 6, 12, 18) into 24-byte MP_EscapeHist sliding-window ring
MP_EscapeHistBase:
	.db $00, $06, $0C, $12

; ----------------------------------------------------------------------------
; MP_HandlePlayerLifting
; Called from HandlePlayerState_Lifting when carrier (MP_CurrentSlot) is
; lifting another player (Y = MP_PlayerCarriedSlot[MP_CurrentSlot] >= 0).
; Uses carrier's authentic CharacterStatsRAM PickupSpeedAnimation (Toad fastest!).
; ----------------------------------------------------------------------------
MP_HandlePlayerLifting:
	; Verify reciprocal link is still intact and target is Alive
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_HPL_Abort
	LDA MP_PlayerCarriedBy, Y
	CMP MP_CurrentSlot
	BNE MP_HPL_Abort

	; Load progressive lift timer (7 down to 1)
	TYA
	TAX ; X = target slot
	LDY MP_PlayerLiftTimer, X
	CPY #$02
	BCC MP_HPL_FinishLift

	CPY #$07
	BNE MP_HPL_Step
	LDA #DPCM_ItemPull
	STA DPCMQueue

MP_HPL_Step:
	DEC MP_PlayerLiftTimer, X
	LDA PlayerLiftFrames, Y
	STA PlayerAnimationFrame
	; Authentic per-character lift speed (Toad lifts noticeably faster than Luigi/Peach!)
	LDA PickupSpeedAnimation - 2, Y
	STA PlayerStateTimer
	RTS

MP_HPL_FinishLift:
	LDA #$00
	STA PlayerState
	INC PlayerInAir
	INC PlayerDucking
	RTS

MP_HPL_Abort:
	; Target died or vanished mid-lift -> clean carrier back to empty-handed Normal
	LDX MP_CurrentSlot
	JSR MP_ReleaseSlotCarryLinks_BankF
	LDA #$00
	STA PlayerState
	STA PlayerStateTimer
	STA HoldingItem
	LDA #$FF
	STA ObjectBeingCarriedIndex
	RTS

; ----------------------------------------------------------------------------
; MP_ThrowCarriedPlayer
; Called from loc_BANK0_8E05 when carrier (MP_CurrentSlot) presses B while
; HoldingItem != 0 and ObjectBeingCarriedIndex == $FF (carrying a player!).
; Launches carried player cleanly as a real player with authentic SMB2 throw
; animation, SFX, velocities, projectile hit timer, and zero friendly fire.
; ----------------------------------------------------------------------------
MP_ThrowCarriedPlayer:
	LDX MP_CurrentSlot
	LDY MP_PlayerCarriedSlot, X
	BPL MP_TCP_HasTarget
	JMP MP_TCP_StaleClear
MP_TCP_HasTarget:
	; Ensure lift animation has completed (timer <= 1)
	LDA MP_PlayerLiftTimer, Y
	CMP #$02
	BCC MP_TCP_ReadyThrow
	RTS
MP_TCP_ReadyThrow:

	STY MP_CarryScratch0 ; target slot T

	; Native SMB2 throw animation, SFX, and B-press consumption (no same-frame re-lift!)
	LDA #SpriteAnimation_Throwing
	STA PlayerAnimationFrame
	LDA #$02
	STA PlayerWalkFrame
	LDA #$0A
	STA PlayerWalkFrameCounter
	DEC HoldingItem
	LDA #SoundEffect1_ThrowItem
	STA SoundEffectQueue1
	LDA #$00
	STA PlayerDucking
	STA Player1JoypadPress
	; Consume carrier's B press in MP_PadPress so Bank 2-3 & ResolvePlayerLifts cannot re-lift!
	LDY MP_PlayerCtrlId, X
	STA MP_PadPress, Y

	; Atomically clear reciprocal carry ownership
	STA MP_PlayerCarryKind, X
	LDA #$FF
	STA MP_PlayerCarriedSlot, X
	STA ObjectBeingCarriedIndex

	LDY MP_CarryScratch0 ; Y = target slot T
	STA MP_PlayerCarriedBy, Y
	LDA #$00
	STA MP_PlayerLiftTimer, Y
	STA MP_PlayerResistCount, Y
	STA MP_PlayerResistWin, Y
	STA MP_PlayerResistAnim, Y

	; Launch safely at carrier's open X and Y - $0C (or carrier Y if ceiling above carrier!)
	LDA PlayerXHi
	STA MP_PlayerXHi, Y
	LDA PlayerXLo
	STA MP_PlayerXLo, Y
	LDA PlayerYHi
	STA MP_PlayerYHi, Y
	LDA PlayerCollision
	AND #CollisionFlags_Up
	BNE MP_TCP_LaunchAtCarrierY
	LDA PlayerYLo
	SEC
	SBC #$0C
	STA MP_PlayerYLo, Y
	LDA PlayerYHi
	SBC #$00
	STA MP_PlayerYHi, Y
	JMP MP_TCP_AfterLaunchY
MP_TCP_LaunchAtCarrierY:
	LDA PlayerYLo
	STA MP_PlayerYLo, Y
MP_TCP_AfterLaunchY:

	; Determine moving vs standing throw (exact SMB2 |PlayerXVelocity| >= 8 threshold!)
	LDA #$00
	STA MP_CarryScratch1 ; 0 = standing, 1 = moving
	LDA PlayerXVelocity
	BPL MP_TCP_AbsVelOk
	EOR #$FF
	CLC
	ADC #$01
MP_TCP_AbsVelOk:
	CMP #$08
	BCC MP_TCP_SetVel
	INC MP_CarryScratch1

MP_TCP_SetVel:
	LDX MP_CarryScratch1
	LDA MP_PlayerThrowYVel, X
	STA MP_PlayerYVel, Y
	TXA
	ASL A
	ORA PlayerDirection
	TAX
	LDA MP_PlayerThrowXVel, X
	STA MP_PlayerXVel, Y

	; Restore target as a true airborne thrown player (zero damage, recapture cooldown!)
	; CRITICAL: Clear stale MP_PlayerCollision & MP_PlayerStandOn so player_update.asm
	; does NOT wipe MP_PlayerThrownTimer on frame 1 from pre-lift CollisionFlags_Down!
	LDA PlayerDirection
	STA MP_PlayerDirection, Y
	LDA #$00
	STA MP_PlayerXSub, Y
	STA MP_PlayerYSub, Y
	STA MP_PlayerCollision, Y
	STA MP_PlayerDucking, Y
	STA MP_PlayerState, Y ; PlayerState_Normal
	STA MP_PlayerStateTimer, Y
	STA MP_PlayerCrouchTimer, Y
	STA MP_PlayerFloatTimer, Y
	LDA #$FF
	STA MP_PlayerStandOn, Y
	LDA #$01
	STA MP_PlayerInAir, Y
	LDA #SpriteAnimation_Jumping
	STA MP_PlayerAnimFrame, Y
	LDA #MP_ThrownProjFrames
	STA MP_PlayerThrownTimer, Y
	LDA MP_CurrentSlot
	STA MP_PlayerThrownBy, Y
	LDA #MP_RecaptureCooldown
	STA MP_PlayerRecapCooldown, Y
MP_TCP_Exit:
	RTS

MP_TCP_StaleClear:
	LDA #$00
	STA HoldingItem
	STA MP_PlayerCarryKind, X
	RTS

; ----------------------------------------------------------------------------
; MP_AnchorCarriedPlayerPos
; Input: X = carried player_slot (0..3), Y = carrier player_slot (0..3).
; Anchors carried player X cleanly overhead of carrier Y (tracking walking,
; running, jumping, floating, crouching, moving platforms, and carpets).
; Preserves X!
; ----------------------------------------------------------------------------
MP_AnchorCarriedPlayerPos:
	; Sync horizontal world position to carrier
	LDA MP_PlayerXHi, Y
	STA MP_PlayerXHi, X
	LDA MP_PlayerXLo, Y
	STA MP_PlayerXLo, X

	; Start from carrier YHi/YLo
	LDA MP_PlayerYHi, Y
	STA MP_CarryScratch1 ; high byte
	LDA MP_PlayerYLo, Y
	STA MP_CarryScratch0 ; low byte

	; Add carrier crouch offset if carrier is ducking
	LDA MP_PlayerAnimFrame, Y
	CMP #SpriteAnimation_Ducking
	BNE MP_Anchor_CheckTimer
	TYA
	PHA
	LDA MP_PlayerSize, Y
	BEQ MP_Anchor_CrouchBig
	LDA MP_PlayerCharId, Y
	CLC
	ADC #$04
	BNE MP_Anchor_CrouchIdxOk
MP_Anchor_CrouchBig:
	LDA MP_PlayerCharId, Y
MP_Anchor_CrouchIdxOk:
	TAY
	LDA MP_CarryScratch0
	CLC
	ADC MP_PlayerCarryCrouchY, Y
	STA MP_CarryScratch0
	BCC MP_Anchor_CrouchDone
	INC MP_CarryScratch1
MP_Anchor_CrouchDone:
	PLA
	TAY ; restore Y = carrier slot

MP_Anchor_CheckTimer:
	; Determine signed negative lift offset in A
	LDA MP_PlayerLiftTimer, X
	CMP #$02
	BCS MP_Anchor_MidLift

    ; Use the carrier's actual large/small overhead geometry.
    LDA MP_PlayerCharId,Y
    PHA
    LDA MP_PlayerSize,Y
    BEQ MP_Anchor_BigCarrier
    PLA
    TAY
    LDA MP_PlayerCarryYOffSmall,Y
    JMP MP_Anchor_ApplyNegOff
MP_Anchor_BigCarrier:
    PLA
    TAY
    LDA MP_PlayerCarryYOffBig,Y
    JMP MP_Anchor_ApplyNegOff

MP_Anchor_MidLift:
	; Progressive lift (timer 2..7 -> index 0..5)
	SEC
	SBC #$02
	CMP #$06
	BCC MP_Anchor_MidOk
	LDA #$05
MP_Anchor_MidOk:
	TAY
	LDA MP_PlayerLiftYOff, Y
	BEQ MP_Anchor_StorePos ; 0 offset -> no borrow!

MP_Anchor_ApplyNegOff:
	; A is signed negative ($E0..$FF) -> add to 16-bit (CarryScratch1:CarryScratch0)
	CLC
	ADC MP_CarryScratch0
	STA MP_CarryScratch0
	LDA MP_CarryScratch1
	ADC #$FF
	STA MP_CarryScratch1

MP_Anchor_StorePos:
	LDA MP_CarryScratch0
	STA MP_PlayerYLo, X
	LDA MP_CarryScratch1
	STA MP_PlayerYHi, X
	; Carried player has zero independent velocity/crouch/float/quicksand
	LDA #$00
	STA MP_PlayerXVel, X
	STA MP_PlayerYVel, X
	STA MP_PlayerXSub, X
	STA MP_PlayerYSub, X
	STA MP_PlayerDucking, X
	STA MP_PlayerInAir, X
	STA MP_PlayerQuicksand, X
	STA MP_PlayerCrouchTimer, X
	STA MP_PlayerFloatTimer, X
	RTS

; ----------------------------------------------------------------------------
; MP_UpdateAllCarriedPlayers (Phase 2 of MP_UpdateAllPlayers)
; Runs AFTER all free players (including carriers!) have moved this frame.
; Anchors every carried player, processes THEIR OWN controller for feet-kick
; visual resistance and sliding-window double-jump (2x A) escape, with ZERO leakage
; to carrier and ZERO independent movement!
; ----------------------------------------------------------------------------
MP_UpdateAllCarriedPlayers:
	; No reciprocal carry link means there is nothing to anchor or resist.
	; Keep the final slot mirror identical to the empty traversal.
	LDA MP_PlayerCarriedBy
	AND MP_PlayerCarriedBy + 1
	AND MP_PlayerCarriedBy + 2
	AND MP_PlayerCarriedBy + 3
	BPL MP_UCP_HaveLinks
	LDX MP_NumPlayers
	DEX
	STX MP_CurrentSlot
	RTS
MP_UCP_HaveLinks:
	LDX #$00
MP_UCP_Loop:
	CPX MP_NumPlayers
	BCC MP_UCP_CheckSlot
	RTS

MP_UCP_CheckSlot:
	STX MP_CurrentSlot
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_UCP_SkipNear
	LDY MP_PlayerCarriedBy, X
	BPL MP_UCP_ValidateCarrier
MP_UCP_SkipNear:
	JMP MP_UCP_Next

MP_UCP_ValidateCarrier:
	; Defensive reciprocal invariant check: carrier Y must be Alive & carrying X!
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_UCP_ForceDetach
	LDA MP_PlayerCarryKind, Y
	CMP #MP_CarryKind_Player
	BNE MP_UCP_ForceDetach
	LDA MP_PlayerCarriedSlot, Y
	CMP MP_CurrentSlot
	BEQ MP_UCP_ValidCarrier

MP_UCP_ForceDetach:
	JSR MP_ReleaseSlotCarryLinks_BankF
	JMP MP_UCP_Next

MP_UCP_ValidCarrier:
	; If carrier got hit mid-lift (PlayerState == ChangingSize while LiftTimer >= 2),
	; finish lifting target cleanly overhead instead of freezing them in carrier's chest!
	LDA MP_PlayerLiftTimer, X
	CMP #$02
	BCC MP_UCP_AfterMidLiftFix
	LDA MP_PlayerState, Y
	CMP #PlayerState_Lifting
	BEQ MP_UCP_AfterMidLiftFix
	LDA #$01
	STA MP_PlayerLiftTimer, X
MP_UCP_AfterMidLiftFix:
	; 1. Anchor position strictly to carrier Y
	JSR MP_AnchorCarriedPlayerPos

	; 2. Read ONLY carried player X's OWN controller!
	LDY MP_PlayerCtrlId, X
	LDA MP_PadHeld, Y
	STA MP_CarryScratch0 ; padHeld
	LDA MP_PadPress, Y
	STA MP_CarryScratch1 ; padPress

	; Update facing direction if carried player holds Left or Right
	LDA MP_CarryScratch0
	AND #ControllerInput_Right
	BEQ MP_UCP_CheckLeft
	LDA #$01
	STA MP_PlayerDirection, X
	BNE MP_UCP_SetKick
MP_UCP_CheckLeft:
	LDA MP_CarryScratch0
	AND #ControllerInput_Left
	BEQ MP_UCP_CheckJumpHold
	LDA #$00
	STA MP_PlayerDirection, X
	BEQ MP_UCP_SetKick
MP_UCP_CheckJumpHold:
	; Holding or pressing A also visibly kicks feet
	LDA MP_CarryScratch0
	ORA MP_CarryScratch1
	AND #ControllerInput_A
	BEQ MP_UCP_DecayKick

MP_UCP_SetKick:
	; Active resistance -> kick feet visibly every 4 frames!
	LDA #$06
	STA MP_PlayerResistAnim, X
	JMP MP_UCP_UpdateAnim

MP_UCP_DecayKick:
	LDA MP_PlayerResistAnim, X
	BEQ MP_UCP_IdlePose
	DEC MP_PlayerResistAnim, X
	BEQ MP_UCP_IdlePose

MP_UCP_UpdateAnim:
	; Alternate real SMB2 walk feet frames: 0 (Walk1) <-> 2 (Walk2)!
	; Upper body/head stays rock-steady overhead (bob suppressed in render.asm).
	INC MP_PlayerWalkCounter, X
	LDA MP_PlayerWalkCounter, X
	AND #$04
	BEQ MP_UCP_AnimWalk1
	LDA #$02 ; Walk2 / stride B
	BNE MP_UCP_StoreAnim
MP_UCP_AnimWalk1:
	LDA #$00 ; Walk1 / stride A
	BEQ MP_UCP_StoreAnim

MP_UCP_IdlePose:
	LDA #$00
	STA MP_PlayerWalkCounter, X
	LDA #SpriteAnimation_Standing ; $02 (calm idle feet)
MP_UCP_StoreAnim:
	STA MP_PlayerAnimFrame, X

	; 3. Sliding-window decay for double-jump (2x A) escape
	LDA MP_PlayerResistWin, X
	BEQ MP_UCP_CheckAPress
	DEC MP_PlayerResistWin, X
	BNE MP_UCP_CheckAPress
	; Window fully elapsed without a press -> reset count cleanly!
	LDA #$00
	STA MP_PlayerResistCount, X

MP_UCP_CheckAPress:
	; ONLY rising edge of A (bit 7 of MP_PadPress) counts — holding A NEVER escapes!
	BIT MP_CarryScratch1
	BMI MP_UCP_HandleAPress
	JMP MP_UCP_Next
MP_UCP_HandleAPress:

	; Trigger immediate visible foot kick burst on A press
	LDA #$0A
	STA MP_PlayerResistAnim, X

	; Sliding window in MP_EscapeHist[X*6 .. X*6+5]
	; Prune any timestamp with (MP_FrameTick - ts) >= MP_EscapeWindowFrames
	LDY MP_EscapeHistBase, X
	STY MP_CarryScratch0 ; write cursor
	STY MP_CarryScratch1 ; read cursor
	LDA MP_PlayerResistCount, X
	BEQ MP_UCP_AppendNow
	CMP #MP_EscapePressTarget
	BCC MP_UCP_PruneStart
	LDA #(MP_EscapePressTarget - 1)
MP_UCP_PruneStart:
	STA MP_CarryScratch2 ; entries left to check
	LDA #$00
	STA MP_PlayerResistCount, X ; will hold kept count

MP_UCP_PruneLoop:
	LDY MP_CarryScratch1
	LDA MP_FrameTick
	SEC
	SBC MP_EscapeHist, Y
	CMP MP_EscapeWindowFrames
	BCS MP_UCP_PruneDrop ; age >= window -> drop!
	; Keep valid entry
	LDA MP_EscapeHist, Y
	LDY MP_CarryScratch0
	STA MP_EscapeHist, Y
	INC MP_CarryScratch0
	INC MP_PlayerResistCount, X
MP_UCP_PruneDrop:
	INC MP_CarryScratch1
	DEC MP_CarryScratch2
	BNE MP_UCP_PruneLoop

MP_UCP_AppendNow:
	; Append current MP_FrameTick & refresh inactivity expiry timer
	LDY MP_CarryScratch0
	LDA MP_FrameTick
	STA MP_EscapeHist, Y
	INC MP_PlayerResistCount, X
	LDA MP_EscapeWindowFrames
	STA MP_PlayerResistWin, X

	; Did carried player double-jump (2 rising-edge A presses inside the sliding window)?
	LDA MP_PlayerResistCount, X
	CMP #MP_EscapePressTarget
	BCC MP_UCP_Next

	; --- ESCAPE BREAK FREE! ---
	; Atomically clear both sides, apply small upward hop, 30f recapture cooldown, 0 damage!
	JSR MP_ReleaseSlotCarryLinks_BankF
	LDX MP_CurrentSlot
	LDA #$FF
	STA MP_PlayerStandOn, X
	LDA #$00
	STA MP_PlayerXVel, X
	STA MP_PlayerXSub, X
	STA MP_PlayerYSub, X
	STA MP_PlayerCollision, X
	STA MP_PlayerDucking, X
	STA MP_PlayerState, X ; PlayerState_Normal
	STA MP_PlayerStateTimer, X
	STA MP_PlayerResistCount, X
	STA MP_PlayerResistWin, X
	STA MP_PlayerResistAnim, X
	LDA #$D8 ; clean small escape hop impulse!
	STA MP_PlayerYVel, X
	LDA #$01
	STA MP_PlayerInAir, X
	LDA #SpriteAnimation_Jumping
	STA MP_PlayerAnimFrame, X
	LDA #MP_RecaptureCooldown
	STA MP_PlayerRecapCooldown, X
	LDA #SoundEffect2_Jump
	STA SoundEffectQueue2

MP_UCP_Next:
	LDX MP_CurrentSlot
	INX
	JMP MP_UCP_Loop

; ----------------------------------------------------------------------------
; MP_ResolvePlayerLifts (Phase 3 of MP_UpdateAllPlayers)
; Atomically arbitrates voluntary B-press player-to-player lifts across all
; active slots in fairness-rotated order (MP_CollisionPickBias).
; Supports simultaneous independent pairs (P1->P2 and P3->P4) while forbidding
; self-carry, multi-carrier, recursive stacks, cycles, and same-frame double-lift.
; ----------------------------------------------------------------------------
MP_ResolvePlayerLifts:
	; A lift requires a B rising edge. Inactive pads may conservatively
	; trigger a traversal, but cannot suppress an assigned pad's edge.
	LDA MP_PadPress
	ORA MP_PadPress + 1
	ORA MP_PadPress + 2
	ORA MP_PadPress + 3
	AND #ControllerInput_B
	BNE MP_RPL_HavePress
	RTS
MP_RPL_HavePress:
	LDA MP_NumPlayers
	STA MP_CarryScratch2 ; outer remaining slots
	LDX MP_CollisionPickBias
	STX MP_CarryScratch0 ; candidate carrier C

MP_RPL_CarrierLoop:
	LDX MP_CarryScratch0 ; X = candidate carrier C

	; Reject non-requesting carriers before loading their state.
	LDY MP_PlayerCtrlId, X
	LDA MP_PadPress, Y
	AND #ControllerInput_B
	BEQ MP_RPL_SkipCarrier

	; Carrier C must be Alive, Normal, empty-handed, not carried, not ducking
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_RPL_SkipCarrier
	LDA MP_PlayerState, X
	BNE MP_RPL_SkipCarrier ; must be PlayerState_Normal (0)
	LDA MP_PlayerHoldingItem, X
	ORA MP_PlayerCarryKind, X
	ORA MP_PlayerDucking, X
	BNE MP_RPL_SkipCarrier
	LDA MP_PlayerCarriedBy, X
	BPL MP_RPL_SkipCarrier

	JMP MP_RPL_StartTargets
MP_RPL_SkipCarrier:
	JMP MP_RPL_NextCarrier

MP_RPL_StartTargets:
	; Scan candidate targets T = 0..MP_NumPlayers-1
	LDY #$00
MP_RPL_TargetLoop:
	CPY MP_NumPlayers
	BCS MP_RPL_SkipCarrier
	CPY MP_CarryScratch0
	BEQ MP_RPL_SkipTarget ; forbid self-carry!

	; Target T must be Alive, Normal, not carried, not carrying a player (no stacks/cycles!),
	; recapture cooldown == 0, not currently mid-throw projectile
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_RPL_SkipTarget
	LDA MP_PlayerState, Y
	BNE MP_RPL_SkipTarget
	LDA MP_PlayerCarriedBy, Y
	BPL MP_RPL_SkipTarget
	LDA MP_PlayerCarryKind, Y
	CMP #MP_CarryKind_Player
	BEQ MP_RPL_SkipTarget
	LDA MP_PlayerRecapCooldown, Y
	ORA MP_PlayerThrownTimer, Y
	BEQ MP_RPL_CheckProxX
MP_RPL_SkipTarget:
	JMP MP_RPL_NextTarget

MP_RPL_CheckProxX:
	; Reject the low-byte interval first. For horizontal levels, a
	; surviving negative low displacement requires high $FF, otherwise $00.
	; CMP reconstructs the low-byte subtraction borrow without recomputing it.
	LDA MP_PlayerXLo, X
	SEC
	SBC MP_PlayerXLo, Y
	CLC
	ADC #$12
	CMP #$25
	BCS MP_RPL_SkipTarget
	STA MP_CarryScratch1
	LDA IsHorizontalLevel
	BEQ MP_RPL_HorizVertLevel
	LDA MP_PlayerXLo, X
	CMP MP_PlayerXLo, Y
	LDA MP_PlayerXHi, X
	SBC MP_PlayerXHi, Y
	PHA
	LDA MP_CarryScratch1
	CMP #$12
	PLA
	BCS MP_RPL_XHiPositive
	CMP #$FF
	BNE MP_RPL_SkipTarget
	BEQ MP_RPL_HorizVertLevel
MP_RPL_XHiPositive:
	CMP #$00
	BNE MP_RPL_SkipTarget
MP_RPL_HorizVertLevel:

	; --- Vertical proximity check: dy = T.Y - C.Y (signed 16-bit) ---
	; If C grounded: dy in [-16, +28] -> (dy + 16) < 45 ($2D)
	; If C airborne: dy in [+8, +28]  -> (dy - 8)  < 21 ($15) (standing on T's head!)
	LDA MP_PlayerInAir, X
	BNE MP_RPL_AirCheckY

	; Grounded C: (T.Y - C.Y) + 16 in [0, 44]
	LDA MP_PlayerYLo, Y
	SEC
	SBC MP_PlayerYLo, X
	STA MP_CarryScratch1
	LDA MP_PlayerYHi, Y
	SBC MP_PlayerYHi, X
	PHA
	LDA MP_CarryScratch1
	CLC
	ADC #$10
	STA MP_CarryScratch1
	PLA
	ADC #$00
	BNE MP_RPL_SkipTarget2
	LDA MP_CarryScratch1
	CMP #$2D
	BCS MP_RPL_SkipTarget2
	BCC MP_RPL_MatchFound

MP_RPL_AirCheckY:
	; Airborne C (on T's head): (T.Y - C.Y) - 8 in [0, 20]
	LDA MP_PlayerYLo, Y
	SEC
	SBC MP_PlayerYLo, X
	STA MP_CarryScratch1
	LDA MP_PlayerYHi, Y
	SBC MP_PlayerYHi, X
	PHA
	LDA MP_CarryScratch1
	SEC
	SBC #$08
	STA MP_CarryScratch1
	PLA
	SBC #$00
	BNE MP_RPL_SkipTarget2
	LDA MP_CarryScratch1
	CMP #$15
	BCC MP_RPL_MatchFound
MP_RPL_SkipTarget2:
	JMP MP_RPL_NextTarget

MP_RPL_MatchFound:
	; If target T was holding a world object/enemy, drop it cleanly (0 destruction/duplication!)
	LDA MP_PlayerCarryKind, Y
	CMP #MP_CarryKind_Object
	BNE MP_RPL_CommitLift
	LDA MP_PlayerCarriedIdx, Y
	BMI MP_RPL_ClearTargetObj
	CMP #$09
	BCS MP_RPL_ClearTargetObj
	TAX ; X = world object slot
	LDA #$FF
	STA MP_ObjectOwner, X
	LDA #$00
	STA ObjectBeingCarriedTimer, X
	STA ObjectXVelocity, X
	LDA #$01
	STA ObjectProjectileTimer, X
	LDA #$E0
	STA ObjectYVelocity, X
	LDX MP_CarryScratch0 ; restore X = carrier C
MP_RPL_ClearTargetObj:
	LDA #$00
	STA MP_PlayerHoldingItem, Y
	STA MP_PlayerCarryKind, Y
	LDA #$FF
	STA MP_PlayerCarriedIdx, Y

MP_RPL_CommitLift:
	; Atomically establish reciprocal carry relation C -> T!
	LDA #MP_CarryKind_Player
	STA MP_PlayerCarryKind, X
	TYA
	STA MP_PlayerCarriedSlot, X
	LDA #$01
	STA MP_PlayerHoldingItem, X
	LDA #$FF
	STA MP_PlayerCarriedIdx, X
	STA MP_PlayerStandOn, X
	STA MP_PlayerStandOn, Y
	LDA #PlayerState_Lifting
	STA MP_PlayerState, X
	LDA #$00
	STA MP_PlayerStateTimer, X
	STA MP_PlayerXVel, X
	LDA #$08 ; PlayerLiftFrames[7]
	STA MP_PlayerAnimFrame, X

	; Initialize carried target T
	TXA
	STA MP_PlayerCarriedBy, Y
	LDA #$07
	STA MP_PlayerLiftTimer, Y
	LDA #$00
	STA MP_PlayerResistCount, Y
	STA MP_PlayerResistWin, Y
	STA MP_PlayerResistAnim, Y
	STA MP_PlayerDucking, Y
	STA MP_PlayerInAir, Y
	STA MP_PlayerThrownTimer, Y
	LDA #SpriteAnimation_Standing
	STA MP_PlayerAnimFrame, Y

	; Consume B bit in carrier's MP_PadPress so Bank 2-3 cannot also lift an enemy!
	STY MP_CarryScratch1 ; save T
	LDY MP_PlayerCtrlId, X
	LDA MP_PadPress, Y
	AND #($FF ^ ControllerInput_B)
	STA MP_PadPress, Y

	; Anchor T immediately to C (preserve MP_CarryScratch0 = carrier C across call!)
	LDY MP_CarryScratch0 ; Y = carrier C
	TYA
	PHA
	LDX MP_CarryScratch1 ; X = carried T
	JSR MP_AnchorCarriedPlayerPos
	PLA
	STA MP_CarryScratch0
	JMP MP_RPL_NextCarrier

MP_RPL_NextTarget:
	INY
	JMP MP_RPL_TargetLoop

MP_RPL_NextCarrier:
	DEC MP_CarryScratch2
	BEQ MP_RPL_Done
	LDX MP_CarryScratch0
	INX
	CPX MP_NumPlayers
	BCC MP_RPL_WrapOk
	LDX #$00
MP_RPL_WrapOk:
	STX MP_CarryScratch0
	JMP MP_RPL_CarrierLoop

MP_RPL_Done:
	RTS
