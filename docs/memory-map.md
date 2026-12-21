# Super Mario Bros. 2 (NES) Memory & Bank Map

## 1. Internal RAM (`$0000-$07FF`, 2 KB)

| Range | Purpose | Multiplayer Notes |
|---|---|---|
| `$0000-$000F` | Scratch / temp registers | Shared scratch |
| `$0010` | Global frame counter (`byte_RAM_10`) | Shared world clock |
| `$0011-$0013` | `ScreenUpdateIndex`, `byte_RAM_12` (enemy loop index), `BreakStartLevelLoop` | Shared |
| `$0014-$0077` | Player (`+0`) & Enemy (`+1..+9`) X/Y hi/lo, vel X/Y, state, collision, attrib, move dir | Player slot (`+0`) acts as active-player window during `HandlePlayerState`; Enemies (`+1..+9`) stay shared |
| `$0078` | Unused ("FOR RENT") | **Allocated: `MP_CurrentSlot`** (active simulation slot `0..3`) |
| `$0079-$0081` | `EnemyVariable[9]` | Shared |
| `$0082-$0085` | `PlayerStateTimer`, `FreeSubconsTimer`, `PlayerWalkFrameCounter`, `DamageInvulnTime` | Per-player (except `FreeSubconsTimer`) |
| `$0086-$008E` | `ObjectTimer1[8]`, `FreeSubconsCorkCounter` | Shared |
| `$008F` | `CurrentCharacter` (`0=Mario, 1=Princess, 2=Toad, 3=Luigi`) | Active player's `character_id` |
| `$0090-$0098` | `ObjectType[9]` | Shared |
| `$0099-$009E` | `PlayerInAir`, `PlayerDucking`, `PlayerWalkFrame`, `HoldingItem`, `PlayerDirection`, `PlayerRidingTimer` | Per-player |
| `$009F-$00B9` | `ObjectAnimationTimer[9]`, `ObjectBeingCarriedTimer[9]`, `EnemyArray_B1[9]` | Shared (paired with `MP_ObjectOwner[9]`) |
| `$00BA` | `MoveCameraX` | Shared camera output |
| `$00BB-$00C4` | Music & SFX ZP pointers/timers | Shared audio engine |
| `$00C5-$00C6` | Unused ("FOR RENT") | **Allocated: `MP_Temp0`, `MP_Temp1`** (fast ZP scratch for MP routines) |
| `$00C7` | `PlayerAnimationFrame` | Per-player |
| `$00C8-$00F4` | Scroll mirrors, PPU update buffers/pointers, NMI wait flag, level orientation | Shared |
| `$00F5-$00F8` | `Player1/2JoypadPress`, `Player1/2JoypadHeld` | Active player input window (`$F5/$F7`) during player update; P1/P2 raw updated in NMI |
| `$00F9-$00FB` | Unused ZP (verified unreferenced in gameplay) | **Allocated: `MP_OAMCursor`, `MP_OAMBase`, `MP_RenderRotate`** |
| `$00FC-$00FF` | `PPUScrollYMirror`, `PPUScrollXMirror`, `PPUMaskMirror`, `PPUCtrlMirror` | Shared PPU mirrors |
| `$0100-$01FF` | Stack + `$0100` (`StackArea` NMI mode flags) | Shared |
| `$0200-$02FF` | OAM DMA shadow buffer (`SpriteDMAArea`, 64 sprites) | Shared, dynamically allocated |
| `$0300-$03FF` | `PPUBuffer_301`, scrolling tile/attribute buffers | Shared |
| `$0400-$04FF` | `SpriteFlickerSlot`, subpixels, locks, screen coords, enemy timers/HP/hitboxes, health, timers, `GameMode`, `ExtraLives` | Player fields mirrored into SoA; enemy/world fields stay shared |
| `$0500-$05C5` | Scroll backups, level/area state, `CharacterStatsRAM` (`$0546-$055C`), RNG, contributors, `Continues` | `CharacterStatsRAM` switched via `MP_CachedStatsChar` |
| `$05C6-$05EB` | **38 bytes FREE internal RAM** | **Allocated for hot Four Score / controller arrays (`$05C6-$05DF`) & MP flags (`$05E0-$05EB`)** |
| `$05EC-$06FF` | Music engine state, queues, PPU text buffers, `MMC3PRGBankTemp`, `PlayerCurrentSize`, CHR bank mirrors | Shared (`PlayerCurrentSize` per-player) |
| `$0700-$07FF` | `SubAreaTileLayout` (256B) | Shared |

