#!/usr/bin/env python3
"""Automated Milestone 5 test: 4P simultaneous pull/carry/throw, anti-duplication,
and independent per-player enemy damage, death & safe respawn."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.profiling.emulator_runner import run_fceux_json


def main() -> int:
    rom = ROOT / "roms" / "smb2_4p.nes"
    lua = ROOT / "tests" / "lua" / "test_4p_objects_enemies.lua"
    run_info, data = run_fceux_json(rom, lua, fourscore=True, timeout_s=45.0)
    ok = (not run_info["timed_out"]) and bool(data.get("pass"))
    tag = "PASS" if ok else "FAIL"
    print(f"[{tag}] M5 4P Objects, Ownership & Enemy Collisions ({run_info['elapsed_s']}s)")
    print(f"  grass_found      : {data.get('grass_found')}")
    print(f"  conflict_winners : {data.get('conflict_winners')} (want 1)")
    print(f"  max_simul_held   : {data.get('max_simul_held')} (want 4)")
    print(f"  p3_damaged/died/respawned: {data.get('p3_damaged')} / {data.get('p3_died')} / {data.get('p3_respawned')}")
    if data.get("failures"):
        print(f"  FAILURES: {data['failures']}")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
