#!/usr/bin/env python3
"""Unified FCEUX audit suite: M5C solid PvP collisions, head-standing, Toad-lifts-Mario visibility,
4 individual HUD health bars, Small floor-flush, mirrored 4P Duck, and World 2-1 / 7-2 Wart CHR integrity."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.profiling.emulator_runner import run_fceux_json


def main() -> int:
    rom = ROOT / "roms" / "smb2_4p.nes"
    lua = ROOT / "tests" / "lua" / "test_4p_pvp_sprite_hud.lua"
    shot_dir = ROOT / "artifacts" / "verify_shots"
    shot_dir.mkdir(parents=True, exist_ok=True)

    run, res = run_fceux_json(
        rom, lua, fourscore=True, timeout_s=60.0, config={"shot_dir": str(shot_dir)}
    )
    functional_ok = (not run["timed_out"]) and bool(res.get("pass"))
    performance_ok = res.get("lag_frames") == 0
    ok = functional_ok and performance_ok
    print(f"[{'PASS' if functional_ok else 'FAIL'}] Unified PvP + Sprite + HUD + Toad-Mario + CHR functional audit ({run['elapsed_s']}s)")
    print(f"[{'PASS' if performance_ok else 'FAIL'}] PvP zero-lag requirement")
    print(f"  play_frames / lag : {res.get('play_frames')} / {res.get('lag_frames')}")
    if res.get("lag_context"):
        print(f"  lag context       : {res['lag_context']}")
    print(f"  toad_lifts_mario  : checked={res.get('lift_checked')}f toad_missing={res.get('toad_missing')} mario_missing={res.get('mario_missing')}")
    print(f"  screenshots       : {shot_dir}")
    if res.get("failures"):
        print(f"  FAILURES          : {res['failures']}")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
