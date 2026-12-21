#!/usr/bin/env python3
"""Automated Milestone M6 Advanced Asymmetric Predictive Cooperative Camera Suite (FCEUX exclusive):
  1. Full Vertical + Horizontal + M5B Camera behavioral & edge-case suite:
     - World 1-1 initial shaft drop (Peach floats high offscreen, OAM hidden, full physics/controls,
       short-horizon prediction accuracy, natural top-edge re-entry, 0 emergency reinsertions)
     - 1, 2, and 3 players simultaneously offscreen vertically
     - Carried pair drop as 1 unit + mid-fall 6x-A escape
     - Stranded player on top ledge -> verified Level 4 invisible emergency reinsertion (open tile, 0 HP loss)
     - Strict distinction: temporary vertical offscreen below (survives) vs real bottomless pit (dies)
     - Horizontal elastic opposite-edge lock, inward action freedom, continuous auto-unblock with HELD direction
     - Rapid direction reversals (zero horizontal oscillation), 2 carried pairs, thrown player, Dead/Out ignore
  2. Exhaustive World 1-1 initial drop across ALL 64 character assignments (4x1P + 12x2P + 24x3P + 24x4P)!
"""

from __future__ import annotations

import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.profiling.emulator_runner import run_fceux_json


def main() -> int:
    rom = ROOT / "roms" / "smb2_4p.nes"
    rom_sha = hashlib.sha256(rom.read_bytes()).hexdigest()
    all_ok = True
    print(f"ROM SHA-256: {rom_sha}")

    # Part 1: Full Horizontal + Vertical + M5B + Level 4 Emergency Camera Suite
    lua_cam = ROOT / "tests" / "lua" / "test_4p_camera.lua"
    run1, d1 = run_fceux_json(rom, lua_cam, fourscore=True, timeout_s=60.0)
    ok1 = (not run1["timed_out"]) and bool(d1.get("pass"))
    all_ok = all_ok and ok1
    print(f"[{'PASS' if ok1 else 'FAIL'}] M6 Advanced Asymmetric Predictive Camera Suite ({run1['elapsed_s']}s)")
    print(f"  play_frames / lag  : {d1.get('play_frames')} / {d1.get('lag_frames')}")
    print(f"  pred_accuracy      : {d1.get('pred_accuracy')}  max_offscreen_dur={d1.get('max_offscreen_dur')}f")
    print(f"  oscillations (H/V) : {d1.get('h_oscillations')} / {d1.get('v_oscillations')}  unblocks={d1.get('unblock_count')}  emerg_L4_ok={d1.get('emerg_reinsert_tested')}")
    if d1.get("failures"):
        print(f"  FAILURES: {d1['failures']}")

    # Part 2: World 1-1 Initial Drop across ALL 64 Character Assignments
    lua_w11 = ROOT / "tests" / "lua" / "test_4p_camera_w11_64.lua"
    tot_tested = 0
    tot_passed = 0
    tot_emerg = 0
    tot_lag = 0
    for mode, fs in [("1p", False), ("2p", False), ("3p", True), ("4p", True)]:
        runm, dm = run_fceux_json(
            rom,
            lua_w11,
            fourscore=fs,
            config={"matrix_mode": mode},
            timeout_s=90.0,
        )
        okm = (not runm["timed_out"]) and bool(dm.get("pass"))
        all_ok = all_ok and okm
        t_n = int(dm.get("assignments_tested", 0))
        p_n = int(dm.get("assignments_passed", 0))
        e_n = int(dm.get("total_emerg_reinsertions", 0))
        l_n = int(dm.get("lag_frames", 0))
        tot_tested += t_n
        tot_passed += p_n
        tot_emerg += e_n
        tot_lag += l_n
        print(
            f"[{'PASS' if okm else 'FAIL'}] M6 W1-1 Drop {mode.upper()} : {p_n}/{t_n} passed  "
            f"peach_offscreen={dm.get('peach_offscreen_natural')}  max_off={dm.get('max_offscreen_frames')}f  "
            f"emerg={e_n}  lag={l_n} ({runm['elapsed_s']}s)"
        )
        if dm.get("failures"):
            print(f"  FAILURES ({mode}): {dm['failures'][:10]}")

    all_ok = all_ok and (tot_tested == 64 and tot_passed == 64 and tot_emerg == 0 and tot_lag == 0)
    print(f"[{'PASS' if all_ok else 'FAIL'}] M6 W1-1 TOTAL 64-ASSIGNMENT DROP: {tot_passed}/{tot_tested} passed  emerg={tot_emerg}  lag={tot_lag}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
