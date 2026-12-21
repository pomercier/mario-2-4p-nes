; ============================================================================
; mario-2-4p-nes — M6: Advanced Asymmetric Predictive Cooperative Camera
; (PRG Bank 0-1, zero extra bank switches, 100% vanilla 1P fast-path!)
; ============================================================================
; HORIZONTAL LEVELS:
;   - Elastic cooperative bounds over all independent living non-carried players
;     (carried pairs act as 1 logical unit via carrier; thrown players immediately
;     regain independent tracking; dead/out/respawning players never anchor camera).
;   - Directional outbound scroll lock when a player sits at the opposite margin
;     (ONLY outbound scroll is blocked; inward movement, jumping, attacking, lifting
;     and throwing teammates/enemies remain 100% unblocked).
;   - Smooth progressive auto-unblock as trailing player approaches — EVEN while
;     the leading player holds direction continuously (zero release/repress needed!).
;   - 12px span hysteresis + direction-reversal hysteresis eliminates oscillation.
;   - Always respects original SMB2 level boundaries [0, CurrentLevelPages].
;
; VERTICAL LEVELS:
;   - Radically tolerant offscreen simulation: living players temporarily above
;     or below the screen (within real vertical area bounds) are NEVER killed or
;     frozen; full world physics, float, controls, and real WRAM tile collisions
;     continue uninterrupted while OAM sprites are cleanly hidden offscreen.
;   - Lightweight fixed-point short-horizon prediction:
;       pred_y = world_y + sign_extend(YVel >> 1)  (~8-frame horizon)
;     used ONLY for camera/regrouping decisions (never modifies real physics!).
;   - Symmetric dominant-group scrolling (zero P1 hardcoding) with anti-oscillation.
;   - 4-level vertical regrouping (Level 0 normal, Level 1 offscreen tolerance,
;     Level 2 trajectory anticipation, Level 3 minimal assistance, Level 4 rare
;     invisible emergency reinsertion ONLY when offscreen & truly unrecoverable,
;     verifying open non-solid/non-hazard/non-enemy entry point at natural edge).
; ============================================================================

; Slot bitmasks for MP_CamOffscreenMask
MP_SlotBit:
	.db $01, $02, $04, $08

; ----------------------------------------------------------------------------
; MP_GetMoveCameraX (PRG Bank 0-1)
; Elastic cooperative horizontal camera with directional scroll lock,
; continuous auto-unblock on approach, and hysteresis.
; ----------------------------------------------------------------------------
MP_GetMoveCameraX:
	LDA MP_NumPlayers
	CMP #$02
	BCS MP_CamX_Multi
	JMP GetMoveCameraX ; 1P exact vanilla camera!

MP_CamX_Multi:
	LDA #$00
	LDY ScrollXLock
	BEQ MP_CamX_Unlocked
	JMP MP_CamX_StoreExit
MP_CamX_Unlocked:

	; 1. Compute world-space [minX, maxX] across independent living non-carried players
	LDA #$FF
	STA MP_CameraMinXHi
	STA MP_CameraMinXLo
	LDA #$00
	STA MP_CameraMaxXHi
	STA MP_CameraMaxXLo
	STA MP_Temp0 ; count of independent living anchors

	LDX #$00
MP_CamX_ScanLoop:
	CPX MP_NumPlayers
	BCS MP_CamX_ScanDone
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_CamX_ScanNext
	; Carried players move with their carrier -> skip as independent anchor!
	LDA MP_PlayerCarriedBy, X
	BPL MP_CamX_ScanNext

	INC MP_Temp0
	; Check < minX
	LDA MP_PlayerXHi, X
	CMP MP_CameraMinXHi
	BCC MP_CamX_NewMin
	BNE MP_CamX_CheckMax
	LDA MP_PlayerXLo, X
	CMP MP_CameraMinXLo
	BCS MP_CamX_CheckMax
MP_CamX_NewMin:
	LDA MP_PlayerXHi, X
	STA MP_CameraMinXHi
	LDA MP_PlayerXLo, X
	STA MP_CameraMinXLo

