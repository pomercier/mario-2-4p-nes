; ============================================================================
; mario-2-4p-nes — Top-Level Multiplayer ROM Assembly Entry
; ============================================================================
; Defines MULTIPLAYER_4P = 1, sets NES 2.0 / iNES TSROM MMC3 header with
; 128 KB PRG-ROM + 256 KB CHR-ROM + 8 KB WRAM, and assembles upstream SMB2
; with modular multiplayer and hardware hooks.
; ============================================================================

.ignorenl
MULTIPLAYER_4P = 1
.endinl

.include "config.asm"
.include "constants.asm"

.ignorenl
INES_MAPPER = MAPPER_MMC3
MIRROR_4SCREEN = %0000
IFDEF SM_USA
	NAMETABLE_MIRRORING = %0001
ELSE
	NAMETABLE_MIRRORING = %0000
ENDIF
.endinl

; -----------------------------------------
; NES 2.0 Header — Standard NES-TSROM (MMC3)
;   PRG-ROM : 128 KB (8 x 16 KB)
;   CHR-ROM : 256 KB (32 x 8 KB)
;   PRG-RAM : 8 KB ($6000-$7FFF, volatile shift 7 -> 64 << 7 = 8192 B)
;   Mapper  : 4 (MMC3)
; -----------------------------------------
	.db "NES", $1A
	.db 8                                                          ; 128 KB PRG-ROM
	.db 32                                                         ; 256 KB CHR-ROM
	.db ((INES_MAPPER & %00001111) << 4) | MIRROR_4SCREEN | NAMETABLE_MIRRORING
	.db (INES_MAPPER & %11110000) | %00001000                      ; NES 2.0 identifier
	.db $00                                                        ; Mapper MSB / submapper
	.db $00                                                        ; PRG/CHR size MSB
	.db $07                                                        ; 8 KB PRG-RAM (WRAM)
	.db $00                                                        ; CHR-RAM = 0
	.db $00                                                        ; Timing: NTSC
	.db $00, $00
	.db $01                                                        ; Standard NES/Famicom controllers

; -----------------------------------------
; Macros, Definitions, RAM & Multiplayer Memory
; -----------------------------------------
.include "src/macros.asm"

.enum $0000
.include "src/defs.asm"
.ende

.enum $0000
.include "src/ram.asm"
.ende

.include "src/multiplayer/memory.asm"

; -----------------------------------------
; PRG Banks 0-1 ($8000-$BFFF): Player physics, scroll, camera, title
; -----------------------------------------
.base $8000
.include "src/prg-0-1.asm"
.include "src/multiplayer/camera.asm"
.include "src/multiplayer/transitions.asm"
.include "src/multiplayer/player_carry.asm"
.pad $C000, $FF

; -----------------------------------------
; PRG Banks 2-3 ($8000-$BFFF): Enemies, objects, collisions, HUD
; -----------------------------------------
.base $8000
.include "src/prg-2-3.asm"
.include "src/multiplayer/bank2_fast_tile.asm"
.include "src/multiplayer/object_ownership.asm"
.include "src/multiplayer/collisions.asm"
.pad $C000, $FF

; -----------------------------------------
; PRG Banks 4-5 ($8000-$BFFF): Music engine and song data (untouched)
; -----------------------------------------
.base $8000
.include "src/prg-4-5.asm"
.pad $C000, $FF

; -----------------------------------------
; PRG Banks 6-7 ($8000-$BFFF): Level decoding, palettes
; -----------------------------------------
.base $8000
.include "src/prg-6-7.asm"
.include "src/multiplayer/palettes.asm"
.pad $C000, $FF

; -----------------------------------------
; PRG Banks 8-9 ($8000-$BFFF): Raw level & enemy data (untouched)
; -----------------------------------------
.base $8000
.include "src/prg-8-9.asm"
.pad $C000, $FF

; -----------------------------------------
; PRG Banks A-B ($8000-$BFFF): Bonus Chance, character stats, MP menu & helpers
; -----------------------------------------
.base $8000
.include "src/prg-a-b.asm"
.include "src/multiplayer/player_state.asm"
.include "src/multiplayer/player_collisions.asm"
.include "src/multiplayer/character_select.asm"
.pad $C000, $FF

; -----------------------------------------
; PRG Banks C-D ($8000-$BFFF): Ending & credits
; -----------------------------------------
.base $8000
.include "src/prg-c-d.asm"
.pad $C000, $FF

; -----------------------------------------
; PRG Banks E-F ($C000-$FFFF): Fixed bank (NMI, RESET, Joypads, Render)
; -----------------------------------------
.base $C000
.include "src/prg-e-f.asm"

; -----------------------------------------
; Expanded 256 KB CHR-ROM (generated deterministically from user ROM by build.py)
; -----------------------------------------
.incbin "smb2_mp.chr"
