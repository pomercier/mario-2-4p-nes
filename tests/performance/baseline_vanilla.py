#!/usr/bin/env python3
"""Run and record the vanilla SMB2 PRG1 baseline across all 4 characters."""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT_DIR / "tools" / "profiling"))

from emulator_runner import run_fceux_json
from source_reference import require_source_rom

CHAR_NAMES = {0: "Mario", 1: "Princess", 2: "Toad", 3: "Luigi"}


def main() -> int:
    rom_path = require_source_rom()
    lua_path = ROOT_DIR / "tests" / "lua" / "baseline_solo.lua"

    results = {}
    for cid in (0, 3, 2, 1):
        run_info, data = run_fceux_json(
            rom_path,
            lua_path,
            fourscore=False,
            timeout_s=30.0,
            config={
                "char_id": cid,
                # Use PRG1 vanilla hooks, never the multiplayer symbol map.
                "addr_nmi": "0xEB94",
                "addr_nmi_exit": "0xEC67",
                "addr_wait_nmi": "0xEAB1",
            },
        )
        if run_info["timed_out"] or run_info["returncode"] != 0 or not data:
            print(f"FAIL {CHAR_NAMES[cid]}: {run_info}")
            return 1
        if not (
            data.get("selected_char") == cid
            and data.get("reached_outdoor") is True
            and data.get("lag_frames") == 0
            and data.get("trace")
            and data.get("work_cycles", {}).get("n", 0) > 0
            and data.get("nmi_cycles", {}).get("n", 0) > 0
        ):
            print(f"FAIL {CHAR_NAMES[cid]}: incomplete or invalid reference trace")
            return 1
        results[CHAR_NAMES[cid]] = data
        wc = data["work_cycles"]
        nc = data["nmi_cycles"]
        print(
            f"{CHAR_NAMES[cid]:8s} (char={data['selected_char']}): outdoor={data['reached_outdoor']} "
            f"end=({data['final_xhi']}:{data['final_xlo']:02X},{data['final_ylo']:02X}) "
            f"lag={data['lag_frames']} "
            f"work[mean={wc['mean']:.0f} p95={wc['p95']} p99={wc['p99']} max={wc['max']} headroom={wc['headroom_pct_at_max']:.1f}%] "
            f"nmi[mean={nc['mean']:.0f} max={nc['max']}] ({run_info['elapsed_s']}s)"
        )

    out_file = ROOT_DIR / "artifacts" / "baseline_vanilla_prg1.json"
    out_file.parent.mkdir(parents=True, exist_ok=True)
    out_file.write_text(json.dumps(results, indent=2))
    print(f"Saved baseline to {out_file}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
