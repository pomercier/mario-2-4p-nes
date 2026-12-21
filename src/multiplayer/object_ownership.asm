; ============================================================================
; mario-2-4p-nes — Shared Object Ownership & Multi-Carry Engine (PRG Bank 2-3)
; ============================================================================
; Guarantees strict ownership of all 9 world object slots ($00..$08):
;   - MP_ObjectOwner[slot]   = $FF (unowned) or 0..3 (owning player_slot)
;   - MP_ObjectThrower[slot] = $FF (none) or 0..3 (last throwing player_slot)
;   - Up to 4 players can pull, carry, and throw items simultaneously with
;     authentic per-character CarryYOffsets and zero stealing/duplication!
; ============================================================================

; ----------------------------------------------------------------------------
; MP_CarryObject (2P-4P replacement for CarryObject, X = byte_RAM_12 = obj slot)
; Positions carried object X relative to its exact MP_ObjectOwner[X] using that
; owner's world X/Y, direction, animation frame, size, and authentic char height!
; ----------------------------------------------------------------------------
MP_CarryObject:
	LDY MP_ObjectOwner, X
	BPL MP_Carry_HaveOwner
	; Defensive guard: carried timer active without valid owner -> drop cleanly
	LDA #$00
	STA ObjectBeingCarriedTimer, X
	JMP RenderSprite

MP_Carry_HaveOwner:
    LDA #$11
    JSR MP_CallBankA_Cold
    JMP MP_CarryObject_VanillaTail
