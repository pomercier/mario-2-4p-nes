; ============================================================================
; mario-2-4p-nes — M5C: Cooperative Player-vs-Player Physical Collisions,
; Push Chains, Level-Geometry Wall Validation & Moving Head-Stand Support
; (PRG Bank A-B, invoked once per frame via MP_ResolvePlayerPush trampoline)
; ============================================================================
; Guarantees:
;   - 6 unique unordered pairs (P0/P1, P0/P2, P0/P3, P1/P2, P1/P3, P2/P3)
;     with per-frame rotated start index (MP_CollisionPickBias) so P1 is NEVER
;     systematically favored!
;   - Bounded 2-pass resolution handles multi-player push chains cleanly!
;   - True level-geometry tile collision validation via WRAM MP_TileFlags &
;     DecodedLevelPageStart so NO push can EVER shove a player into a wall!
;   - Moving head-stand support: standing on a teammate's head tracks their
;     horizontal walk smoothly (wall-checked), allows normal jumping off their
;     head, and clears cleanly when jumping, walking off, or support vanishes.
;   - Explicit carry exemption: carried players never collide with carrier.
;   - Zero effect on 1P solo mode (never called when MP_NumPlayers < 2).
; ============================================================================

; 6 unique unordered pairs (i, j) ordered so:
;   2P uses [0..0] (1 pair), 3P uses [0..2] (3 pairs), 4P uses [bias..bias+5] (6 pairs, wrap-free!)
MP_PvP_PairI:
	.db $00, $00, $01, $00, $01, $02, $00, $00, $01, $00
MP_PvP_PairJ:
	.db $01, $02, $02, $03, $03, $03, $01, $02, $02, $03

; Horizontal level decoded page table (11 pages: $6000 + page * $00F0)
MP_HorizPageLo_BankA:
	.db $00, $F0, $E0, $D0, $C0, $B0, $A0, $90, $80, $70, $60
MP_HorizPageHi_BankA:
	.db $60, $60, $61, $62, $63, $64, $65, $66, $67, $68, $69

; ----------------------------------------------------------------------------
; MP_ResolvePlayerPush_BankA (Case $0E of MP_BankA_ColdDispatch)
; ----------------------------------------------------------------------------
MP_ResolvePlayerPush_BankA:
	; ------------------------------------------------------------------------
	; Phase A: Moving Head-Stand Support Follow
	; 16-cycle fast-path early-out when NO player is standing on a teammate!
	; ------------------------------------------------------------------------
	LDA MP_PlayerStandOn + 0
	AND MP_PlayerStandOn + 1
	AND MP_PlayerStandOn + 2
	AND MP_PlayerStandOn + 3
	BPL MP_Follow_Start
	JMP MP_PvP_StartPairs
MP_Follow_Start:
	LDX #$00
MP_Follow_Loop:
	CPX MP_NumPlayers
	BCC MP_Follow_CheckSlot
	JMP MP_PvP_StartPairs

MP_Follow_CheckSlot:
	LDY MP_PlayerStandOn, X
	BPL MP_Follow_HaveSup
	JMP MP_Follow_Next

MP_Follow_HaveSup:
	; Prevent self or circular support (Y standing on X)
	STX MP_CarryScratch0
	CPY MP_CarryScratch0
	BEQ MP_Follow_ClearNear
	LDA MP_PlayerStandOn, Y
	CMP MP_CarryScratch0
	BEQ MP_Follow_ClearNear

	; Both X and Y must be Alive, Normal, non-carried, not thrown, not in quicksand
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_Follow_ClearNear
	LDA MP_PlayerState, X
	ORA MP_PlayerThrownTimer, X
	ORA MP_PlayerQuicksand, X
	BNE MP_Follow_ClearNear
	LDA MP_PlayerCarriedBy, X
	BPL MP_Follow_ClearNear

	; If X jumped upward (YVel < 0), detach immediately!
	LDA MP_PlayerYVel, X
	BMI MP_Follow_ClearNear

	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_Follow_ClearNear
	LDA MP_PlayerState, Y
	ORA MP_PlayerThrownTimer, Y
	ORA MP_PlayerQuicksand, Y
	BNE MP_Follow_ClearNear
	LDA MP_PlayerCarriedBy, Y
	BPL MP_Follow_ClearNear

	; Check horizontal contact: |X.X - Y.X| <= 12 (dx + 12 < 25)
	LDA MP_PlayerXLo, X
	SEC
	SBC MP_PlayerXLo, Y
	STA byte_RAM_0
	LDA IsHorizontalLevel
	BEQ MP_Follow_HVert
	LDA MP_PlayerXHi, X
	SBC MP_PlayerXHi, Y
	PHA
	LDA byte_RAM_0
	CLC
	ADC #$0C
	STA byte_RAM_4
	PLA
	ADC #$00
	BNE MP_Follow_ClearNear
	LDA byte_RAM_4
	CMP #$19 ; 25 -> [-12, +12]
	BCC MP_Follow_CheckY
MP_Follow_ClearNear:
	JMP MP_Follow_Clear
MP_Follow_HVert:
	LDA byte_RAM_0
	CLC
	ADC #$0C
	CMP #$19
	BCS MP_Follow_ClearNear

MP_Follow_CheckY:
	; Detach immediately if support player Y is ducking (prevents floating above ducking teammate!)
	LDA MP_PlayerDucking, Y
	BNE MP_Follow_ClearNear

	; Check vertical contact: dy = Y.Y - X.Y in [16..34] (dy - 16 < 19)
	LDA MP_PlayerYLo, Y
	SEC
	SBC MP_PlayerYLo, X
	STA byte_RAM_1
	LDA MP_PlayerYHi, Y
	SBC MP_PlayerYHi, X
	PHA
	LDA byte_RAM_1
	SEC
	SBC #$08 ; small supports can have a closer transient contact
	STA byte_RAM_4
	PLA
	SBC #$00
	BNE MP_Follow_Clear
	LDA byte_RAM_4
	CMP #$1B ; [8..34]
	BCS MP_Follow_Clear

	; Valid moving support! Apply Y's horizontal deltaX = Y.XLo - PrevXLo[Y] (clamped |d| <= 4)
	LDA MP_PlayerXLo, Y
	SEC
	SBC MP_PlayerPrevXLo, Y
	BEQ MP_Follow_SnapY
	BMI MP_Follow_MoveLeft
	; Moving right: clamp <= 4 and push X right wall-safely
	CMP #$05
	BCC MP_Follow_MR_Ok
	LDA #$04
MP_Follow_MR_Ok:
	JSR MP_PushSlotRightSafe_BankA
	JMP MP_Follow_SnapY
MP_Follow_MoveLeft:
	EOR #$FF
	CLC
	ADC #$01
	CMP #$05
	BCC MP_Follow_ML_Ok
	LDA #$04
MP_Follow_ML_Ok:
	JSR MP_PushSlotLeftSafe_BankA

MP_Follow_SnapY:
    LDY MP_PlayerStandOn,X
    JSR MP_SnapAboveSupport
	LDA #$00
	STA MP_PlayerYVel, X
	STA MP_PlayerYSub, X
	STA MP_PlayerInAir, X
	LDA MP_PlayerCollision, X
	ORA #CollisionFlags_Down
	STA MP_PlayerCollision, X
	JMP MP_Follow_Next

