; ============================================================================
; mario-2-4p-nes — Resident 4-Player Memory Definitions
; ============================================================================
; Strict identity separation:
;   player_slot   (0..3): simulation index into SoA state arrays ($7C00-$7DFF)
;   controller_id (0..3): hardware pad index (MP_PadHeld/Press/Release)
;   character_id  (0..3): 0=Mario, 1=Princess, 2=Toad, 3=Luigi
;   render_slot   (0..3): dynamic OAM allocation order
; ============================================================================

.ignorenl

; --- Zero Page Allocations (verified unused in upstream SMB2) ---
MP_CurrentSlot      = $0078 ; Active player_slot (0..3) during simulation
MP_Temp0            = $00C5 ; Fast ZP scratch 0
MP_Temp1            = $00C6 ; Fast ZP scratch 1
MP_RenderBankMode   = $00F9 ; 1=2P combo, 2=4-character state bank
MP_OAMBase          = $00FA ; Base OAM byte offset for current render call
MP_RenderRotate     = $00FB ; Per-frame OAM priority rotation (0..3)

; --- Hot Internal RAM ($05C6-$05EB, 38 bytes verified unused in SMB2) ---
MP_PadHeld          = $05C6 ; 4B: Held button bitmasks for pads 0..3
MP_PadPress         = $05CA ; 4B: Rising-edge button presses for pads 0..3
MP_PadRelease       = $05CE ; 4B: Falling-edge button releases for pads 0..3
MP_PadRawA          = $05D2 ; 6B: Four Score pass A (p1, p2, p3, p4, sig1, sig2)
MP_PadRawB          = $05D8 ; 6B: Four Score pass B (DPCM consensus verification)
MP_FourScoreDetected = $05DE ; 1B: 0 = 2P standard, 1 = verified NES Four Score ($10/$20)
MP_NumPlayers       = $05DF ; 1B: Active player count (1..4)
MP_CachedStatsChar  = $05E0 ; 1B: character_id currently in CharacterStatsRAM ($FF = none)
MP_P1JoyPressSave   = $05E1 ; 1B: Backup of P1 press during multi-player loop
MP_P1JoyHeldSave    = $05E2 ; 1B: Backup of P1 held during multi-player loop
MP_TransitionOwner  = $05E3 ; 1B: $FF = none, 0..3 = player_slot owning transition
MP_TransitionType   = $05E4 ; 1B: Active transition type
MP_TransitionTimer  = $05E5 ; 1B: Bounded regroup timer for transitions
MP_CharBankMode     = $05E6 ; 1B: 0 = 1P vanilla, 1 = 2P combo, 2 = 3P/4P 4-char
MP_Active2PBank     = $05E7 ; 1B: CHR bank ($80-$85) used in 2P mode
MP_CharPalette      = $05E8 ; 4B: ($05E8-$05EB) OAM palette (0..3) per character_id (0..3)
MP_NMI_Temp0        = $0625 ; 1B: NMI-exclusive scratch 0 (never touched by main thread!)
MP_NMI_Temp1        = $0626 ; 1B: NMI-exclusive scratch 1 (never touched by main thread!)

; --- Multiplayer CHR Bank Constants (256 KB NES-TSROM) ---
CHRBank_MP2_Base    = $80   ; $80..$85: 6 x 1 KB 2-player combo banks
CHRBank_MP_Common1  = $86   ; $86: 1 KB MP CommonEnemies1 copy w/ Mario/Luigi Duck in $5E
CHRBank_MP_Common2  = $87   ; $87: 1 KB MP CommonEnemies2 copy w/ 1<->3 aligned Princess float skirt ($B4/$B6)
CHRBank_MP4_Chars   = $88   ; $88: 1 KB 4-character simultaneous bank
CHRBank_MP_Anim1    = $90   ; $90..$9F: 8 x 2 KB animated BG banks w/ relocated smoke & 4P Ducks

; --- Player Lifecycle States (MP_PlayerActive) ---
MP_Active_Off       = $00   ; Slot not in game
MP_Active_Alive     = $01   ; Active and alive in world
MP_Active_Dying     = $02   ; Playing death fall animation
MP_Active_Respawn   = $03   ; Waiting to safely respawn near living teammate
MP_Active_Out       = $04   ; Zero lives remaining (spectating until game over or stage clear)