MP_CamX_CheckMax:
	; Check > maxX
	LDA MP_PlayerXHi, X
	CMP MP_CameraMaxXHi
	BCC MP_CamX_ScanNext
	BNE MP_CamX_NewMax
	LDA MP_PlayerXLo, X
	CMP MP_CameraMaxXLo
	BCC MP_CamX_ScanNext
MP_CamX_NewMax:
	LDA MP_PlayerXHi, X
	STA MP_CameraMaxXHi
	LDA MP_PlayerXLo, X
	STA MP_CameraMaxXLo

MP_CamX_ScanNext:
	INX
	BNE MP_CamX_ScanLoop

MP_CamX_ScanDone:
	LDA MP_Temp0
	BNE MP_CamX_HaveAnchors
	JMP MP_CamX_ZeroExit ; Nobody alive

MP_CamX_HaveAnchors:
	; 2. Compute span = maxX - minX and update SpanLocked (bit 2) with 12px hysteresis!
	LDA MP_CamLockFlags
	AND #$04
	STA MP_CamScratch4 ; preserve previous bit 2 (SpanLocked)

	LDA MP_CameraMaxXLo
	SEC
	SBC MP_CameraMinXLo
	STA MP_CamScratch0 ; spanLo
	LDA MP_CameraMaxXHi
	SBC MP_CameraMinXHi
	BNE MP_CamX_SetSpanLock ; span >= 256 -> definitely locked
	LDA MP_CamScratch0
	LDY MP_CamScratch4
	BNE MP_CamX_WasSpanLocked
	; Not locked -> engage if span >= MP_CamSpanLock ($D4 = 212)
	CMP #MP_CamSpanLock
	BCC MP_CamX_SpanBitReady
MP_CamX_SetSpanLock:
	LDA #$04
	STA MP_CamScratch4
	BNE MP_CamX_SpanBitReady
MP_CamX_WasSpanLocked:
	; Already locked -> unlock cleanly once span < MP_CamSpanUnlock ($C8 = 200)!
	CMP #MP_CamSpanUnlock
	BCS MP_CamX_SpanBitReady
	LDA #$00
	STA MP_CamScratch4
	INC MP_CamUnblockCount

MP_CamX_SpanBitReady:
	; 3. Midpoint = (minX + maxX) / 2, DesiredLeft = max(0, mid - $78)
	LDA MP_CameraMinXLo
	CLC
	ADC MP_CameraMaxXLo
	STA MP_Temp1 ; sumLo
	LDA MP_CameraMinXHi
	ADC MP_CameraMaxXHi
	LSR A        ; midHi (bit0 -> Carry)
	STA MP_Temp0
	LDA MP_Temp1
	ROR A        ; midLo
	SEC
	SBC #$78
	STA MP_Temp1
	LDA MP_Temp0
	SBC #$00
	BPL MP_CamX_DesiredOk
	; Clamp DesiredLeft >= 0
	LDA #$00
	STA MP_Temp0
	STA MP_Temp1
MP_CamX_DesiredOk:
	STA MP_Temp0

	; 4. Delta = DesiredLeft - ScreenBoundaryLeft (signed 16-bit in Temp0:Temp1)
	LDA MP_Temp1
	SEC
	SBC ScreenBoundaryLeftLo
	STA MP_Temp1
	LDA MP_Temp0
	SBC ScreenBoundaryLeftHi
	STA MP_Temp0
	BPL MP_CamX_WantRight
	JMP MP_CamX_WantLeft

