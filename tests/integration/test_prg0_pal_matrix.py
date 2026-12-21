#!/usr/bin/env python3
"""Automated Milestone M10 validation (FCEUX exclusive):
  - Deterministic PRG0 & PRG1 builds (exact official vanilla SHA-256 for both PRG0 & PRG1,
    and bit-for-bit reproducibility of 4P ROM builds).
  - PRG0 4P ROM live FCEUX validation (4P gameplay + M5B player carry + M6 camera).
  - PAL 50 Hz (--pal 1 in FCEUX) live validation (4P gameplay + Four Score + M5B + M6).
  - Optional xdelta3 patch round-trip verification when xdelta3 is installed.
"""

from __future__ import annotations

import hashlib
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.profiling.emulator_runner import run_fceux_json
from tools.profiling.source_reference import require_source_rom

PRG0_OFFICIAL_SHA = "47ba60fad332fdea5ae44b7979fe1ee78de1d316ee027fea2ad5fe3c0d86f25a"
PRG1_OFFICIAL_SHA = "6ca47e9da206914730895e45fef4f7393e59772c1c80e9b9befc1a01d7ecf724"


def sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def run_build(args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(ROOT / "build.py"), *args],
        cwd=str(ROOT),
        text=True,
        capture_output=True,
        check=False,
    )


