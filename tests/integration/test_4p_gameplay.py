#!/usr/bin/env python3
"""Run 4-Player Level 1-1 integration, physics, OAM, camera, and CPU cycle benchmark."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT_DIR / "tools" / "profiling"))

from emulator_runner import parse_nl_symbols, run_fceux_json


def main() -> int:
    rom_path = ROOT_DIR / "roms" / "smb2_4p.nes"
    lua_path = ROOT_DIR / "tests" / "lua" / "test_4p_level1_1.lua"
    syms = parse_nl_symbols(ROOT_DIR / "build" / "symbols")

    run_info, data = run_fceux_json(
        rom_path,
        lua_path,
        fourscore=True,
        timeout_s=45.0,
        config={
            "addr_nmi": hex(syms["NMI"]),
            "addr_nmi_exit": hex(syms["NMI_Exit"]),
            "addr_wait_nmi": hex(syms["WaitForNMI"]),
        },
    )
    ok = (not run_info["timed_out"]) and bool(data.get("pass"))
    wc = data.get("work_cycles", {})
    nc = data.get("nmi_cycles", {})
    print(f"[{'PASS' if ok else 'FAIL'}] 4P Level 1-1 [Peach, Toad, Luigi, Mario] ({run_info['elapsed_s']}s)")
    print(f"  outdoor      : {data.get('reached_outdoor')}")
    print(f"  jump heights : {data.get('jump_heights')} (Peach, Toad, Luigi, Mario)")
    print(f"  air frames   : {data.get('air_frames')} (peach_floated={data.get('peach_floated')})")
    print(
        f"  CPU work     : n={wc.get('n')} mean={wc.get('mean')} p95={wc.get('p95')} "
        f"p99={wc.get('p99')} max={wc.get('max')} headroom={wc.get('headroom_pct_at_max')}% lag={data.get('lag_frames')}"
    )
    print(f"  CPU NMI      : mean={nc.get('mean')} max={nc.get('max')}")
    if not ok:
        print("  FAILURES:", data.get("failures") or run_info)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