## 2. Cartridge PRG-RAM (`$6000-$7FFF`, 8 KB, NES-TSROM)

| Range | Purpose | Size |
|---|---|---|
| `$6000-$70FF` | `DecodedLevelData` (10 pages max) | 4352 B |
| `$7100-$72FF` | Hitboxes, title card PPU buffer, warp/continue buffers, `EnemyPlayerCollisionTable_RAM`, `WartOAMOffsets_RAM` | 512 B |
| `$7300-$73FF` | **FREE WRAM** (256 B) | Reserved (HUD/transition buffers) |
| `$7400-$77FF` | `PPUBuffer_BonusChanceLayout` | 1024 B |
| `$7800-$78FF` | `RawLevelData` | 256 B |
| `$7900-$79FF` | **FREE WRAM** (256 B) | Reserved |
| `$7A00-$7AFF` | `RawJarData` | 256 B |
| `$7B00-$7BFF` | `RawEnemyDataAddr` | 256 B |
| `$7C00-$7CB7` | **ALLOCATED: Resident 4-Player SoA State (`MP_Player*`, 4B × 46 arrays)** | 184 B |
| `$7CB8-$7CFF` | **FREE WRAM** (former renderer cache relocated to avoid overlap) | 72 B |
| `$7D00-$7DFF` | **ALLOCATED: Boot-Cached `MP_TileFlags` O(1) Tile Collision/Climb/Hazard LUT (256 B)** | 256 B |
| `$7E00-$7E6F` | **ALLOCATED: All 4 Characters' Original Physics Stats (`MP_AllCharStats`, 92 B) + Offsets (4 B) + Palettes (16 B)** | 112 B |
| `$7E70-$7E7F` | **FREE WRAM** (16 B) | Reserved |
| `$7E80-$7EAF` | **ALLOCATED: Object Ownership (`MP_ObjectOwner[9]`, `MP_ObjectThrower[9]`), Menu State, Camera Bounds, `MP_CarryOverOwner`** | 48 B |
| `$7EB0-$7EF4` | **ALLOCATED: M5B Player Lift/Carry/Resist/Escape/Throw State (`MP_PlayerCarryKind`, `CarriedSlot`, `CarriedBy`, `LiftTimer`, `Resist*`, `RecapCooldown`, `Thrown*`, 24B `MP_EscapeHist` sliding window)** | 69 B |
| `$7F00-$7F1B` | Upstream `ItemCarryYOffsetsRAM` (28 B — strictly preserved!) | 28 B |
| `$7F20-$7F3D` | **ALLOCATED: M6 Advanced Asymmetric Predictive Camera State (`MP_CamLockFlags`, `OffscreenMask`, `OffscreenFrames[4]`, `PredYHi/Lo[4]`, `VertLevel`, `EmergCount/Slot/Cause`, `UnblockCount`, `VertBotHi/Lo`, hysteresis)** | 30 B |
| `$7F3E-$7F48` | **ALLOCATED: PvP head-support and push scratch** | 11 B |
| `$7F49-$7F91` | **ALLOCATED: Boot-cached `MP_RenderIsSpecial` custom renderer dispatch table** | 73 B |
| `$7F92` | **ALLOCATED: `MP_RenderLayout`** (selected once per frame) | 1 B |
| `$7F93-$7FFF` | **FREE WRAM** | 109 B |

## 3. PRG-ROM Bank Map (128 KB, MMC3 Mapper 4 — No PRG Expansion Needed)