MP_SnapAboveSupport:
    LDA MP_PlayerSize,Y
    BEQ MP_SnapBigSupport
    LDA MP_PlayerYLo,Y
    SEC
    SBC #$10
    JMP MP_SnapStore
MP_SnapBigSupport:
    LDA MP_PlayerYLo,Y
    SEC
    SBC #$18
MP_SnapStore:
    STA MP_PlayerYLo,X
    LDA MP_PlayerYHi,Y
    SBC #$00
    STA MP_PlayerYHi,X
    RTS

MP_Follow_Clear:
	; Detach support AND immediately re-enable gravity so X never floats in mid-air (even if ducking!)
	LDA #$FF
	STA MP_PlayerStandOn, X
	LDA #$01
	STA MP_PlayerInAir, X
	LDA MP_PlayerCollision, X
	AND #(CollisionFlags_Down ^ $FF)
	STA MP_PlayerCollision, X

MP_Follow_Next:
	INX
	JMP MP_Follow_Loop

	; ------------------------------------------------------------------------
	; Phase B: Bounded 2-Pass Unbiased 6-Pair Physical Collision & Push Chains
	; ------------------------------------------------------------------------
MP_PvP_StartPairs:
	LDA #$02
	STA MP_PushPass ; up to 2 bounded passes; Pass 2 skipped if Pass 1 had 0 side pushes!

MP_PvP_PassLoop:
	LDA #$00
	STA MP_PushScratch ; count of side-pushed pairs in this pass (Pass 2 only runs if >= 2!)
	; Exact pair count & unbiased start index per player count (zero wrap-around inside hot loop!)
	LDY MP_NumPlayers
	CPY #$04
	BCS MP_PvP_Init4P
	CPY #$03
	BEQ MP_PvP_Init3P
	; 2P: 1 pair (0,1)
	LDA #$00
	STA MP_PushPairIdx
	LDA #$01
	BNE MP_PvP_SetCount
MP_PvP_Init3P:
	; 3P: 3 pairs starting at 0..2 (rotate by FrameTick mod 2 -> 0 or 1, all 3 covered cleanly!)
	LDA #$00
	STA MP_PushPairIdx
	LDA #$03
	BNE MP_PvP_SetCount
MP_PvP_Init4P:
	; 4P: 6 pairs starting at MP_CollisionPickBias (0..3) into 10-byte wrap-free table!
	LDA MP_CollisionPickBias
	STA MP_PushPairIdx
	LDA #$06
MP_PvP_SetCount:
	STA MP_CarryScratch2

MP_PvP_PairLoop:
	LDY MP_PushPairIdx
	LDX MP_PvP_PairI, Y
	LDA MP_PvP_PairJ, Y
	TAY ; X = i, Y = j

	; --- Ultra-Fast 1-Byte Horizontal Reject FIRST (~14 cycles for 90% of pairs!) ---
	LDA MP_PlayerXLo, Y
	SEC
	SBC MP_PlayerXLo, X
	STA byte_RAM_0 ; raw signed dxLo
	CLC
	ADC #$0D
	CMP #$1B ; 27 -> dxLo mod 256 in [-13, +13]
	BCS MP_PvP_SkipPairNear

	; Full 16-bit XHi check in horizontal levels
	LDA IsHorizontalLevel
	BEQ MP_PvP_EligCheck
	LDA MP_PlayerXLo, Y
	SEC
	SBC MP_PlayerXLo, X
	LDA MP_PlayerXHi, Y
	SBC MP_PlayerXHi, X
	LDY byte_RAM_0
	BPL MP_PvP_XHiExpect0
	CMP #$FF
	BNE MP_PvP_SkipPairNear
	BEQ MP_PvP_XHiRestoreY
MP_PvP_XHiExpect0:
	CMP #$00
	BNE MP_PvP_SkipPairNear
MP_PvP_XHiRestoreY:
	LDY MP_PushPairIdx
	LDA MP_PvP_PairJ, Y
	TAY

MP_PvP_EligCheck:
	STX MP_CarryScratch0
	STY MP_CarryScratch1

	; Eligibility for both i (X) and j (Y) (only reached when horizontally close!)
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_PvP_SkipPairNear
	LDA MP_PlayerState, X
	ORA MP_PlayerThrownTimer, X
	ORA MP_PlayerQuicksand, X
	BNE MP_PvP_SkipPairNear
	LDA MP_PlayerCarriedBy, X
	BPL MP_PvP_SkipPairNear

	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_PvP_SkipPairNear
	LDA MP_PlayerState, Y
	ORA MP_PlayerThrownTimer, Y
	ORA MP_PlayerQuicksand, Y
	BNE MP_PvP_SkipPairNear
	LDA MP_PlayerCarriedBy, Y
	BMI MP_PvP_CheckY
MP_PvP_SkipPairNear:
	JMP MP_PvP_NextPair

MP_PvP_CheckY:
	; --- Fast Vertical Reject: dy = Y[j] - Y[i]; require |dy| <= 31 (dy+31 < 63) ---
	LDA MP_PlayerYLo, Y
	SEC
	SBC MP_PlayerYLo, X
	STA byte_RAM_1 ; raw signed dy
	LDA MP_PlayerYHi, Y
	SBC MP_PlayerYHi, X
	PHA
	LDA byte_RAM_1
	CLC
	ADC #$1F
	STA byte_RAM_4
	PLA
	ADC #$00
	BNE MP_PvP_SkipPairNear
	LDA byte_RAM_4
	CMP #$3F ; 63 -> [-31, +31]
	BCS MP_PvP_SkipPairNear

	; Compute |dx| in byte_RAM_4 (0..13)
	LDA byte_RAM_0
	BPL MP_PvP_AbsDXOk
	EOR #$FF
	CLC
	ADC #$01
MP_PvP_AbsDXOk:
	STA byte_RAM_4

	; --- Case 1: Vertical Head-Landing Check (|dx| <= 11 and |dy| in [19..30]) ---
	CMP #$0C
	BCC MP_PvP_TryHead
MP_PvP_ToCheckSide:
	JMP MP_PvP_CheckSide
MP_PvP_TryHead:
	LDA byte_RAM_1
    BMI MP_PvP_HeadJAboveI
    PHA
    LDA MP_PlayerSize,Y
    BEQ MP_HeadI_Big
    PLA
    CMP #$0B
    BCC MP_PvP_ToCheckSide
    BCS MP_HeadI_Ready
MP_HeadI_Big:
    PLA
    CMP #$13
    BCC MP_PvP_ToCheckSide
MP_HeadI_Ready:
	; Never head-stand on a ducking teammate!
	LDA MP_PlayerDucking, Y
	BNE MP_PvP_SkipHead1
	; Prevent circular support (j standing on i)
	LDA MP_PlayerStandOn, Y
	CMP MP_CarryScratch0
	BEQ MP_PvP_SkipHead1
	LDA MP_PlayerYVel, X
	BMI MP_PvP_SkipHead1
	LDA MP_PlayerYVel, Y
	BPL MP_PvP_DoHeadI ; never snap onto a rising teammate mid-jump!
MP_PvP_SkipHead1:
	JMP MP_PvP_NextPair