; --- Scrolling RIGHT (Delta >= 0) ---
MP_CamX_WantRight:
	; Compute roomRight = (minX - MP_CamMarginLeft) - ScreenBoundaryLeft (signed 16-bit)
	; If roomRight <= 0 -> minX is at/left of left margin -> BLOCK outbound right scroll!
	LDA MP_CameraMinXLo
	SEC
	SBC #MP_CamMarginLeft
	STA MP_CamScratch0
	LDA MP_CameraMinXHi
	SBC #$00
	BMI MP_CamX_BlockRight ; minX < 8 -> left edge of level, roomRight <= 0
	STA MP_CamScratch1

	LDA MP_CamScratch0
	SEC
	SBC ScreenBoundaryLeftLo
	STA MP_CamScratch0
	LDA MP_CamScratch1
	SBC ScreenBoundaryLeftHi
	BMI MP_CamX_BlockRight ; roomRight < 0 -> block right!
	BNE MP_CamX_RoomRightLarge ; roomRight >= 256 -> >= 3!
	LDA MP_CamScratch0
	BEQ MP_CamX_BlockRight ; roomRight == 0 -> block right!
	CMP #$04
	BCS MP_CamX_RoomRightLarge
	; roomRight is 1..3 px -> elastic auto-unblock cap in MP_CamScratch2!
	STA MP_CamScratch2
	BNE MP_CamX_EvalRightDelta
MP_CamX_RoomRightLarge:
	LDA #$03
	STA MP_CamScratch2

MP_CamX_EvalRightDelta:
	; Compute raw desired step in [0..3] with deadzone & reversal hysteresis!
	LDA MP_Temp0
	BNE MP_CamX_RightFull
	LDA MP_Temp1
	; Deadzone: 2px normally, 5px if reversing from Left (prevents jitter!)
	LDY MP_CamHystDir
	CPY #$02
	BNE MP_CamX_RightDead2
	CMP #$05
	BCC MP_CamX_ZeroRight
	BCS MP_CamX_RightClampStep
MP_CamX_RightDead2:
	CMP #$03
	BCC MP_CamX_ZeroRight
MP_CamX_RightClampStep:
	CMP MP_CamScratch2
	BCC MP_CamX_CommitRight
MP_CamX_RightFull:
	LDA MP_CamScratch2
MP_CamX_CommitRight:
	STA MP_CamScratch0 ; final positive move 1..3
	LDA #$01
	STA MP_CamHystDir
	LDA MP_CamScratch4
	STA MP_CamLockFlags
	LDA MP_CamScratch0
	JMP MP_CamX_StoreExit

MP_CamX_BlockRight:
	; Only set LockRight bit (bit 1) when group actually wants to advance right (> 2px)
	LDA MP_Temp0
	BNE MP_CamX_FlagLockR
	LDA MP_Temp1
	CMP #$03
	BCC MP_CamX_ZeroRight
MP_CamX_FlagLockR:
	LDA MP_CamScratch4
	ORA #$02
	STA MP_CamLockFlags
	JMP MP_CamX_ZeroOnly

MP_CamX_ZeroRight:
	LDA MP_CamScratch4
	STA MP_CamLockFlags
	JMP MP_CamX_ZeroOnly

; --- Scrolling LEFT (Delta < 0) ---
MP_CamX_WantLeft:
	; Compute roomLeft = ScreenBoundaryLeft - (maxX - MP_CamMarginRight)
	; First minCamLeft = max(0, maxX - $E8)
	LDA MP_CameraMaxXLo
	SEC
	SBC #MP_CamMarginRight
	STA MP_CamScratch0
	LDA MP_CameraMaxXHi
	SBC #$00
	BPL MP_CamX_MinCamOk
	LDA #$00
	STA MP_CamScratch0
MP_CamX_MinCamOk:
	STA MP_CamScratch1

	; roomLeft = ScreenBoundaryLeft - minCamLeft
	LDA ScreenBoundaryLeftLo
	SEC
	SBC MP_CamScratch0
	STA MP_CamScratch0
	LDA ScreenBoundaryLeftHi
	SBC MP_CamScratch1
	BMI MP_CamX_BlockLeft
	BNE MP_CamX_RoomLeftLarge
	LDA MP_CamScratch0
	BEQ MP_CamX_BlockLeft
	CMP #$04
	BCS MP_CamX_RoomLeftLarge
	STA MP_CamScratch2 ; 1..3 px available room left!
	BNE MP_CamX_EvalLeftDelta
MP_CamX_RoomLeftLarge:
	LDA #$03
	STA MP_CamScratch2