def main() -> int:
    src_rom = require_source_rom()
    all_ok = True

    with tempfile.TemporaryDirectory(prefix="m2_4p_m10_") as tmp:
        td = Path(tmp)

        # 1. Exact Vanilla PRG0 & PRG1 SHA-256 verification
        v_prg0 = td / "vanilla_prg0.nes"
        v_prg1 = td / "vanilla_prg1.nes"
        r0 = run_build(["--vanilla", "--target", "prg0", str(src_rom), str(v_prg0)])
        r1 = run_build(["--vanilla", "--target", "prg1", str(src_rom), str(v_prg1)])
        ok_v0 = r0.returncode == 0 and v_prg0.is_file() and sha256(v_prg0) == PRG0_OFFICIAL_SHA
        ok_v1 = r1.returncode == 0 and v_prg1.is_file() and sha256(v_prg1) == PRG1_OFFICIAL_SHA
        all_ok = all_ok and ok_v0 and ok_v1
        print(f"[{'PASS' if ok_v0 else 'FAIL'}] Vanilla PRG0 exact SHA-256: {sha256(v_prg0) if v_prg0.is_file() else 'BUILD_ERR'}")
        print(f"[{'PASS' if ok_v1 else 'FAIL'}] Vanilla PRG1 exact SHA-256: {sha256(v_prg1) if v_prg1.is_file() else 'BUILD_ERR'}")

        # 2. Deterministic PRG1 4P build check (2 independent builds -> identical SHA-256)
        mp_prg1_a = td / "mp_prg1_a.nes"
        mp_prg1_b = td / "mp_prg1_b.nes"
        mp_prg0 = td / "mp_prg0.nes"
        ra = run_build(["--target", "prg1", str(src_rom), str(mp_prg1_a)])
        rb = run_build(["--target", "prg1", str(src_rom), str(mp_prg1_b)])
        rp0 = run_build(["--target", "prg0", str(src_rom), str(mp_prg0)])
        ok_det = (
            ra.returncode == 0 and rb.returncode == 0 and rp0.returncode == 0
            and sha256(mp_prg1_a) == sha256(mp_prg1_b)
        )
        all_ok = all_ok and ok_det
        print(f"[{'PASS' if ok_det else 'FAIL'}] Deterministic 4P PRG1 SHA-256: {sha256(mp_prg1_a) if mp_prg1_a.is_file() else 'ERR'}")
        print(f"       Built 4P PRG0 SHA-256        : {sha256(mp_prg0) if mp_prg0.is_file() else 'ERR'}")

        # 3. Optional xdelta3 patch generation & round-trip apply test
        if shutil.which("xdelta3") and ok_v1 and mp_prg1_a.is_file():
            patch_path = td / "smb2_4p.xdelta"
            mp_patched = td / "mp_from_patch.nes"
            rx = run_build(["--target", "prg1", "--xdelta", str(patch_path), str(src_rom), str(td / "mp_x.nes")])
            ok_x = rx.returncode == 0 and patch_path.is_file()
            if ok_x:
                ap = subprocess.run(
                    ["xdelta3", "-d", "-s", str(src_rom), str(patch_path), str(mp_patched)],
                    capture_output=True, text=True, check=False
                )
                ok_x = ap.returncode == 0 and mp_patched.is_file() and sha256(mp_patched) == sha256(mp_prg1_a)
            all_ok = all_ok and ok_x
            print(f"[{'PASS' if ok_x else 'FAIL'}] xdelta3 patch round-trip ({patch_path.stat().st_size if patch_path.is_file() else 0} bytes)")

        # 4. PRG0 4P live FCEUX validation (M5 Objects/Enemies + M5B Player Carry + M6 Camera)
        lua_m5 = ROOT / "tests" / "lua" / "test_4p_objects_enemies.lua"
        lua_m5b = ROOT / "tests" / "lua" / "test_4p_player_carry.lua"
        lua_m6 = ROOT / "tests" / "lua" / "test_4p_camera.lua"
        lua_gp = ROOT / "tests" / "lua" / "test_4p_level1_1.lua"
        from tools.profiling.emulator_runner import parse_nl_symbols
        syms = parse_nl_symbols(ROOT / "build" / "symbols")
        gp_cfg = {
            "addr_nmi": hex(syms["NMI"]),
            "addr_nmi_exit": hex(syms["NMI_Exit"]),
            "addr_wait_nmi": hex(syms["WaitForNMI"]),
        }

        r_p0_m5, d_p0_m5 = run_fceux_json(mp_prg0, lua_m5, fourscore=True, timeout_s=45.0)
        ok_p0_m5 = (not r_p0_m5["timed_out"]) and bool(d_p0_m5.get("pass"))
        all_ok = all_ok and ok_p0_m5
        print(f"[{'PASS' if ok_p0_m5 else 'FAIL'}] PRG0 4P M5 Objects/Enemies ({r_p0_m5['elapsed_s']}s) held={d_p0_m5.get('max_simul_held')}/4")

        r_p0_m5b, d_p0_m5b = run_fceux_json(mp_prg0, lua_m5b, fourscore=True, timeout_s=60.0)
        ok_p0_m5b = (not r_p0_m5b["timed_out"]) and bool(d_p0_m5b.get("pass"))
        all_ok = all_ok and ok_p0_m5b
        print(f"[{'PASS' if ok_p0_m5b else 'FAIL'}] PRG0 4P M5B Carry/Throw ({r_p0_m5b['elapsed_s']}s) pairs={d_p0_m5b.get('pairs_passed')}/12 lag={d_p0_m5b.get('lag_frames')}")

        r_p0_m6, d_p0_m6 = run_fceux_json(mp_prg0, lua_m6, fourscore=True, timeout_s=60.0)
        ok_p0_m6 = (not r_p0_m6["timed_out"]) and bool(d_p0_m6.get("pass"))
        all_ok = all_ok and ok_p0_m6
        print(f"[{'PASS' if ok_p0_m6 else 'FAIL'}] PRG0 4P M6 Camera ({r_p0_m6['elapsed_s']}s) v_osc={d_p0_m6.get('v_oscillations')} lag={d_p0_m6.get('lag_frames')}")

        # 5. PAL 50 Hz (--pal 1 in FCEUX) live validation (Four Score + 4P Gameplay + M5B + M6)
        lua_fs = ROOT / "tests" / "lua" / "test_fourscore.lua"
        r_pal_fs, d_pal_fs = run_fceux_json(mp_prg1_a, lua_fs, fourscore=True, pal=True, timeout_s=45.0)
        ok_pal_fs = (not r_pal_fs["timed_out"]) and bool(d_pal_fs.get("pass"))
        all_ok = all_ok and ok_pal_fs
        print(f"[{'PASS' if ok_pal_fs else 'FAIL'}] PAL 50Hz Four Score ({r_pal_fs['elapsed_s']}s) dpcm_glitches={d_pal_fs.get('dpcm_glitches')}")

        r_pal_gp, d_pal_gp = run_fceux_json(mp_prg1_a, lua_gp, fourscore=True, pal=True, config=gp_cfg, timeout_s=45.0)
        ok_pal_gp = (not r_pal_gp["timed_out"]) and bool(d_pal_gp.get("pass"))
        all_ok = all_ok and ok_pal_gp
        print(f"[{'PASS' if ok_pal_gp else 'FAIL'}] PAL 50Hz 4P Gameplay ({r_pal_gp['elapsed_s']}s) outdoor={d_pal_gp.get('reached_outdoor')} lag={d_pal_gp.get('lag_frames')}")

        r_pal_m5b, d_pal_m5b = run_fceux_json(mp_prg1_a, lua_m5b, fourscore=True, pal=True, timeout_s=60.0)
        ok_pal_m5b = (not r_pal_m5b["timed_out"]) and bool(d_pal_m5b.get("pass"))
        all_ok = all_ok and ok_pal_m5b
        print(f"[{'PASS' if ok_pal_m5b else 'FAIL'}] PAL 50Hz M5B Carry/Throw ({r_pal_m5b['elapsed_s']}s) pairs={d_pal_m5b.get('pairs_passed')}/12 lag={d_pal_m5b.get('lag_frames')}")

        r_pal_m6, d_pal_m6 = run_fceux_json(mp_prg1_a, lua_m6, fourscore=True, pal=True, timeout_s=60.0)
        ok_pal_m6 = (not r_pal_m6["timed_out"]) and bool(d_pal_m6.get("pass"))
        all_ok = all_ok and ok_pal_m6
        print(f"[{'PASS' if ok_pal_m6 else 'FAIL'}] PAL 50Hz M6 Camera ({r_pal_m6['elapsed_s']}s) v_osc={d_pal_m6.get('v_oscillations')} lag={d_pal_m6.get('lag_frames')}")
        if not ok_pal_m6 and d_pal_m6.get("failures"):
            print(f"       PAL M6 failures: {d_pal_m6['failures']}")

    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