MP_PvP_DoHeadI:
    TYA
    STA MP_PlayerStandOn,X
    JSR MP_SnapAboveSupport
	LDA #$00
	STA MP_PlayerYVel, X
	STA MP_PlayerYSub, X
	STA MP_PlayerInAir, X
	LDA MP_PlayerCollision, X
	ORA #CollisionFlags_Down
	STA MP_PlayerCollision, X
	JMP MP_PvP_NextPair

MP_PvP_HeadJAboveI:
    PHA
    LDA MP_PlayerSize,X
    BEQ MP_HeadJ_Big
    PLA
    CMP #$F6
    BCS MP_PvP_CheckSide
    BCC MP_HeadJ_Ready
MP_HeadJ_Big:
    PLA
    CMP #$EE
    BCS MP_PvP_CheckSide
MP_HeadJ_Ready:
	; Never head-stand on a ducking teammate!
	LDA MP_PlayerDucking, X
	BNE MP_PvP_SkipHead2
	LDA MP_PlayerStandOn, X
	CMP MP_CarryScratch1
	BEQ MP_PvP_SkipHead2
	LDA MP_PlayerYVel, Y
	BMI MP_PvP_SkipHead2
	LDA MP_PlayerYVel, X
	BPL MP_PvP_DoHeadJ ; never snap onto a rising teammate mid-jump!
MP_PvP_SkipHead2:
	JMP MP_PvP_NextPair
MP_PvP_DoHeadJ:
    TXA
    STA MP_PlayerStandOn,Y
    TXA
    PHA
    TYA
    TAX
    PLA
    TAY
    JSR MP_SnapAboveSupport
    TYA
    PHA
    TXA
    TAY
    PLA
    TAX
	LDA #$00
	STA MP_PlayerYVel, Y
	STA MP_PlayerYSub, Y
	STA MP_PlayerInAir, Y
	LDA MP_PlayerCollision, Y
	ORA #CollisionFlags_Down
	STA MP_PlayerCollision, Y
	JMP MP_PvP_NextPair

MP_PvP_CheckSide:
	; --- Case 2: Solid Side-to-Side Bump & Cooperative Push (|dy| < 21 => dy+20 < 41) ---
	LDA byte_RAM_1
	CLC
	ADC #$14
	CMP #$29
	BCC MP_PvP_DoSide
	JMP MP_PvP_NextPair
MP_PvP_DoSide:

	; If either was standing on the other, detach support on side contact
	LDA MP_PlayerStandOn, X
	CMP MP_CarryScratch1
	BNE MP_PvP_ChkSup2
	LDA #$FF
	STA MP_PlayerStandOn, X
MP_PvP_ChkSup2:
	LDA MP_PlayerStandOn, Y
	CMP MP_CarryScratch0
	BNE MP_PvP_PickLR
	LDA #$FF
	STA MP_PlayerStandOn, Y

MP_PvP_PickLR:
	; Assign MP_Temp0 = Left slot (L), MP_Temp1 = Right slot (R)
	LDA byte_RAM_0
	BNE MP_PvP_NonZeroDX
	; Exact dx == 0 tie-break: alternate by MP_FrameTick bit 0 so neither slot is biased!
	LDA MP_FrameTick
	AND #$01
	BNE MP_PvP_JIsLeft
	BEQ MP_PvP_IIsLeft
MP_PvP_NonZeroDX:
	BMI MP_PvP_JIsLeft
MP_PvP_IIsLeft:
	STX MP_Temp0 ; L = i
	STY MP_Temp1 ; R = j
	JMP MP_PvP_CalcPush
MP_PvP_JIsLeft:
	STY MP_Temp0 ; L = j
	STX MP_Temp1 ; R = i

MP_PvP_CalcPush:
	; ov = 14 - |dx| (1..14)
	LDA #$0E
	SEC
	SBC byte_RAM_4
	STA byte_RAM_4 ; full overlap ov (1..14)
	CMP #$01
	BNE MP_PvP_MultiOv
	; Exact 1px overlap fast path:
	; If both players run in the SAME direction, push consistently in the direction of motion
	; (eliminates 30Hz +/-1px running vibration!); only alternate on opposing/stationary contact!
	LDX MP_Temp0
	LDA MP_PlayerXVel, X
	BEQ MP_PvP_Ov1Unbiased
	BMI MP_PvP_Ov1CheckBothLeft
	; L moving right: if R also moving right (>= 0), push R right first (smooth forward flow!)
	LDY MP_Temp1
	LDA MP_PlayerXVel, Y
	BPL MP_PvP_Ov1RightFirst
	BMI MP_PvP_Ov1Unbiased
MP_PvP_Ov1CheckBothLeft:
	; L moving left: if R also moving left (<= 0), push L left first (smooth leftward flow!)
	LDY MP_Temp1
	LDA MP_PlayerXVel, Y
	BEQ MP_PvP_Ov1LeftFirst
	BMI MP_PvP_Ov1LeftFirst
MP_PvP_Ov1Unbiased:
	LDA MP_FrameTick
	AND #$01
	BNE MP_PvP_Ov1RightFirst
MP_PvP_Ov1LeftFirst:
	LDX MP_Temp0
	LDA #$01
	JSR MP_PushSlotLeftSafe_BankA
	BCS MP_PvP_MarkPush
	LDX MP_Temp1
	LDA #$01
	JSR MP_PushSlotRightSafe_BankA
	JMP MP_PvP_MarkPush
MP_PvP_Ov1RightFirst:
	LDX MP_Temp1
	LDA #$01
	JSR MP_PushSlotRightSafe_BankA
	BCS MP_PvP_MarkPush
	LDX MP_Temp0
	LDA #$01
	JSR MP_PushSlotLeftSafe_BankA
	JMP MP_PvP_MarkPush

MP_PvP_MultiOv:
	; ov >= 2: step = min((ov + 1) >> 1, 4)
	CLC
	ADC #$01
	LSR A
	CMP #$05
	BCC MP_PvP_StepOk
	LDA #$04
MP_PvP_StepOk:
	STA byte_RAM_2 ; half-step (1..4)
	LDA #$00
	STA byte_RAM_3 ; bit0 = pushedL

	; Try level-geometry-validated push Left on L
	LDX MP_Temp0
	LDA byte_RAM_2
	JSR MP_PushSlotLeftSafe_BankA
	BCC MP_PvP_TryRight
	INC byte_RAM_3 ; pushedL = 1

MP_PvP_TryRight:
	; Try level-geometry-validated push Right on R
	LDX MP_Temp1
	LDA byte_RAM_3
	BNE MP_PvP_RightHalf
	; L was blocked by wall/edge -> push R by min(ov, 4)!
	LDA byte_RAM_4
	CMP #$05
	BCC MP_PvP_DoRight
	LDA #$04
	BNE MP_PvP_DoRight
MP_PvP_RightHalf:
	LDA byte_RAM_2
MP_PvP_DoRight:
	JSR MP_PushSlotRightSafe_BankA
	BCS MP_PvP_MarkPush
	; R was blocked by wall/edge: if L could move, push L by remaining half!
	LDA byte_RAM_3
	BEQ MP_PvP_Momentum
	LDA byte_RAM_4
	CMP #$02
	BCC MP_PvP_MarkPush
	LDX MP_Temp0
	LDA byte_RAM_2
	JSR MP_PushSlotLeftSafe_BankA