MP_CamX_EvalLeftDelta:
	; Magnitude |Delta| (Temp0:Temp1 is negative): if Temp0 != $FF -> >= 256 -> full cap
	LDA MP_Temp0
	CMP #$FF
	BNE MP_CamX_LeftFull
	LDA #$00
	SEC
	SBC MP_Temp1 ; A = |Delta| (1..255)
	LDY MP_CamHystDir
	CPY #$01
	BNE MP_CamX_LeftDead2
	CMP #$05
	BCC MP_CamX_ZeroLeft
	BCS MP_CamX_LeftClampStep
MP_CamX_LeftDead2:
	CMP #$03
	BCC MP_CamX_ZeroLeft
MP_CamX_LeftClampStep:
	CMP MP_CamScratch2
	BCC MP_CamX_CommitLeft
MP_CamX_LeftFull:
	LDA MP_CamScratch2
MP_CamX_CommitLeft:
	; Negate positive magnitude A (1..3) -> $FF..$FD
	EOR #$FF
	CLC
	ADC #$01
	STA MP_CamScratch0
	LDA #$02
	STA MP_CamHystDir
	LDA MP_CamScratch4
	STA MP_CamLockFlags
	LDA MP_CamScratch0
	JMP MP_CamX_StoreExit

MP_CamX_BlockLeft:
	LDA MP_Temp0
	CMP #$FF
	BNE MP_CamX_FlagLockL
	LDA MP_Temp1
	CMP #$FE ; -2..0 -> deadzone
	BCS MP_CamX_ZeroLeft
MP_CamX_FlagLockL:
	LDA MP_CamScratch4
	ORA #$01
	STA MP_CamLockFlags
	JMP MP_CamX_ZeroOnly

MP_CamX_ZeroLeft:
	LDA MP_CamScratch4
	STA MP_CamLockFlags
	JMP MP_CamX_ZeroOnly

MP_CamX_ZeroExit:
	LDA #$00
	STA MP_CamLockFlags
MP_CamX_ZeroOnly:
	LDA #$00
MP_CamX_StoreExit:
	STA MoveCameraX
	RTS

; ----------------------------------------------------------------------------
; MP_DetermineVerticalScroll (PRG Bank 0-1)
; Predictive symmetric cooperative vertical camera:
;   - Computes short-horizon fixed-point predicted Y = worldY + (YVel >> 1)
;     for every independent living player (NEVER alters real player physics!).
;   - Evaluates symmetric up/down votes + fast-fall anticipation (Level 2).
;   - Prioritizes dominant group direction with anti-oscillation hold; never
;     hardcodes P1 as leader; carried pairs count as 1 unit; thrown players
;     are tracked independently!
; ----------------------------------------------------------------------------
MP_DetermineVerticalScroll:
	LDA MP_NumPlayers
	CMP #$02
	BCS MP_VertCam_Multi
	JMP DetermineVerticalScroll ; 1P exact vanilla vertical camera!

MP_VertCam_Multi:
	; Always update short-horizon predicted Y telemetry even while scrolling
	JSR MP_UpdateVerticalPredictions

	LDX NeedsScroll
	BEQ MP_VertCam_UnlockedTick
	RTS

MP_VertCam_UnlockedTick:
	; Only tick anti-oscillation hold on UNLOCKED playable frames (after scroll chunk finishes!)
	LDA MP_CamVertDirHold
	BEQ MP_VertCam_ScanStart
	DEC MP_CamVertDirHold

MP_VertCam_ScanStart:
	LDA #$00
	STA MP_CamScratch0 ; onscreen downVotes
	STA MP_CamScratch1 ; onscreen upVotes
	STA MP_CamScratch2 ; onscreen downUrgent
	STA MP_CamScratch3 ; anyAnticipation (Level 2 flag)
	STA MP_CamScratch4 ; onscreenCount (visible independent living players!)
	STA MP_CamScratch5 ; offscreenFallback (bit0=offAbove, bit1=offBelow)

	LDY #$00
MP_VertCam_Scan:
	CPY MP_NumPlayers
	BCC MP_VertCam_CheckSlot
	JMP MP_VertCam_Decide