; --- Cartridge PRG-RAM Resident 4-Player SoA State ($7C00-$7DFF) ---
; Every array is 4 bytes indexed by X = player_slot (0..3).
MP_PlayerActive         = $7C00 ; 4B
MP_PlayerCharId         = $7C04 ; 4B: 0=Mario, 1=Princess, 2=Toad, 3=Luigi
MP_PlayerCtrlId         = $7C08 ; 4B: 0..3 hardware controller_id
MP_PlayerLives          = $7C0C ; 4B: individual extra lives
MP_PlayerRespawnTimer   = $7C10 ; 4B
MP_PlayerRenderSlot     = $7C14 ; 4B: dynamic OAM slot assignment
MP_PlayerSize           = $7C18 ; 4B: PlayerCurrentSize (0=big, 1=small)
MP_PlayerFlags          = $7C1C ; 4B: bit0=invuln-respawn, bit1=transition-ready

MP_PlayerXHi            = $7C20 ; 4B
MP_PlayerYHi            = $7C24 ; 4B
MP_PlayerXLo            = $7C28 ; 4B
MP_PlayerYLo            = $7C2C ; 4B
MP_PlayerXSub           = $7C30 ; 4B
MP_PlayerYSub           = $7C34 ; 4B
MP_PlayerXVel           = $7C38 ; 4B
MP_PlayerYVel           = $7C3C ; 4B
MP_PlayerXAcc           = $7C40 ; 4B
MP_PlayerYAcc           = $7C44 ; 4B

MP_PlayerState          = $7C48 ; 4B
MP_PlayerCollision      = $7C4C ; 4B
MP_PlayerAttributes     = $7C50 ; 4B
MP_PlayerMoveDir        = $7C54 ; 4B
MP_PlayerStateTimer     = $7C58 ; 4B
MP_PlayerWalkCounter    = $7C5C ; 4B
MP_PlayerDamageInvuln   = $7C60 ; 4B
MP_PlayerInAir          = $7C64 ; 4B
MP_PlayerDucking        = $7C68 ; 4B
MP_PlayerWalkFrame      = $7C6C ; 4B
MP_PlayerHoldingItem    = $7C70 ; 4B
MP_PlayerDirection      = $7C74 ; 4B
MP_PlayerRidingTimer    = $7C78 ; 4B
MP_PlayerAnimFrame      = $7C7C ; 4B
MP_PlayerLock           = $7C80 ; 4B
MP_PlayerScreenX        = $7C84 ; 4B
MP_PlayerScreenYHi      = $7C88 ; 4B
MP_PlayerScreenYLo      = $7C8C ; 4B
MP_PlayerCarriedIdx     = $7C90 ; 4B
MP_PlayerRidingCarpet   = $7C94 ; 4B
MP_PlayerHealth         = $7C98 ; 4B
MP_PlayerMaxHealth      = $7C9C ; 4B
MP_PlayerInRocket       = $7CA0 ; 4B
MP_PlayerFloatTimer     = $7CA4 ; 4B
MP_PlayerCrouchTimer    = $7CA8 ; 4B
MP_PlayerQuicksand      = $7CAC ; 4B
MP_PlayerStarTimer      = $7CB0 ; 4B
MP_PlayerQuicksand4EB   = $7CB4 ; 4B

; --- Boot-Cached 73-Byte O(1) Custom-Renderer Flag Table ($7F49-$7F91) ---
; 0 = standard RenderSprite_NotRocket fast-path; 1 = custom RenderSprite_* handler
; Keep this full 73-byte table disjoint from MP_TileFlags at $7D00.
MP_RenderIsSpecial      = $7F49 ; 73B ($7F49-$7F91)
MP_RenderLayout         = $7F92 ; 1B: 0=low, 1=high, 2=fixed boss low
MP_CollisionCandidate   = $7F93 ; player candidate before exact overlap

; --- Boot-Cached 256-Byte Tile Solidness/Climb/Interactive Table ($7D00-$7DFF) ---
; Accessible from EVERY PRG bank (0-1, 2-3, E-F) in O(1) with zero bank switches!
MP_TileFlags            = $7D00 ; 256B ($7D00-$7DFF)

; --- Resident Copy of All 4 Characters' Original Physics & Palettes ($7E00-$7E7F) ---
MP_AllCharStats         = $7E00 ; 92B ($7E00-$7E5B): Mario, Toad, Luigi, Princess stats
MP_StatOffsets          = $7E5C ; 4B  ($7E5C-$7E5F): offset into MP_AllCharStats per char_id
MP_AllCharPalettes      = $7E60 ; 16B ($7E60-$7E6F): 4B x 4 chars original palettes