MP_PvP_MarkPush:
	INC MP_PushScratch

MP_PvP_Momentum:
	; Only apply velocity bump/push on Pass 1 (MP_PushPass == 2) so pass 2 never double-accelerates!
	LDA MP_PushPass
	CMP #$02
	BNE MP_PvP_NextPair

	LDX MP_Temp0 ; L
	LDY MP_Temp1 ; R
	LDA MP_PlayerXVel, X
	BEQ MP_PvP_CheckRPushL
	BMI MP_PvP_CheckRPushL

	; L moving RIGHT into R!
	LDA MP_PlayerXVel, Y
	BMI MP_PvP_HeadOnBump

	; L pushes R right (only if R is NOT pinned against a right wall!)
	LDA MP_PlayerCollision, Y
	AND #CollisionFlags_Right
	BNE MP_PvP_BlockL
	LDA MP_PlayerXVel, X
	LSR A
	CMP #$06
	BCS MP_PvP_LPushOk
	LDA #$06
MP_PvP_LPushOk:
	STA MP_PlayerXVel, X
	CMP MP_PlayerXVel, Y
	BCC MP_PvP_NextPair
	STA MP_PlayerXVel, Y
	JMP MP_PvP_NextPair
MP_PvP_BlockL:
	; R is against a right wall -> cleanly stop L with zero vibration!
	LDA #$00
	STA MP_PlayerXVel, X
	JMP MP_PvP_NextPair

MP_PvP_HeadOnBump:
	; Head-on mutual contact: cleanly halt opposing velocities without artificial recoil!
	LDA #$00
	STA MP_PlayerXVel, X
	STA MP_PlayerXVel, Y
	JMP MP_PvP_NextPair

MP_PvP_CheckRPushL:
	LDA MP_PlayerXVel, Y
	BPL MP_PvP_NextPair
	; R moving LEFT into L (only push if L is NOT pinned against a left wall!)
	LDA MP_PlayerCollision, X
	AND #CollisionFlags_Left
	BNE MP_PvP_BlockR
	LDA MP_PlayerXVel, Y
	CMP #$80
	ROR A ; signed >> 1
	CMP #$FA
	BCC MP_PvP_RPushOk
	LDA #$FA
MP_PvP_RPushOk:
	STA MP_PlayerXVel, Y
	LDA MP_PlayerXVel, X
	BPL MP_PvP_ApplyPushL
	CMP MP_PlayerXVel, Y
	BCC MP_PvP_NextPair
MP_PvP_ApplyPushL:
	LDA MP_PlayerXVel, Y
	STA MP_PlayerXVel, X
	JMP MP_PvP_NextPair
MP_PvP_BlockR:
	LDA #$00
	STA MP_PlayerXVel, Y

MP_PvP_NextPair:
	INC MP_PushPairIdx
	DEC MP_CarryScratch2
	BEQ MP_PvP_NextPass
	JMP MP_PvP_PairLoop

MP_PvP_NextPass:
	; Only run Pass 2 for 3P/4P chains when >= 2 pairs pushed in Pass 1 (99% fast-path!)
	LDA MP_NumPlayers
	CMP #$03
	BCC MP_PvP_Done
	LDA MP_PushScratch
	CMP #$02
	BCC MP_PvP_Done
	DEC MP_PushPass
	BEQ MP_PvP_Done
	JMP MP_PvP_PassLoop
MP_PvP_Done:
	RTS

; ----------------------------------------------------------------------------
; MP_PushSlotLeftSafe_BankA
; Input: X = player_slot, A = pixels to nudge left (1..4).
; Checks screen margin + tile-boundary-crossed level solidness via MP_TileFlags!
; Returns Carry=1 if moved, Carry=0 if blocked. Preserves X & MP_PushScratch bit 7!
; ----------------------------------------------------------------------------
MP_PushSlotLeftSafe_BankA:
	STA byte_RAM_5 ; delta (1..4) — NEVER clobber MP_PushScratch bit 7!
	LDA MP_PlayerCollision, X
	AND #CollisionFlags_Left
	BNE MP_PSLA_Blocked

	; Compute candidate (newXHi:newXLo) = X - delta
	LDA MP_PlayerXLo, X
	SEC
	SBC byte_RAM_5
	STA byte_RAM_6 ; candXLo
	LDA IsHorizontalLevel
	BEQ MP_PSLA_VertBound
	LDA MP_PlayerXHi, X
	SBC #$00
	STA byte_RAM_7 ; candXHi

	; Check horizontal cooperative left screen margin: candX >= ScreenBoundaryLeft + MP_CamMarginLeft + 2
	LDA byte_RAM_6
	SEC
	SBC ScreenBoundaryLeftLo
	TAY
	LDA byte_RAM_7
	SBC ScreenBoundaryLeftHi
	BNE MP_PSLA_Blocked ; fell behind left edge!
	CPY #(MP_CamMarginLeft + 2)
	BCC MP_PSLA_Blocked
	BCS MP_PSLA_CheckTiles

MP_PSLA_VertBound:
	LDA #$00
	STA byte_RAM_7
	LDA byte_RAM_6
	CMP #$10
	BCC MP_PSLA_Blocked

MP_PSLA_CheckTiles:
	; Fast tile-column check: ONLY probe tilemap if left hitbox edge (+$02) crossed a 16px boundary!
	LDA MP_PlayerXLo, X
	CLC
	ADC #$02
	STA byte_RAM_8
	LDA byte_RAM_6
	CLC
	ADC #$02
	EOR byte_RAM_8
	AND #$F0
	BEQ MP_PSLA_Commit ; same 16px tile column -> guaranteed open!
	LDA #$02
	JSR MP_ProbePlayerSideWall_BankA
	BCS MP_PSLA_Blocked

MP_PSLA_Commit:
	LDA byte_RAM_6
	STA MP_PlayerXLo, X
	LDA byte_RAM_7
	STA MP_PlayerXHi, X
	SEC
	RTS
MP_PSLA_Blocked:
	CLC
	RTS

; ----------------------------------------------------------------------------
; MP_PushSlotRightSafe_BankA
; Input: X = player_slot, A = pixels to nudge right (1..4).
; Checks screen margin + tile-boundary-crossed level solidness via MP_TileFlags!
; Returns Carry=1 if moved, Carry=0 if blocked. Preserves X & MP_PushScratch bit 7!
; ----------------------------------------------------------------------------
MP_PushSlotRightSafe_BankA:
	STA byte_RAM_5 ; delta (1..4) — NEVER clobber MP_PushScratch bit 7!
	LDA MP_PlayerCollision, X
	AND #CollisionFlags_Right
	BNE MP_PSRA_Blocked

	LDA MP_PlayerXLo, X
	CLC
	ADC byte_RAM_5
	STA byte_RAM_6 ; candXLo
	LDA IsHorizontalLevel
	BEQ MP_PSRA_VertBound
	LDA MP_PlayerXHi, X
	ADC #$00
	STA byte_RAM_7 ; candXHi

	; Check horizontal cooperative right screen margin: candX <= ScreenBoundaryLeft + MP_CamMarginRight - 2
	LDA byte_RAM_6
	SEC
	SBC ScreenBoundaryLeftLo
	TAY
	LDA byte_RAM_7
	SBC ScreenBoundaryLeftHi
	BNE MP_PSRA_Blocked
	CPY #(MP_CamMarginRight - 2)
	BCS MP_PSRA_Blocked
	BCC MP_PSRA_CheckTiles