MP_VertCam_CheckSlot:
	LDA MP_PlayerActive, Y
	CMP #MP_Active_Alive
	BNE MP_VertCam_SkipNear
	LDA MP_PlayerState, Y
	CMP #PlayerState_Lifting
	BCS MP_VertCam_SkipNear
	; Carried player moves with carrier -> single logical unit!
	LDA MP_PlayerCarriedBy, Y
	BMI MP_VertCam_InspectY
MP_VertCam_SkipNear:
	JMP MP_VertCam_Next
MP_VertCam_InspectY:

	; Inspect real screen Y first
	LDA MP_PlayerScreenYHi, Y
	BMI MP_VertCam_OffAbove
	BNE MP_VertCam_OffBelow

	; Onscreen vertically (ScreenYHi == 0)!
	INC MP_CamScratch4 ; onscreenCount++
	LDA MP_PlayerScreenYLo, Y
	; Track if ANY living player is in the lower half of the screen (>= $70):
	; blocks upward camera yo-yo while teammates are down below!
	CMP #$70
	BCC MP_VertCam_ChkZones
	PHA
	LDA MP_CamScratch5
	ORA #$04
	STA MP_CamScratch5
	PLA
MP_VertCam_ChkZones:
	CMP #$B4
	BCS MP_VertCam_VoteDownReal
	CMP #$21
	BCC MP_VertCam_OnscreenUp

	; Level 2 short-horizon trajectory prediction (onscreen players only):
	; If falling fast (YVel >= $18) and predicted screen Y >= $C4 -> anticipate DOWN!
	LDA MP_PlayerYVel, Y
	BMI MP_VertCam_Next ; moving up -> don't anticipate down
	CMP #$18
	BCC MP_VertCam_Next
	LDA MP_CamPredYLo, Y
	CLC
	SBC ScreenYLo
	STA MP_Temp0
	LDA MP_CamPredYHi, Y
	SBC ScreenYHi
	BMI MP_VertCam_Next
	BNE MP_VertCam_AnticDown
	LDA MP_Temp0
	CMP #$C4
	BCC MP_VertCam_Next
MP_VertCam_AnticDown:
	INC MP_CamScratch0 ; downVote (anticipated)
	INC MP_CamScratch3 ; Level 2 anticipation active
	JMP MP_VertCam_Next

MP_VertCam_OffBelow:
	; Offscreen below (within real level bounds!) -> strong down vote so fast divers
	; in a multi-page shaft are NEVER abandoned when passing ScreenY+$100!
	INC MP_CamScratch0
	INC MP_CamScratch2
	LDA MP_CamScratch5
	ORA #$02
	STA MP_CamScratch5
	JMP MP_VertCam_Next

MP_VertCam_OffAbove:
	; Offscreen above -> fallback ONLY if onscreenCount == 0 (never fights onscreen players!)
	LDA MP_CamScratch5
	ORA #$01
	STA MP_CamScratch5
	JMP MP_VertCam_Next

MP_VertCam_VoteDownReal:
	INC MP_CamScratch0
	CMP #$C4
	BCS MP_VertCam_MarkUrgent
	LDA MP_PlayerYVel, Y
	BMI MP_VertCam_Next
	CMP #$10
	BCC MP_VertCam_Next
MP_VertCam_MarkUrgent:
	INC MP_CamScratch2
	JMP MP_VertCam_Next

MP_VertCam_OnscreenUp:
	; Onscreen near top edge (< $21): vote UP if climbing, OR grounded when not
	; immediately after a downward scroll (prevents stationary top-edge ping-pong!)
	LDA MP_PlayerState, Y
	CMP #PlayerState_Climbing
	BEQ MP_VertCam_VoteUp
	LDA MP_PlayerInAir, Y
	BNE MP_VertCam_Next
	LDA MP_CamVertDirHold
	BEQ MP_VertCam_VoteUp
	LDA MP_CamLastVertDir
	CMP #$02
	BEQ MP_VertCam_Next
MP_VertCam_VoteUp:
	INC MP_CamScratch1 ; upVote

MP_VertCam_Next:
	INY
	JMP MP_VertCam_Scan