; --- Shared World Object Ownership, Menu & Camera State ($7E80-$7EFF) ---
MP_ObjectOwner          = $7E80 ; 9B ($7E80-$7E88): $FF=unowned, 0..3=owning player_slot
MP_ObjectThrower        = $7E89 ; 9B ($7E89-$7E91): $FF=none, 0..3=last thrower player_slot
MP_MenuCursor           = $7E92 ; 4B ($7E92-$7E95): cursor character_id (0..3) per slot
MP_MenuConfirmed        = $7E96 ; 4B ($7E96-$7E99): 0=selecting, 1=confirmed
MP_MenuCharTaken        = $7E9A ; 4B ($7E9A-$7E9D): $FF=free, 0..3=player_slot holding char
MP_MenuInitialized      = $7E9E ; 1B: 0=first boot defaults, 1=preserve prior assignments
MP_MenuNeedsRedraw      = $7E9F ; 1B: bit0=PPU text/arrows dirty, bit1=palettes dirty
MP_MenuCountLock        = $7EA0 ; 1B: nonzero once any player confirmed (blocks count change)
MP_CameraMinXHi         = $7EA1 ; 1B
MP_CameraMinXLo         = $7EA2 ; 1B
MP_CameraMaxXHi         = $7EA3 ; 1B
MP_CameraMaxXLo         = $7EA4 ; 1B
MP_CameraMinYHi         = $7EA5 ; 1B
MP_CameraMinYLo         = $7EA6 ; 1B
MP_CameraMaxYHi         = $7EA7 ; 1B
MP_CameraMaxYLo         = $7EA8 ; 1B
MP_LivingCount          = $7EA9 ; 1B: count of currently alive players this frame
MP_CameraLeaderSlot     = $7EAA ; 1B: reference living player slot
MP_CollisionPickBias    = $7EAB ; 1B: rotating slot priority for simultaneous pickup fairness
MP_2PCharA              = $7EAC ; 1B: character_id mapped to low half ($00..$1E) in 2P bank
MP_2PCharB              = $7EAD ; 1B: character_id mapped to high half ($20..$3E) in 2P bank
MP_BootInitDone         = $7EAE ; 1B: $5A magic once WRAM multiplayer tables initialized
MP_CarryOverOwner       = $7EAF ; 1B: $FF=none, 0..3=slot carrying ObjectCarriedOver across area transition

; --- M5B: Player Lift, Carry, Resist Animation, Double-Jump Escape & Throw ($7EB0-$7EF4) ---
; Centralized timing & mechanic constants (no magic numbers scattered in routines!)
MP_CarryKind_None       = $00
MP_CarryKind_Object     = $01 ; carrying world object / enemy (0..8)
MP_CarryKind_Player     = $02 ; carrying another player_slot (0..3)

MP_EscapePressTarget    = $02 ; 2 rising-edge A presses (double-jump) required to break carry
MP_EscapeWindow_NTSC    = $1E ; 30 frames (~0.5s at 60 Hz NTSC)
MP_EscapeWindow_PAL     = $19 ; 25 frames (~0.5s at 50 Hz PAL)
MP_RecaptureCooldown    = $1E ; 30 frames (~0.5s) anti-instant-regrab cooldown
MP_ThrownProjFrames     = $2D ; 45 frames max thrown-player projectile window

MP_PlayerCarryKind      = $7EB0 ; 4B ($7EB0-$7EB3): 0=none, 1=object, 2=player
MP_PlayerCarriedSlot    = $7EB4 ; 4B ($7EB4-$7EB7): $FF=none, 0..3=player_slot carried by X
MP_PlayerCarriedBy      = $7EB8 ; 4B ($7EB8-$7EBB): $FF=free, 0..3=player_slot carrying X
MP_PlayerLiftTimer      = $7EBC ; 4B ($7EBC-$7EBF): 7..1 progressive lift timer (0=free)
MP_PlayerResistCount    = $7EC0 ; 4B ($7EC0-$7EC3): rising-edge A presses in sliding window
MP_PlayerResistWin      = $7EC4 ; 4B ($7EC4-$7EC7): remaining decay frames for sliding window
MP_PlayerResistAnim     = $7EC8 ; 4B ($7EC8-$7ECB): non-zero while carried player kicks feet
MP_PlayerRecapCooldown  = $7ECC ; 4B ($7ECC-$7ECF): anti-recapture cooldown frames (not DamageInvuln)
MP_PlayerThrownTimer    = $7ED0 ; 4B ($7ED0-$7ED3): active thrown-player projectile timer
MP_PlayerThrownBy       = $7ED4 ; 4B ($7ED4-$7ED7): $FF=none, 0..3=last thrower slot
MP_EscapeHist           = $7ED8 ; 24B ($7ED8-$7EEF): 4 slots x 6 rising-edge A frame timestamps
MP_EscapeWindowFrames   = $7EF0 ; 1B: active escape window length (60 NTSC / 50 PAL)
MP_FrameTick            = $7EF1 ; 1B: monotonic gameplay frame tick for sliding escape window
MP_CarryScratch0        = $7EF2 ; 1B: Bank 0-1 carry scratch 0
MP_CarryScratch1        = $7EF3 ; 1B: Bank 0-1 carry scratch 1
MP_CarryScratch2        = $7EF4 ; 1B: Bank 0-1 carry scratch 2