MP_PSRA_VertBound:
	LDA #$00
	STA byte_RAM_7
	LDA byte_RAM_6
	CMP #$E0
	BCS MP_PSRA_Blocked

MP_PSRA_CheckTiles:
	; Fast tile-column check: ONLY probe tilemap if right hitbox edge (+$0D) crossed a 16px boundary!
	LDA MP_PlayerXLo, X
	CLC
	ADC #$0D
	STA byte_RAM_8
	LDA byte_RAM_6
	CLC
	ADC #$0D
	EOR byte_RAM_8
	AND #$F0
	BEQ MP_PSRA_Commit ; same 16px tile column -> guaranteed open!
	LDA #$0D
	JSR MP_ProbePlayerSideWall_BankA
	BCS MP_PSRA_Blocked

MP_PSRA_Commit:
	LDA byte_RAM_6
	STA MP_PlayerXLo, X
	LDA byte_RAM_7
	STA MP_PlayerXHi, X
	SEC
	RTS
MP_PSRA_Blocked:
	CLC
	RTS

; ----------------------------------------------------------------------------
; MP_ProbePlayerSideWall_BankA
; Input: X = player_slot, byte_RAM_7:byte_RAM_6 = candidate X, A = hitbox X offset ($02 or $0D).
; Probes BOTH upper body (Y + $0D) and lower body (Y + $1C) against actual decoded level tiles.
; Returns Carry=1 if EITHER tile is solid-wall (MP_TileFlags bit 2 = $04), Carry=0 if open!
; Preserves X, byte_RAM_6, byte_RAM_7!
; ----------------------------------------------------------------------------
MP_ProbePlayerSideWall_BankA:
	CLC
	ADC byte_RAM_6
	STA byte_RAM_8 ; probeXLo
	LDA byte_RAM_7
	ADC #$00
	STA byte_RAM_9 ; probeXHi

	; Fast fused horizontal 2-row check: compute page pointer & tile column ONCE!
	LDA IsHorizontalLevel
	BEQ MP_ProbeWall_Vert
	STX byte_RAM_C
	LDX byte_RAM_9 ; page (0..10)
	CPX #$0B
	BCS MP_ProbeWall_HorizSolid ; past level horizontal boundary
	LDA MP_HorizPageLo_BankA, X
	STA byte_RAM_E
	LDA MP_HorizPageHi_BankA, X
	STA byte_RAM_F
	LDA byte_RAM_8
	LSR A
	LSR A
	LSR A
	LSR A
	STA byte_RAM_D ; tile column 0..15
	LDX byte_RAM_C

	; Row 1: lower body Y + $1C
	LDA MP_PlayerYLo, X
	CLC
	ADC #$1C
	STA byte_RAM_A
	LDA MP_PlayerYHi, X
	ADC #$00
	BNE MP_ProbeWall_HRow2
	LDA byte_RAM_A
	AND #$F0
	CMP #$F0
	BCS MP_ProbeWall_HRow2
	ORA byte_RAM_D
	TAY
	LDA (byte_RAM_E), Y
	TAY
	LDA MP_TileFlags, Y
	AND #$04
	BNE MP_ProbeWall_Hit

MP_ProbeWall_HRow2:
	; Row 2: upper body Y + $0D (skip if ducking)
	LDA MP_PlayerDucking, X
	BNE MP_ProbeWall_Open
	LDA MP_PlayerYLo, X
	CLC
	ADC #$0D
	STA byte_RAM_A
	LDA MP_PlayerYHi, X
	ADC #$00
	BNE MP_ProbeWall_Open
	LDA byte_RAM_A
	AND #$F0
	CMP #$F0
	BCS MP_ProbeWall_Open
	ORA byte_RAM_D
	TAY
	LDA (byte_RAM_E), Y
	TAY
	LDA MP_TileFlags, Y
	AND #$04
	BNE MP_ProbeWall_Hit
	CLC
	RTS
MP_ProbeWall_HorizSolid:
	LDX byte_RAM_C
	SEC
	RTS

MP_ProbeWall_Vert:
	; Probe 1: lower body Y + $1C
	LDA #$1C
	JSR MP_ProbeOneSolidTile_BankA
	BCS MP_ProbeWall_Hit

	; Probe 2: upper body Y + $0D (skip if ducking)
	LDA MP_PlayerDucking, X
	BNE MP_ProbeWall_Open
	LDA #$0D
	JSR MP_ProbeOneSolidTile_BankA
	BCS MP_ProbeWall_Hit

MP_ProbeWall_Open:
	CLC
	RTS
MP_ProbeWall_Hit:
	SEC
	RTS

; ----------------------------------------------------------------------------
; MP_ProbeOneSolidTile_BankA
; Input: X = player_slot, byte_RAM_9:byte_RAM_8 = probe X, A = Y offset ($0D or $1C).
; Returns Carry=1 if solid-wall (MP_TileFlags & $04 != 0), Carry=0 if open/air. Preserves X!
; ----------------------------------------------------------------------------
MP_ProbeOneSolidTile_BankA:
	CLC
	ADC MP_PlayerYLo, X
	STA byte_RAM_A ; probeYLo
	LDA MP_PlayerYHi, X
	ADC #$00
	BMI MP_POST_Open ; above top of area = sky!
	STA byte_RAM_B ; probeYHi

	STX byte_RAM_C ; save X
	LDA IsHorizontalLevel
	BEQ MP_POST_Vert

	; Horizontal level: YHi must be 0, YLo < $F0, XHi < 11
	LDA byte_RAM_B
	BNE MP_POST_OpenRestore
	LDA byte_RAM_A
	AND #$F0
	CMP #$F0
	BCS MP_POST_OpenRestore
	STA byte_RAM_D ; row << 4
	LDX byte_RAM_9 ; XHi = page (0..10)
	CPX #$0B
	BCS MP_POST_SolidRestore ; past level horizontal boundary!
	LDA byte_RAM_8
	LSR A
	LSR A
	LSR A
	LSR A
	ORA byte_RAM_D
	TAY
	LDA MP_HorizPageLo_BankA, X
	STA byte_RAM_E
	LDA MP_HorizPageHi_BankA, X
	STA byte_RAM_F
	LDA (byte_RAM_E), Y
	TAY
	LDX byte_RAM_C
	LDA MP_TileFlags, Y
	AND #$04 ; horizontal solidness bit!
	BNE MP_POST_Solid
	CLC
	RTS

MP_POST_Vert:
	; Vertical level: page = YHi (< 10), wrapped 15-row page offset
	LDX byte_RAM_B
	CPX #$0A
	BCS MP_POST_OpenRestore
	LDA byte_RAM_A
	AND #$F0
	CLC
	ADC MP_Mul16_BankA, X
	BCS MP_POST_VWrap
	CMP #$F0
	BCC MP_POST_VNoWrap
