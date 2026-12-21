# Architecture — `mario-2-4p-nes`

## 1. Hardware Platform
- **Target**: Unmodified physical NTSC Nintendo Entertainment System (NES-001 / NES-101) with standard **NES-TSROM** MMC3 (Mapper 4) cartridge architecture.
- **ROM Layout**: 128 KB PRG-ROM (unchanged from original SMB2), 256 KB CHR-ROM (standard MMC3 8-bit CHR banking, identical capacity to *Super Mario Bros. 3*), 8 KB WRAM (`$6000-$7FFF`, already present on SMB2's TSROM PCB).
- **Controllers**: Native hardware `$4016/$4017` strobe/shift reading.
  - 1P / 2P: Standard 2-controller mode (Four Score optional).
  - 3P / 4P: Real NES Four Score 24-bit read with signature verification (`$10` on port 1, `$20` on port 2) and DPCM-safe double-read consensus.

## 2. Strict Identity Separation
Four orthogonal identifiers are maintained across every subsystem:
- `player_slot` (`0..3`): Simulation index into Structure-of-Arrays (SoA) player state at `$7C00-$7DFF`.
- `controller_id` (`0..3`): Hardware pad index (`MP_PadHeld[0..3]`, `MP_PadPress[0..3]`, `MP_PadRelease[0..3]`).
- `character_id` (`0=Mario, 1=Princess, 2=Toad, 3=Luigi`): Selects physics stats (`MP_AllCharStats`), carry offsets, tile table, eye tile, and palette.
- `render_slot`: Dynamically allocated OAM slots rotated per frame so no player or projectile suffers permanent sprite dropout.

## 3. Single Shared World Execution Model
Each frame runs:
1. **NMI (`Bank E-F`)**: On a busy frame, retain the last complete OAM/CHR pair and run audio; on a complete frame, OAM DMA, CHR bank load, scroll/PPU buffer updates, DPCM-safe Four Score controller read (`4` independent pads), audio engine (once).
2. **Player Update (`Bank 0-1`, single bank switch)**:
   - In 1P mode (`MP_NumPlayers == 1`): Zero-swap fast path executes original `HandlePlayerState` directly in place for cycle-accurate solo parity.
   - In 2P–4P mode: Iterates active living/dying `player_slot`s (`0..MP_NumPlayers-1`), binds compact SoA slice + character physics stats (cached by `MP_CachedStatsChar`), executes original `HandlePlayerState` (preserving exact Mario/Luigi/Peach/Toad acceleration, jump, crouch-jump, float, subpixels, climbing, lifting, throwing), and commits back to SoA.
3. **M5B Cooperative Player Lift, Carry, Resist & Throw (`Bank 0-1`, `player_carry.asm`)**:
   - Native integration with SMB2 lift/carry/throw (`HandlePlayerState_Lifting`, authentic per-character `PickupSpeedAnimation` where Toad lifts fastest, native throw animation/SFX, `MP_PadPress` consumption preventing same-frame throw+lift).
   - Reciprocal direct references (`MP_PlayerCarryKind` / `MP_PlayerCarriedSlot` <-> `MP_PlayerCarriedBy`), forbidding self-carry, multi-carrier, recursive stacks, and cycles; supports 2 simultaneous carried pairs (`P1->P2` & `P3->P4`) and mixed combos.
   - Carried players skip full `HandlePlayerState` + tile collision (saving ~1,500 cycles/carried player) while retaining independent controller input for animated OAM feet-kick resistance (zero movement, zero control leakage) and an exact 6-entry sliding-window rapid-`A` escape (`6` rising edges in `60`f NTSC / `50`f PAL, 0 damage, hop impulse, 30f recapture cooldown).
   - Thrown players remain true players with deterministic single-impact projectile damage against enemies/bosses (zero destruction, zero double-hits, zero friendly fire).
4. **M6 Advanced Asymmetric Predictive Cooperative Camera (`Bank 0-1`, `camera.asm`)**:
   - **Horizontal**: Elastic world-space bounds over independent living non-carried players, directional outbound scroll lock with 100% inward & action freedom, continuous auto-unblock even while holding direction, 12px span + direction-reversal hysteresis, and strict respect for original level limits.
   - **Vertical**: Radically tolerant offscreen simulation (full world physics, Peach float, controls, and real WRAM tile collisions; OAM hidden offscreen), lightweight fixed-point short-horizon prediction (`pred_y = world_y + (y_vel >> 1)`, camera-only), symmetric dominant-group scrolling with zero vertical oscillation, strict distinction between temporary offscreen and real bottomless pit death, and 4-level regrouping culminating in rare verified invisible top-edge emergency reinsertion (`Bank A-B`).
   - 1P mode uses vanilla `GetMoveCameraX` / `DetermineVerticalScroll` untouched.
5. **Dynamic OAM Player Rendering (`Bank 0-1`, `render.asm`)**:
   - HUD occupies `$00-$1F`. Normal rooms use player bodies `$20-$5F` on 75% of frames and `$B0-$EF` on the remaining 25%; the enemy table follows the complementary region. Player rotation advances an extra step on the fourth phase, so each player leads exactly 12 times in the player-first phase and 4 times in the enemy-first phase over 64 completed 4P frames. Eye whites are already baked into existing head tiles; no separate eye sprites are required. Fixed large boss rooms reserve `$60-$9F` for boss sprites, retain player bodies at `$20-$5F`, and allocate other objects at `$A0-$FF`. The hardware eight-sprites-per-scanline limit still applies.
   - Character size rendering follows each resident size flag. 81 ternary mixed-state banks cover large/small/death combinations, plus 18 mixed-size 2P combo banks. A newly dying 2P slot temporarily selects the shared state layout. Authentic source death halves use horizontal symmetry; no rotated walking tiles. Small poses lower OAM by 8px to retain visible foot alignment.
   - Uses dynamic per-area palette assignment (`MP_CharPalette[0..3]`) leaving all enemy palettes (`1..3`) uncorrupted while dedicating Palette `0` to players.
6. **Single Shared Enemy / Object World (`Bank 2-3`, single bank switch)**:
   - `AreaMainRoutine` runs **once** per frame with O(1) `MP_TileFlags` & `MP_RenderIsSpecial` WRAM tables.
   - `MP_ObjectOwner[0..8]` enforces strict single-ownership for carried vegetables, enemies, bombs, keys, potions, blocks, and POW blocks.
   - Enemy-vs-player collision checks all active players in the single `X==0` pass with tight AABB rejection and deferred context binding.
7. **Shared Transitions, Health, Respawn, HUD & Cold Lifecycle (`Bank A-B` / `Bank E-F`)**:
   - Atomic single-transaction `MP_TransitionOwner` across doors, jars, vines, Subspace, rockets, and Hawkmouth gates (`MP_CarryOverOwner` preserves Key owner across rooms).
   - Cold lifecycle helpers (Level/Area init, Pit death, Respawn, CarryLink release, Level 4 emergency reinsertion, Continue, Bonus Chance, 4-char credits) dispatch cleanly to Bank A-B (`MP_BankA_ColdDispatch`) with zero hot-frame bank switches.