MP_VertCam_Decide:
	; If ZERO players are onscreen, immediately scroll toward offscreen group!
	LDX #$00
	LDA MP_CamScratch4
	BNE MP_VertCam_OnscreenDecide
	LDA MP_CamScratch5
	BEQ MP_VertCam_Apply
	AND #$02
	BNE MP_VertCam_WantDownOnly
	LDX #$01
	BNE MP_VertCam_AcceptDir

MP_VertCam_OnscreenDecide:
	; Symmetric dominant-group resolution (zero P1 bias, zero ping-pong!)
	LDA MP_CamScratch0 ; downVotes
	ORA MP_CamScratch1 ; upVotes
	BEQ MP_VertCam_Apply
	; If anyone is urgently falling/offscreen below -> follow DOWN without yanking back up!
	LDA MP_CamScratch2
	BNE MP_VertCam_WantDownOnly

	; Prioritize lower players (downVotes > 0 -> scroll DOWN cleanly without yanking back UP!)
	; Only scroll UP when ZERO players need downward scrolling AND ZERO players are in
	; the lower half of the screen or offscreen below (MP_CamScratch5 & $06 == 0)!
	LDA MP_CamScratch0
	BNE MP_VertCam_WantDownOnly
	LDA MP_CamScratch5
	AND #$06
	BNE MP_VertCam_Apply ; Lower player(s) present -> stay steady, ZERO vertical yo-yo!
	JMP MP_VertCam_WantUpOnly

MP_VertCam_WantDownOnly:
	LDX #$02 ; down
	BNE MP_VertCam_CheckOsc
MP_VertCam_WantUpOnly:
	LDX #$01 ; up

MP_VertCam_CheckOsc:
	; Anti-oscillation guard: if hold timer active and opposite of last dir,
	; require ZERO votes in last dir before reversing!
	LDA MP_CamVertDirHold
	BEQ MP_VertCam_AcceptDir
	CPX MP_CamLastVertDir
	BEQ MP_VertCam_AcceptDir
	CPX #$02
	BEQ MP_VertCam_CheckRevDown
	; Reversing to UP: allow only if downVotes == 0
	LDA MP_CamScratch0
	BEQ MP_VertCam_AcceptDir
	LDX #$00
	BEQ MP_VertCam_Apply
MP_VertCam_CheckRevDown:
	; Reversing to DOWN: allow if upVotes == 0 or downUrgent > 0
	LDA MP_CamScratch1
	BEQ MP_VertCam_AcceptDir
	LDA MP_CamScratch2
	BNE MP_VertCam_AcceptDir
	LDX #$00
	BEQ MP_VertCam_Apply

MP_VertCam_AcceptDir:
	STX MP_CamLastVertDir
	LDA #$30 ; 48 unlocked playable frames anti-oscillation hold after scroll completes!
	STA MP_CamVertDirHold

MP_VertCam_Apply:
	; Apply scroll directly whenever NeedsScroll == 0 so multi-page vertical shafts
	; (e.g., World 1-1 Area 0) never stall between consecutive 144px scroll chunks!
	STX VerticalScrollDirection
	STX NeedsScroll
MP_VertCam_Exit:
	RTS

; ----------------------------------------------------------------------------
; MP_UpdateVerticalPredictions
; Fixed-point short-horizon prediction: predY = worldY + sign_extend(YVel >> 1).
; Used purely for camera anticipation & diagnostics (NEVER modifies real Y!).
; ----------------------------------------------------------------------------
MP_UpdateVerticalPredictions:
	LDX #$00
MP_UVP_Loop:
	CPX MP_NumPlayers
	BCS MP_UVP_Done
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_UVP_Next
	; Arithmetic right shift of signed 8-bit YVel (>> 1)
	LDA MP_PlayerYVel, X
	CMP #$80 ; copy sign bit into Carry!
	ROR A    ; A = signed YVel >> 1 (-64..+63 px over 8 frames)
	BPL MP_UVP_Pos
	CLC
	ADC MP_PlayerYLo, X
	STA MP_CamPredYLo, X
	LDA MP_PlayerYHi, X
	ADC #$FF
	STA MP_CamPredYHi, X
	JMP MP_UVP_Next