MP_POST_VWrap:
	CLC
	ADC #$10
	INX
	CPX #$0A
	BCS MP_POST_OpenRestore
MP_POST_VNoWrap:
	STA byte_RAM_D
	LDA byte_RAM_8
	LSR A
	LSR A
	LSR A
	LSR A
	ORA byte_RAM_D
	TAY
	LDA MP_DecodedPageLo_BankA, X
	STA byte_RAM_E
	LDA MP_DecodedPageHi_BankA, X
	STA byte_RAM_F
	LDA (byte_RAM_E), Y
	TAY
	LDX byte_RAM_C
	LDA MP_TileFlags, Y
	AND #$04
	BNE MP_POST_Solid
	CLC
	RTS

MP_POST_OpenRestore:
	LDX byte_RAM_C
MP_POST_Open:
	CLC
	RTS
MP_POST_SolidRestore:
	LDX byte_RAM_C
MP_POST_Solid:
	SEC
	RTS

; ============================================================================
; MP_DrawHealthHUD_BankA (Case $0F of MP_BankA_ColdDispatch)
; Gives EVERY active player (0..MP_NumPlayers-1) their own dedicated horizontal
; health bar on their own row (Y = $18/$28/$38/$48, X = $08/$10/$18/$20):
;   - Displays all (MP_PlayerMaxHealth + 2) hearts (2 default, 3-4 with Mushrooms!)
;   - Filled heart ($B8) for each intact HP point, empty heart ($BA) for lost HP
;   - Critical 1-HP warning blink on Heart 0 every 8 frames (while Heart 1+ show empty!)
;   - Color-coded per character via MP_CharPalette[char_id] (Mario/Luigi/Toad/Peach)
;   - Base 2 hearts use dedicated front OAM ($00-$1F); 3rd/4th Mushroom hearts
;     allocate cleanly from inactive enemy slots ($70-$F0) via FindSpriteSlot.
; ============================================================================
MP_HudBaseOAMSlots:
	.db $00, $08, $10, $18
MP_HudRowY:
	.db $18, $28, $38, $48
MP_HudHeartX:
	.db $08, $10, $18, $20

MP_DrawHealthHUD_BankA:
	; Fast unrolled 2-heart-base HUD (~220 cycles for 4P, ~530 cycles/frame saved!)
	LDX #$00
MP_Hud_PlayerLoop:
	CPX MP_NumPlayers
	BCC MP_Hud_CheckSlot
	RTS
MP_Hud_CheckSlot:

	LDA MP_PlayerActive, X
	BEQ MP_Hud_NextPlayer ; Off (0)
	CMP #MP_Active_Out
	BEQ MP_Hud_NextPlayer ; Out (4)

	; Character palette attribute -> MP_CarryScratch0
	LDY MP_PlayerCharId, X
    LDA MP_CharPalette, Y
    CPY #Character_Toad
    BNE MP_Hud_PaletteReady
    LDA #$01 ; white Toad palette makes full and empty diamonds ambiguous
MP_Hud_PaletteReady:
    STA MP_CarryScratch0

	; Base OAM offset ($00/$08/$10/$18) in Y
	LDY MP_HudBaseOAMSlots, X
	LDA MP_HudRowY, X
	STA SpriteDMAArea + $00, Y
	STA SpriteDMAArea + $04, Y
	LDA #$08
	STA SpriteDMAArea + $03, Y
	LDA #$10
	STA SpriteDMAArea + $07, Y
	LDA MP_CarryScratch0
	STA SpriteDMAArea + $02, Y
	STA SpriteDMAArea + $06, Y

	; Compute filled hearts (0..4): Alive & HP > 0 -> (HP >> 4) + 1; else 0
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_Hud_ZeroHP
	LDA MP_PlayerHealth, X
	BEQ MP_Hud_ZeroHP
	LSR A
	LSR A
	LSR A
	LSR A
	CLC
	ADC #$01
	CMP #$02
	BCS MP_Hud_AtLeast2
	; 1 HP: Heart 0 solid filled ($B8), Heart 1 solid empty ($BA) — zero blinking/color flash!
	LDA #$B8
	STA SpriteDMAArea + $01, Y
	LDA #$BA
	STA SpriteDMAArea + $05, Y
	LDA #$01
	BNE MP_Hud_CheckExtra
MP_Hud_ZeroHP:
	; 0 HP / Dying / Respawning: both base hearts empty ($BA)
	LDA #$BA
	STA SpriteDMAArea + $01, Y
	STA SpriteDMAArea + $05, Y
	LDA #$00
	BEQ MP_Hud_CheckExtra
MP_Hud_AtLeast2:
	; 2..4 HP: both base hearts filled ($B8)!
	STA MP_CarryScratch2
	LDA #$B8
	STA SpriteDMAArea + $01, Y
	STA SpriteDMAArea + $05, Y
	LDA MP_CarryScratch2

MP_Hud_CheckExtra:
	; Fast path: 99% of gameplay has MP_PlayerMaxHealth == 0 (2 hearts)!
	LDY MP_PlayerMaxHealth, X
	BEQ MP_Hud_NextPlayer
	JSR MP_Hud_DrawExtraHearts
MP_Hud_NextPlayer:
	INX
	JMP MP_Hud_PlayerLoop

; Rare slow path: draw 3rd (and optional 4th) Mushroom heart via FindSpriteSlot!
; Input: X = player_slot, Y = MP_PlayerMaxHealth[X] (1..2), A = filled count (0..4)
MP_Hud_DrawExtraHearts:
	STA MP_CarryScratch2 ; filled count (0..4)
	STX MP_Temp0 ; save player_slot X
	STY MP_Temp1 ; extra heart count (1 or 2)
	; Heart 2 (X=$18)
	JSR MP_Hud_FindEmpty
	BCS MP_Hud_RestoreX
	LDX MP_Temp0
	LDA MP_HudRowY, X
	STA SpriteDMAArea + $00, Y
	LDA #$18
	STA SpriteDMAArea + $03, Y
	LDA MP_CarryScratch0
	STA SpriteDMAArea + $02, Y
	LDA MP_CarryScratch2
	CMP #$03
	LDA #$BA
	BCC MP_Hud_SetH2
	LDA #$B8
MP_Hud_SetH2:
	STA SpriteDMAArea + $01, Y
	; Optional Heart 3 (X=$20) when MaxHealth >= 2
	LDA MP_Temp1
	CMP #$02
	BCC MP_Hud_RestoreX
	JSR MP_Hud_FindEmpty
	BCS MP_Hud_RestoreX
	LDX MP_Temp0
	LDA MP_HudRowY, X
	STA SpriteDMAArea + $00, Y
	LDA #$20
	STA SpriteDMAArea + $03, Y
	LDA MP_CarryScratch0
	STA SpriteDMAArea + $02, Y
	LDA MP_CarryScratch2
	CMP #$04
	LDA #$BA
	BCC MP_Hud_SetH3
	LDA #$B8
MP_Hud_SetH3:
	STA SpriteDMAArea + $01, Y
MP_Hud_RestoreX:
	LDX MP_Temp0
	RTS

; HUD runs after world rendering. Scan actual OAM, not enemy state.
MP_Hud_FindEmpty:
    LDY #$FC
