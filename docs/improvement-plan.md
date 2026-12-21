# Prioritized improvement plan — 2026-12-19

Current PRG1 candidate I: 94c615d11c52a5a8bdb1a01bcd7b97c64320c7ecf8d2abb7cb5174110270406a.
NTSC budget 29,780.5 cycles. Peak 30,064 (283.5 above budget); 29/240 NMI lag frames.
All figures below are engineering targets, not validated savings. Keep the canonical ROM read-only.

| Priority | Work | Potential / exit criterion |
|---|---|---|
| 1 | Profile per-object cost in the six-object/four-bubble frames, reclaim 64–128 B in PRG bank 2–3 by relocating cold multiplayer helpers to verified free space; optimize only proven redundant work. | Dominant measured bottleneck: +5,851 world cycles on over-budget samples. First target 1,000–1,500 peak cycles; no reduced enemy count, skipped collisions, or timing changes. |
| 2 | Profile player context load, stat binding, movement and render subroutines on the same worst frames; optimize custom multiplayer glue and no-op paths. | Player cost is +2,000 cycles on over-budget samples; target another 400–900 peak cycles, exact solo trace and all 456 carry relations. |
| 3 | Add deterministic dense-room scenarios with 1–4 players, thrown objects, invulnerability, tight overlaps, camera/transition conditions and record CPU/lag for each. | Prevent tuning to a single input sequence; require 0 gameplay lag and peak <= NTSC budget, preferably headroom. |
| 4 | Investigate the failed scripted extra-situations Subspace entry, logging door existence, position, player state and camera before pressing Up. | Distinguish test setup failure from real blocked transition. Preserve both passing and failing videos. |
| 5 | Improve visual audit coverage: controlled captures of every boss, doors/warps, subspace return, climb, death/respawn, 1–4 controller permutations, simultaneous lifts and HUD. | No permanent sprite loss or wrong ownership; count OAM allocation and scanline clipping distinctly. |
| 6 | Validate end-to-end campaign, real NES/Four Score, flashcart and DPCM stress only after emulator performance gates pass. | Formal HARDWARE VALIDATED status must remain NOT STARTED until physically verified. |

## Candidate comparison (same NTSC stress fixture)

| Candidate | Wart peak | p95 | Lag | Decision |
|---|---:|---:|---:|---|
| Dec 14 | 31935 | 30955 | 46 | reference |
| A | 31806 | 30834 | 46 | carry fast paths |
| B | 31917 | 30955 | 46 | reject spatial ordering |
| C | 32534 | 31367 | 55 | reject group bubble predicate |
| D | 32071 | 31045 | 48 | reject pair-pass cache |
| E | 31955 | 30983 | 46 | reject PvP eligibility cache |
| F | 31669 | 30771 | 46 | retain lift proximity optimization |

Targets are deliberately not added as guaranteed gains: stage maxima are not simultaneous and the gap varies by frame. The hardware budget remains unchanged. Full logs, raw trace, and captures are under artifacts/audit-20261219.

## Sprite and Wart follow-up candidates

| Candidate | Wart peak | p95 | Lag | Decision |
|---|---:|---:|---:|---|
| Graphics A | 31732 | 30839 | 46 | sprite mechanism fixes |
| B | 32134 | — | 55 | reject grouped bubble predicate |
| C | 31396 | 30163 | 50 | reject aggressive dispatch |
| D | 31253 | 30022 | 49 | reject on lag count |
| E | 31592 | 30697 | 46 | conservative fallback |
| F | 31612 | 30717 | 46 | stale normal-state attribute fix |
| G | 31361 | 30480 | 43 | retain direct alive-state dispatch |

Next: use 52 bytes recovered in bank 2–3 to optimize the measured shared-world hot path; profile exact per-bubble update, collision and OAM costs. Investigate repeated fixed-boss enemy OAM allocation separately; preserve fair visible projectile coverage. Continue player-context optimization only after equivalence checks. The new OAM audit and CHR geometry regression must remain green.

## 2026-12-20 follow-up

| Candidate | Wart peak | p95 | Lag | Decision |
|---|---:|---:|---:|---|
| A | 30824 | 29959 | 46 | size/death, coherent NMI transfer |
| B | 30656 | 29410 | 49 | reject dispatch combination |
| C | 30697 | 29814 | 44 | collision dispatch |
| D | 30569 | 29228 | 40 | visible screen-bounds fast path |
| E | 30449 | 29143 | 39 | idle object timer path |
| F | 30290 | 29298 | 34 | direct bubble behavior |
| G | 30195 | 29206 | 34 | direct Wart/bubble render dispatch |
| H | 31548 | 29704 | 41 | reject alternate sprite Y stores |
| I | 30064 | 29300 | 29 | retain guarded bubble OAM fast path |

Next priorities: improve equivalent hot player-context and collision operations; preserve the new 243-case state bank matrix and real-death chapter. Quantify busy NMI vs work-cycle samples and require zero lag, not just p95 below budget. Continue to avoid reducing enemy count or simulation.
