#!/usr/bin/env python3
"""Automated Milestone M5B validation suite (FCEUX exclusive):
  1. Real-boot 4P full behavioral & edge-case suite (12 directed char pairs,
     Toad fast lift, Luigi jump carry, Peach float carry, visual feet-kick OAM
     resistance, 6x rapid-A escape + held/spaced/other-pad rejections, 30f cooldown,
     mutual/4P conflict, recursive stack refusal, 2 simultaneous pairs, mixed combo,
     target-holding-object drop, wall/platform/enemy throws, carrier/carried deaths,
     area transition cleanup).
  2. Exhaustive 64-assignment / 456-directed-relation matrix across 1P (4),
     2P (12 -> 24), 3P (24 -> 144), and 4P (24 -> 288) in FCEUX!
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.profiling.emulator_runner import run_fceux_json


def main() -> int:
    rom = ROOT / "roms" / "smb2_4p.nes"
    all_ok = True

    # Part 1: Full real-boot behavioral & edge-case suite
    lua_main = ROOT / "tests" / "lua" / "test_4p_player_carry.lua"
    run1, d1 = run_fceux_json(rom, lua_main, fourscore=True, timeout_s=60.0)
    ok1 = (not run1["timed_out"]) and bool(d1.get("pass")) and d1.get("lag_frames") == 0
    all_ok = all_ok and ok1
    print(f"[{'PASS' if ok1 else 'FAIL'}] M5B Full 4P Player Lift/Carry/Resist/Escape/Throw ({run1['elapsed_s']}s)")
    print(f"  12 directed pairs : {d1.get('pairs_passed')}/12  resist_OAM_verified={d1.get('resist_oam_verified')}/12")
    print(f"  lift frames       : {d1.get('lift_frames')} (Toad fastest)")
    print(f"  special carries   : luigi_jump={d1.get('luigi_jump_carry')} peach_float={d1.get('peach_float_carry')} enemy_hit={d1.get('enemy_hit_by_thrown_player')}")
    print(f"  play_frames / lag : {d1.get('play_frames')} / {d1.get('lag_frames')}")
    if d1.get("failures"):
        print(f"  FAILURES: {d1['failures']}")

    # Part 2: Exhaustive 64-assignment / 456-directed-relation matrix (1P, 2P, 3P, 4P)
    lua_mat = ROOT / "tests" / "lua" / "test_4p_player_carry_matrix.lua"
    tot_assign = 0
    tot_rel = 0
    tot_rel_pass = 0
    matrix_ok = True
    for mode, fs in [("1p", False), ("2p", False), ("3p", True), ("4p", True)]:
        runm, dm = run_fceux_json(
            rom,
            lua_mat,
            fourscore=fs,
            config={"matrix_mode": mode},
            timeout_s=90.0,
        )
        okm = (not runm["timed_out"]) and bool(dm.get("pass"))
        matrix_ok = matrix_ok and okm
        a_n = int(dm.get("assignments_tested", 0))
        r_n = int(dm.get("relations_tested", 0))
        r_p = int(dm.get("relations_passed", 0))
        tot_assign += a_n
        tot_rel += r_n
        tot_rel_pass += r_p
        print(f"[{'PASS' if okm else 'FAIL'}] M5B Matrix {mode.upper()} : assignments={a_n} relations={r_p}/{r_n} ({runm['elapsed_s']}s)")
        if dm.get("failures"):
            print(f"  FAILURES ({mode}): {dm['failures'][:10]}")

    expected_ok = (tot_assign == 64 and tot_rel == 456 and tot_rel_pass == 456)
    matrix_ok = matrix_ok and expected_ok
    all_ok = all_ok and matrix_ok
    print(f"[{'PASS' if matrix_ok else 'FAIL'}] M5B TOTAL MATRIX: assignments={tot_assign}/64 directed_relations={tot_rel_pass}/{tot_rel} (want 456)")
    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