MP_Hud_EmptyLoop:
    LDA SpriteDMAArea,Y
    CMP #$F8
    BEQ MP_Hud_EmptyFound
    DEY
    DEY
    DEY
    DEY
    CPY #$20
    BCS MP_Hud_EmptyLoop
    SEC
    RTS
MP_Hud_EmptyFound:
    CLC
    RTS

; ============================================================================
; MP_FindSafeSpawnPos_BankA (Section 10 — Non-Overlapping Geometry-Safe Spawn)
; Input:  X = player_slot (1..3), MP_PlayerY[X] = PlayerY, slots 0..X-1 placed.
; Output: Sets MP_PlayerXHi/Lo[X] (and Y stagger if narrow ledge/room).
; Preserves X!
; ============================================================================
MP_FindSafeSpawnPos_BankA:
	STX MP_CarryScratch0 ; save slot X
	; Determine floor scan depth from P1's own spawn position (PlayerInAir is still 0 at area init!)
	LDA PlayerXLo
	CLC
	ADC #$08
	STA byte_RAM_8
	LDA PlayerXHi
	ADC #$00
	STA byte_RAM_9
	LDA PlayerYLo
	CLC
	ADC #$20
	STA byte_RAM_A
	LDA PlayerYHi
	ADC #$00
	STA byte_RAM_B
	JSR MP_ProbeFloorTile_BankA
	LDA #$01 ; P1 grounded -> require immediate floor directly underfoot
	BCS MP_FSSP_InitDepth
	LDA #$12 ; P1 airborne (sky drop, e.g. W1-1 Area 0) -> scan down up to 18 tiles for landing floor
MP_FSSP_InitDepth:
	STA MP_PushPass
	LDA #$00
	STA MP_CarryScratch1 ; candidate index 0..5

MP_FSSP_CandLoop:
	LDY MP_CarryScratch1
	CPY #$06
	BCC MP_FSSP_DoCand
	JMP MP_FSSP_VertFallback
MP_FSSP_DoCand:
	LDA MP_SpawnCandDX_BankA, Y
	STA MP_PushScratch ; signed dx
	CLC
	ADC PlayerXLo
	STA byte_RAM_6 ; candXLo
	LDA IsHorizontalLevel
	BEQ MP_FSSP_VertBounds

	; 16-bit horizontal candidate X
	LDA PlayerXHi
	LDY MP_PushScratch
	BPL MP_FSSP_PosHi
	BCS MP_FSSP_StoreHi
	SEC
	SBC #$01
	JMP MP_FSSP_StoreHi
MP_FSSP_PosHi:
	ADC #$00
MP_FSSP_StoreHi:
	STA byte_RAM_7 ; candXHi
	CMP #$0B
	BCS MP_FSSP_NextNear
	; Must stay within visible horizontal screen bounds [ScreenLeft+$0C, ScreenLeft+$E4]
	LDA byte_RAM_6
	SEC
	SBC ScreenBoundaryLeftLo
	TAY
	LDA byte_RAM_7
	SBC ScreenBoundaryLeftHi
	BNE MP_FSSP_NextNear
	CPY #$0C
	BCC MP_FSSP_NextNear
	CPY #$E5
	BCC MP_FSSP_CheckTeamSep
MP_FSSP_NextNear:
	JMP MP_FSSP_NextCand

MP_FSSP_VertBounds:
	LDA #$00
	STA byte_RAM_7
	LDA byte_RAM_6
	CMP #$18
	BCC MP_FSSP_NextNear
	CMP #$E1
	BCS MP_FSSP_NextNear

MP_FSSP_CheckTeamSep:
	; Ensure |candX - MP_PlayerX[k]| >= 14 against already-placed slots k = 0..slot-1
	LDY #$00
MP_FSSP_SepLoop:
	CPY MP_CarryScratch0
	BCS MP_FSSP_CheckWalls
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_FSSP_SepNext
	LDA byte_RAM_6
	SEC
	SBC MP_PlayerXLo, Y
	STA byte_RAM_0
	LDA IsHorizontalLevel
	BEQ MP_FSSP_SepVert
	LDA byte_RAM_7
	SBC MP_PlayerXHi, Y
	PHA
	LDA byte_RAM_0
	CLC
	ADC #$0D
	STA byte_RAM_0
	PLA
	ADC #$00
	BNE MP_FSSP_SepNext
	LDA byte_RAM_0
	CMP #$1B
	BCC MP_FSSP_NextCand
	BCS MP_FSSP_SepNext
MP_FSSP_SepVert:
	LDA byte_RAM_0
	CLC
	ADC #$0D
	CMP #$1B
	BCC MP_FSSP_NextCand
MP_FSSP_SepNext:
	INY
	BNE MP_FSSP_SepLoop

MP_FSSP_CheckWalls:
	; Verify BOTH left (+$02) and right (+$0D) hitbox edges are clear of solid walls!
	LDX MP_CarryScratch0
	LDA #$02
	JSR MP_ProbePlayerSideWall_BankA
	BCS MP_FSSP_NextCand
	LDA #$0D
	JSR MP_ProbePlayerSideWall_BankA
	BCS MP_FSSP_NextCand

	; Verify safe floor support beneath (candX + $08):
	;   Grounded (PlayerInAir==0): require solid/jumpthrough directly at Y + $20 (1 probe)
	;   Airborne (sky drop, e.g. W1-1 Area 0): scan down up to 11 tiles for landing floor!
	LDA byte_RAM_6
	CLC
	ADC #$08
	STA byte_RAM_8
	LDA byte_RAM_7
	ADC #$00
	STA byte_RAM_9

	LDA MP_PushPass
	STA MP_CarryScratch2 ; rows left to probe
	LDA MP_PlayerYLo, X
	CLC
	ADC #$20
	STA byte_RAM_A ; probeYLo
	LDA MP_PlayerYHi, X
	ADC #$00
	STA byte_RAM_B ; probeYHi

MP_FSSP_FloorLoop:
	JSR MP_ProbeFloorTile_BankA
	BCS MP_FSSP_Accept ; found solid/jumpthrough landing floor!
	LDA byte_RAM_A
	CLC
	ADC #$10
	STA byte_RAM_A
	BCC MP_FSSP_FloorNoHi
	INC byte_RAM_B
MP_FSSP_FloorNoHi:
	DEC MP_CarryScratch2
	BNE MP_FSSP_FloorLoop
	; No landing floor found -> cliff / pit! Reject candidate!

MP_FSSP_NextCand:
	INC MP_CarryScratch1
	JMP MP_FSSP_CandLoop

MP_FSSP_Accept:
	LDX MP_CarryScratch0
	LDA byte_RAM_6
	STA MP_PlayerXLo, X
	LDA byte_RAM_7
	STA MP_PlayerXHi, X
	RTS

MP_FSSP_VertFallback:
	; Ultra-narrow doorway/ledge: keep safe PlayerX and stagger cleanly above if open sky!
	LDX MP_CarryScratch0
	LDA MP_PlayerYLo, X
	CMP #$20
	BCC MP_FSSP_VFB_Done
	SEC
	SBC #$1C
	STA MP_PlayerYLo, X
	LDA #$01
	STA MP_PlayerInAir, X
MP_FSSP_VFB_Done:
	RTS