; --- M6: Advanced Asymmetric Predictive Cooperative Camera ($7F20-$7F3D) ---
; NOTE: $7F00-$7F1B is reserved by upstream ItemCarryYOffsetsRAM! $7F20-$7FFF is 100% free.
; Centralized camera margins, hysteresis & vertical regrouping thresholds
MP_CamMarginLeft        = $08 ; Horizontal left screen edge clamp (8 px)
MP_CamMarginRight       = $E8 ; Horizontal right screen edge clamp (232 px)
MP_CamSpanLock          = $D4 ; Span >= 212 px engages opposite-edge lock flag
MP_CamSpanUnlock        = $C8 ; Span <  200 px clears lock flag (12 px hysteresis!)
MP_CamEmergTimeout      = $B4 ; 180 playable frames (3.0s) offscreen before Level 4 reinsertion
MP_CamEmergFarMinF      = $2D ; 45 playable frames min before distance-based Level 4 check

MP_CamLockFlags         = $7F20 ; 1B: bit0=HorizLockLeft, bit1=HorizLockRight, bit2=SpanLocked
MP_CamOffscreenMask     = $7F21 ; 1B: bit 0..3 = player_slot currently offscreen vertically
MP_CamOffscreenFrames   = $7F22 ; 4B ($7F22-$7F25): consecutive playable offscreen frames (sat 255)
MP_CamPredYHi           = $7F26 ; 4B ($7F26-$7F29): short-horizon predicted YHi (cam only!)
MP_CamPredYLo           = $7F2A ; 4B ($7F2A-$7F2D): short-horizon predicted YLo (cam only!)
MP_CamVertLevel         = $7F2E ; 1B: active vertical regrouping level (0..4)
MP_CamEmergCount        = $7F2F ; 1B: cumulative invisible emergency reinsertions
MP_CamEmergLastSlot     = $7F30 ; 1B: $FF or last reinserted player_slot
MP_CamEmergLastCause    = $7F31 ; 1B: 0=none, 1=far_above, 2=far_below, 3=timeout_above, 4=timeout_below
MP_CamUnblockCount      = $7F32 ; 1B: horizontal lock -> unblock transition counter
MP_CamVertBotHi         = $7F33 ; 1B: bottom world YHi of current vertical area
MP_CamVertBotLo         = $7F34 ; 1B: bottom world YLo of current vertical area
MP_CamHystDir           = $7F35 ; 1B: horizontal hysteresis last dir (0=none, 1=right, 2=left)
MP_CamVertDirHold       = $7F36 ; 1B: vertical anti-oscillation hold frames
MP_CamScratch0          = $7F37 ; 1B
MP_CamScratch1          = $7F38 ; 1B
MP_CamScratch2          = $7F39 ; 1B
MP_CamScratch3          = $7F3A ; 1B
MP_CamScratch4          = $7F3B ; 1B
MP_CamScratch5          = $7F3C ; 1B
MP_CamLastVertDir       = $7F3D ; 1B: last vertical scroll direction (0/1/2)

; --- M5C: Cooperative PvP Physical Collisions, Push Chains & Head-Standing ($7F3E-$7F48) ---
MP_PlayerStandOn        = $7F3E ; 4B ($7F3E-$7F41): $FF=none, 0..3=slot currently supporting X
MP_PlayerPrevXLo        = $7F42 ; 4B ($7F42-$7F45): pre-Phase-1 XLo for moving head-support follow
MP_PushPass             = $7F46 ; 1B: bounded 2-pass chain iteration counter
MP_PushPairIdx          = $7F47 ; 1B: rotated pair index (0..5) for unbiased resolution
MP_PushScratch          = $7F48 ; 1B: tile probe / delta scratch

.endinl
