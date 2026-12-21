; ============================================================================
; mario-2-4p-nes — Shared Multiplayer Transitions (PRG Bank 0-1)
; ============================================================================
; Ensures atomic, single-transaction transitions across Doors, Jars, Vines,
; Subspace, Warp Jars, Rockets, and Hawkmouth end-of-level gates:
;   - Only one transition can own the party at a time (MP_TransitionOwner).
;   - Entering & exiting Subspace or Regular Jars brings all living players
;     together cleanly while preserving individual health, max health, size,
;     and lives.
;   - Rocket landings place all active teammates together at the landing site.
; ============================================================================

; ----------------------------------------------------------------------------
; MP_InitSubAreaPlayers
; Called at end of UseSubareaScreenBoundaries (after ApplyAreaTransition sets
; vanilla PlayerXHi/Lo, PlayerYHi/Lo, PlayerState for Subspace or Jar entry).
; ----------------------------------------------------------------------------
MP_InitSubAreaPlayers:
	LDA MP_NumPlayers
	CMP #$02
	BCS MP_SubArea_Multi
	RTS
MP_SubArea_Multi:
	; Reuse MP_InitAreaPlayers to stagger all living players cleanly at subarea entry
	; while preserving their individual Health, MaxHealth, Size, and Lives!
	JMP MP_InitAreaPlayers

; ----------------------------------------------------------------------------
; MP_RestoreMainAreaPlayers
; Called at end of UseMainAreaScreenBoundaries (after RestorePlayerPosition
; restores main-area PlayerXHi/Lo, PlayerYHi/Lo, PlayerState on Jar/Subspace exit).
; ----------------------------------------------------------------------------
MP_RestoreMainAreaPlayers:
	LDA MP_NumPlayers
	CMP #$02
	BCS MP_RestoreMain_Multi
	RTS
MP_RestoreMain_Multi:
	; Keep exiting-jar animation (PlayerState_ExitingJar) for all active living players
	JMP MP_InitAreaPlayers