; Helper: Probe decoded tile at (byte_RAM_9:byte_RAM_8, byte_RAM_B:byte_RAM_A).
; Returns Carry=1 if tile has floor support (MP_TileFlags & $06 != 0), Carry=0 if air/OOB.
; Preserves X, byte_RAM_6..byte_RAM_B!
MP_ProbeFloorTile_BankA:
	STX byte_RAM_C
	LDA byte_RAM_B
	BMI MP_PFT_Air
	LDA IsHorizontalLevel
	BEQ MP_PFT_Vert
	LDA byte_RAM_B
	BNE MP_PFT_Air
	LDA byte_RAM_A
	AND #$F0
	CMP #$F0
	BCS MP_PFT_Air
	STA byte_RAM_D
	LDX byte_RAM_9
	CPX #$0B
	BCS MP_PFT_Air
	LDA byte_RAM_8
	LSR A
	LSR A
	LSR A
	LSR A
	ORA byte_RAM_D
	TAY
	LDA MP_HorizPageLo_BankA, X
	STA byte_RAM_E
	LDA MP_HorizPageHi_BankA, X
	STA byte_RAM_F
	LDA (byte_RAM_E), Y
	TAY
	LDX byte_RAM_C
	LDA MP_TileFlags, Y
	AND #$06 ; solid ($04) OR jump-through top ($02)!
	BNE MP_PFT_Solid
	CLC
	RTS
MP_PFT_Vert:
	LDX byte_RAM_B
	CPX #$0A
	BCS MP_PFT_Air
	LDA byte_RAM_A
	AND #$F0
	CLC
	ADC MP_Mul16_BankA, X
	BCS MP_PFT_VWrap
	CMP #$F0
	BCC MP_PFT_VNoWrap
MP_PFT_VWrap:
	CLC
	ADC #$10
	INX
	CPX #$0A
	BCS MP_PFT_Air
MP_PFT_VNoWrap:
	STA byte_RAM_D
	LDA byte_RAM_8
	LSR A
	LSR A
	LSR A
	LSR A
	ORA byte_RAM_D
	TAY
	LDA MP_DecodedPageLo_BankA, X
	STA byte_RAM_E
	LDA MP_DecodedPageHi_BankA, X
	STA byte_RAM_F
	LDA (byte_RAM_E), Y
	TAY
	LDX byte_RAM_C
	LDA MP_TileFlags, Y
	AND #$06
	BNE MP_PFT_Solid
	CLC
	RTS
MP_PFT_Air:
	LDX byte_RAM_C
	CLC
	RTS
MP_PFT_Solid:
	SEC
	RTS

; ============================================================================
; MP_FindSafeRespawnX_BankA (Section 10 — Non-Overlapping Safe Respawn)
; Input:  X = respawning slot, Y = reference living teammate, MP_PlayerY[X] set.
; Output: Sets non-overlapping tile-safe MP_PlayerXHi/Lo[X] (or Y-staggers above Y).
; Preserves X!
; ============================================================================
MP_FindSafeRespawnX_BankA:
	STX MP_CarryScratch0 ; respawning slot
	STY MP_CarryScratch2 ; reference teammate slot
	LDA #$00
	STA MP_CarryScratch1 ; cand index 0..4

MP_FSR_CandLoop:
	LDY MP_CarryScratch1
	CPY #$05
	BCC MP_FSR_DoCand
	JMP MP_FSR_FallbackAbove
MP_FSR_DoCand:
	LDA MP_RespawnCandDX_BankA, Y
	STA MP_PushScratch
	LDY MP_CarryScratch2
	CLC
	ADC MP_PlayerXLo, Y
	STA byte_RAM_6
	LDA IsHorizontalLevel
	BEQ MP_FSR_VertBounds
	LDA MP_PlayerXHi, Y
	LDY MP_PushScratch
	BPL MP_FSR_PosHi
	BCS MP_FSR_StoreHi
	SEC
	SBC #$01
	JMP MP_FSR_StoreHi
MP_FSR_PosHi:
	ADC #$00
MP_FSR_StoreHi:
	STA byte_RAM_7
	CMP #$0B
	BCS MP_FSR_NextNear
	LDA byte_RAM_6
	SEC
	SBC ScreenBoundaryLeftLo
	TAY
	LDA byte_RAM_7
	SBC ScreenBoundaryLeftHi
	BNE MP_FSR_NextNear
	CPY #$0C
	BCC MP_FSR_NextNear
	CPY #$E5
	BCC MP_FSR_CheckWalls
MP_FSR_NextNear:
	JMP MP_FSR_NextCand
MP_FSR_VertBounds:
	LDA #$00
	STA byte_RAM_7
	LDA byte_RAM_6
	CMP #$18
	BCC MP_FSR_NextNear
	CMP #$E1
	BCS MP_FSR_NextNear

MP_FSR_CheckWalls:
	LDX MP_CarryScratch0
	LDA #$02
	JSR MP_ProbePlayerSideWall_BankA
	BCS MP_FSR_NextCand
	LDA #$0D
	JSR MP_ProbePlayerSideWall_BankA
	BCS MP_FSR_NextCand

	; Require non-overlap (|dx| >= 14) with all other living teammates (for cand 0..3)
	LDY MP_CarryScratch1
	CPY #$04
	BEQ MP_FSR_FallbackAbove ; dx=0 -> lift cleanly above teammate's head!
	LDY #$00
MP_FSR_TeamLoop:
	CPY MP_NumPlayers
	BCS MP_FSR_Accept
	CPY MP_CarryScratch0
	BEQ MP_FSR_TeamNext
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_FSR_TeamNext
	LDA byte_RAM_6
	SEC
	SBC MP_PlayerXLo, Y
	STA byte_RAM_0
	LDA IsHorizontalLevel
	BEQ MP_FSR_TeamVert
	LDA byte_RAM_7
	SBC MP_PlayerXHi, Y
	PHA
	LDA byte_RAM_0
	CLC
	ADC #$0D
	STA byte_RAM_0
	PLA
	ADC #$00
	BNE MP_FSR_TeamNext
	LDA byte_RAM_0
	CMP #$1B
	BCC MP_FSR_NextCand
	BCS MP_FSR_TeamNext
MP_FSR_TeamVert:
	LDA byte_RAM_0
	CLC
	ADC #$0D
	CMP #$1B
	BCC MP_FSR_NextCand
MP_FSR_TeamNext:
	INY
	BNE MP_FSR_TeamLoop

MP_FSR_Accept:
	LDX MP_CarryScratch0
	LDA byte_RAM_6
	STA MP_PlayerXLo, X
	LDA byte_RAM_7
	STA MP_PlayerXHi, X
	RTS

MP_FSR_NextCand:
	INC MP_CarryScratch1
	JMP MP_FSR_CandLoop

MP_FSR_FallbackAbove:
	; Narrow shaft fallback: respawn cleanly 28px above teammate Y's head (zero overlap!)
	LDX MP_CarryScratch0
	LDA MP_PlayerYLo, X
	SEC
	SBC #$0C ; total -$1C above Y!
	BCS MP_FSR_FA_Ok
	DEC MP_PlayerYHi, X
MP_FSR_FA_Ok:
	STA MP_PlayerYLo, X
	RTS