| Bank Pair | CPU Window | Vanilla Role | Remaining Free Space (Final Build) | Multiplayer Allocation |
|---|---|---|---|---|
| 0-1 (`PRGBank_0_1`) | `$8000-$BFFF` | Title screen, scroll, `HandlePlayerState`, tile collision | **414 B (`$BE62`)** | Hot 4P loop (`player_update.asm`), 4P OAM renderer (`render.asm`), M5B carry/resist/escape/throw (`player_carry.asm`), M6 predictive camera (`camera.asm`), transitions |
| 2-3 (`PRGBank_2_3`) | `$8000-$BFFF` | `AreaMainRoutine`, enemies, collisions, `CarryObject`, HUD | **70 B (`$BFBA`)** | Fast enemy tile lookup (`bank2_fast_tile.asm`), `MP_CarryObject`, 4P collision dispatcher + thrown-player-vs-enemy (`collisions.asm`), O(1) `RenderSprite` jump table, boss OAM isolation |
| 4-5 (`PRGBank_4_5`) | `$8000-$BFFF` | Music & SFX engine + song data | **9,215 B (`$A3EF`)** | Untouched (preserve exact audio timing) |
| 6-7 (`PRGBank_6_7`) | `$8000-$BFFF` | Level decoder & palette loader | **9,766 B (`$99DA`)** | Dynamic multiplayer area palette allocator (`palettes.asm`) |
| 8-9 (`PRGBank_8_9`) | `$8000-$BFFF` | Raw level & enemy data | **4,285 B (`$B025`)** | Untouched |
| A-B (`PRGBank_A_B`) | `$8000-$BFFF` | Title card, Bonus Chance, `CharacterStats` | **11,534 B (`$92F2`)** | Full 1–4P Character Select (`character_select.asm`), boot WRAM LUT copy, `MP_BankA_ColdDispatch` (cases 0–13: Continue, Lives, Credits, CarryLink release, Rocket drop, 1-UP, Mushroom, Level 4 emergency reinsertion, Level/Area init, Pit death, Respawn) |
| C-D (`PRGBank_C_D`) | `$8000-$BFFF` | Ending & credits | **11,201 B (`$943F`)** | Untouched |
| E-F (`PRGBank_E_F`) | `$C000-$FFFF` (fixed) | NMI, RESET, Joypads, CHR/PRG bankswitch, `RunFrame`, `RenderPlayer` | **108 B** (`$EFED`, `$FF3E`, `$FFA4`) | DPCM-safe Four Score driver (`controllers.asm`), 4P HUD & Bank A-B trampoline (`hud.asm`), collision bind/commit & Phanto helpers (`bankf_helpers.asm`) |

## 4. CHR-ROM Map (256 KB, Standard NES-TSROM MMC3)

- Banks `$00-$7F` (128 KB): **100% original SMB2 CHR extracted at build time** from user's ROM. Used verbatim in 1-Player mode.
- Banks `$80-$85` (6 × 1 KB): **2-Player combo sprite banks** (`R2`), 6 pairs (`M+L`, `M+P`, `M+T`, `L+P`, `L+T`, `P+T`), giving 16 genuine 8×16 tile pairs per character.
- Bank `$88` (1 KB): **3P/4P all-4-characters sprite bank** (`R2`), packing all 4 characters (`Mario`, `Princess`, `Toad`, `Luigi`) simultaneously at 8 genuine 8×16 pairs each (`$00..$3E`).
- Banks `$A0-$F0`: 81 ternary state combinations (digit 0=large, 1=small, 2=death for each character; index = sum(state × 3^character)).
- Banks `$89-$8F`, `$F1-$FB`: 18 mixed-size 2P combination banks. All-large 2P banks remain `$80-$85`.
- ZP `$F9`: active renderer layout (1=2P combo, 2=4-character state bank).
- Banks `$90-$9F` (8 × 2 KB): **Multiplayer animated BG banks** (`R1`), identical to `$18-$27` plus Puff-of-Smoke relocated to empty slots `$EC-$F3` and extra character duck/pose tiles in `$DE/$DF`, `$F6/$F7`, `$F8/$F9` (giving 9+ genuine 8×16 pairs per character in 3P/4P with zero lost BG or enemy tiles).