MP_UVP_Pos:
	CLC
	ADC MP_PlayerYLo, X
	STA MP_CamPredYLo, X
	LDA MP_PlayerYHi, X
	ADC #$00
	STA MP_CamPredYHi, X
MP_UVP_Next:
	INX
	BNE MP_UVP_Loop
MP_UVP_Done:
	RTS

; ----------------------------------------------------------------------------
; MP_VerticalOffscreenManage (PRG Bank 0-1, Vertical levels only)
; Tracks per-slot offscreen timers, updates MP_CamOffscreenMask and 4-level
; MP_CamVertLevel (0..4), and performs RARE invisible emergency reinsertion
; (Level 4) ONLY when a living player is truly offscreen & unrecoverable.
; ----------------------------------------------------------------------------
MP_VerticalOffscreenManage:
	LDA #$00
	STA MP_CamOffscreenMask
	STA MP_CamScratch5 ; max regrouping level observed this frame (0..4)
	LDA #$FF
	STA MP_CamScratch4 ; first visible onscreen living anchor slot

	; 1. Update offscreen mask, per-slot offscreen duration, and find onscreen anchor
	LDX #$00
MP_VOM_ScanLoop:
	CPX MP_NumPlayers
	BCS MP_VOM_AfterScan
	LDA MP_PlayerActive, X
	CMP #MP_Active_Alive
	BNE MP_VOM_ClearSlot
	LDA MP_PlayerCarriedBy, X
	BPL MP_VOM_ClearSlot ; carried player tracks carrier

	LDA MP_PlayerScreenYHi, X
	BEQ MP_VOM_Onscreen

	; Offscreen vertically! Mark bit & saturate playable offscreen timer at 255
	; (Do NOT penalize offscreen timer while PPU scroll PlayerLock is freezing players!)
	LDA MP_CamOffscreenMask
	ORA MP_SlotBit, X
	STA MP_CamOffscreenMask
	LDA PlayerLock
	BNE MP_VOM_TimerSat
	LDA MP_CamOffscreenFrames, X
	CMP #$FF
	BEQ MP_VOM_TimerSat
	INC MP_CamOffscreenFrames, X
MP_VOM_TimerSat:
	; Elevate level to >= 1 (offscreen tolerance) or >= 3 (extended separation >= 120f)
	LDA #$01
	LDY MP_CamOffscreenFrames, X
	CPY #$78 ; 120 frames (2.0s)
	BCC MP_VOM_NoteLvl
	LDA #$03
MP_VOM_NoteLvl:
	CMP MP_CamScratch5
	BCC MP_VOM_Next
	STA MP_CamScratch5
	JMP MP_VOM_Next

MP_VOM_Onscreen:
	; Record first visible onscreen living player as anchor candidate
	LDA MP_CamScratch4
	BPL MP_VOM_ClearSlot
	STX MP_CamScratch4
MP_VOM_ClearSlot:
	LDA #$00
	STA MP_CamOffscreenFrames, X
MP_VOM_Next:
	INX
	BNE MP_VOM_ScanLoop

MP_VOM_AfterScan:
	; If Level 2 anticipation was active and nobody offscreen, record Level 2
	LDA MP_CamScratch5
	BNE MP_VOM_StoreLvl
	LDA MP_CamScratch3
	BEQ MP_VOM_StoreLvl
	LDA #$02
	STA MP_CamScratch5
MP_VOM_StoreLvl:
	LDA MP_CamScratch5
	STA MP_CamVertLevel

	; 2. Level 4 Rare Invisible Emergency Reinsertion (low frequency: every 8 frames!)
	LDA MP_CamOffscreenMask
	BEQ MP_VOM_ExitEarly
	LDA MP_CamScratch4 ; need at least 1 onscreen living anchor
	BMI MP_VOM_ExitEarly
	LDA PlayerLock
	ORA InSubspaceOrJar
	ORA NeedsScroll
	BNE MP_VOM_ExitEarly
	LDA MP_FrameTick
	AND #$07
	BEQ MP_VOM_StartEmerg
MP_VOM_ExitEarly:
	RTS
MP_VOM_StartEmerg:

	; Scan offscreen players for unrecoverable separation
	LDX #$00
MP_VOM_EmergLoop:
	CPX MP_NumPlayers
	BCS MP_VOM_Exit
	LDA MP_CamOffscreenMask
	AND MP_SlotBit, X
	BEQ MP_VOM_EmergNext
	LDA MP_PlayerState, X
	BNE MP_VOM_EmergNext ; only Normal state (never interrupt Climbing/Door/Lifting!)

	; Check trigger conditions (strictly offscreen AND truly unrecoverable!)
	LDA #$00
	STA MP_CamScratch3 ; cause (0=none, 1=far_above, 2=far_below, 3=timeout_above, 4=timeout_below)
	LDA MP_PlayerScreenYHi, X
	BMI MP_VOM_CheckAbove

	; --- Offscreen BELOW (ScreenYHi >= 1) ---
	CMP #$02
	BCC MP_VOM_BelowTimeout
	LDA MP_CamOffscreenFrames, X
	CMP #MP_CamEmergFarMinF
	BCC MP_VOM_BelowTimeout
	LDA #$02 ; cause = far_below (>= 2 screens below for >= 45f)
	STA MP_CamScratch3
	BNE MP_VOM_DoReinsert
MP_VOM_BelowTimeout:
	LDA MP_CamOffscreenFrames, X
	CMP #MP_CamEmergTimeout
	BCC MP_VOM_EmergNext
	LDA #$04 ; cause = timeout_below (>= 180f offscreen below)
	STA MP_CamScratch3
	BNE MP_VOM_DoReinsert

MP_VOM_CheckAbove:
	; --- Offscreen ABOVE (ScreenYHi <= $FF) ---
	; Never interrupt a player actively falling/floating DOWN toward the screen
	; (e.g., Peach floating through a 4-page vertical shaft!) — only fire distance
	; emergency if stranded grounded/idle >= 3 screens above, or after full 180f timeout!
	CMP #$FE ; $FD or less = >= 3 screens above
	BCS MP_VOM_AboveTimeout
	LDA MP_PlayerInAir, X
	BEQ MP_VOM_AboveFarCheck
	LDA MP_PlayerYVel, X
	BPL MP_VOM_AboveTimeout ; actively descending/floating down -> let natural entry finish!
MP_VOM_AboveFarCheck:
	LDA MP_CamOffscreenFrames, X
	CMP #MP_CamEmergFarMinF
	BCC MP_VOM_AboveTimeout
	LDA #$01 ; cause = far_above (stranded >= 3 screens above)
	STA MP_CamScratch3
	BNE MP_VOM_DoReinsert
MP_VOM_AboveTimeout:
	; Stranded grounded/stationary above -> 180f (3.0s); actively falling/floating
	; downward toward the screen -> generous 240f ($F0 = 4.0s) so natural descent wins!
	LDA MP_PlayerInAir, X
	BEQ MP_VOM_Above180
	LDA MP_PlayerYVel, X
	BMI MP_VOM_Above180
	BEQ MP_VOM_Above180
	LDA MP_CamOffscreenFrames, X
	CMP #$F0
	BCC MP_VOM_EmergNext
	BCS MP_VOM_AboveCause3
MP_VOM_Above180:
	LDA MP_CamOffscreenFrames, X
	CMP #MP_CamEmergTimeout
	BCC MP_VOM_EmergNext
MP_VOM_AboveCause3:
	LDA #$03 ; cause = timeout_above (stranded above)
	STA MP_CamScratch3

MP_VOM_DoReinsert:
	; Attempt verified invisible edge reinsertion for slot X (anchor = MP_CamScratch4)
	JSR MP_TryInvisibleReinsert
	RTS ; at most 1 reinsertion per 8-frame tick (smooth & ultra-low CPU!)

MP_VOM_EmergNext:
	INX
	BNE MP_VOM_EmergLoop
MP_VOM_Exit:
	RTS
