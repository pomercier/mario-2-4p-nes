#!/usr/bin/env python3
"""
Deterministic headless FCEUX NES emulator runner with strict timeout and process-group cleanup.

FCEUX is the sole authorized emulator for all functional, Lua, regression, CPU profiling,
OAM/PPU inspection, Four Score, stress, and NTSC/PAL validation in this project.
"""

from __future__ import annotations

import json
import os
import signal
import subprocess
import tempfile
import time
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parents[2]


def _kill_process_group(proc: subprocess.Popen[Any]) -> None:
    # start_new_session=True makes the process PID the group ID. The group
    # can still contain Xvfb or FCEUX after its original leader has exited.
    try:
        os.killpg(proc.pid, signal.SIGTERM)
        try:
            proc.wait(timeout=2.0)
        except subprocess.TimeoutExpired:
            pass
        # Reap stragglers even when the group leader terminated first.
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait(timeout=2.0)
    except ProcessLookupError:
        pass
    except Exception:
        try:
            proc.kill()
        except Exception:
            pass


def run_fceux(
    rom_path: Path | str,
    lua_script: Path | str,
    *,
    fourscore: bool = False,
    pal: bool = False,
    newppu: bool = False,
    timeout_s: float = 30.0,
    env_extra: dict[str, str] | None = None,
) -> dict[str, Any]:
    """Run FCEUX headlessly under xvfb-run with strict process-group cleanup."""
    rom_path = Path(rom_path).resolve()
    lua_script = Path(lua_script).resolve()
    if not rom_path.is_file():
        raise FileNotFoundError(f"ROM not found: {rom_path}")
    if not lua_script.is_file():
        raise FileNotFoundError(f"Lua script not found: {lua_script}")

    env = os.environ.copy()
    env["SDL_AUDIODRIVER"] = "dummy"
    env["LC_ALL"] = "C.UTF-8"
    if env_extra:
        env.update(env_extra)

    # Prefer Xvfb on a regular Linux host. Allow Qt's offscreen backend
    # explicitly on systems without a usable display server.
    offscreen = env.get("M2_FCEUX_HEADLESS") == "1"
    if offscreen:
        env["QT_QPA_PLATFORM"] = "offscreen"
        env["SDL_VIDEODRIVER"] = "dummy"
    else:
        env["QT_QPA_PLATFORM"] = "xcb"
    cmd = ([] if offscreen else ["xvfb-run", "-a"]) + [
        "fceux",
        *(["--no-config", "1", "--opengl", "0"] if offscreen else []),
        "--sound",
        "0",
        "--fourscore",
        "1" if fourscore else "0",
        "--pal",
        "1" if pal else "0",
        "--newppu",
        "1" if newppu else "0",
        "--loadlua",
        str(lua_script),
        str(rom_path),
    ]

    t0 = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="m2_fceux_runtime_") as runtime:
        if offscreen:
            # Avoid first-launch storage selection dialogs and writes to the
            # user's normal settings directory during unattended tests.
            storage_dir = Path(runtime) / "storage"
            settings_dir = Path(runtime) / "settings"
            storage_dir.mkdir()
            settings_dir.mkdir()
            env.setdefault("FCEUX_CONFIG_DIR", str(storage_dir))
            env["XDG_CONFIG_HOME"] = str(settings_dir)
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
            start_new_session=True,
        )
        timed_out = False
        try:
            stdout, stderr = proc.communicate(timeout=timeout_s)
        except subprocess.TimeoutExpired:
            timed_out = True
            _kill_process_group(proc)
            stdout, stderr = proc.communicate()
        finally:
            _kill_process_group(proc)

    elapsed = time.monotonic() - t0
    return {
        "emulator": "fceux",
        "returncode": proc.returncode,
        "timed_out": timed_out,
        "elapsed_s": round(elapsed, 3),
        "stdout": stdout,
        "stderr": stderr,
    }


def parse_nl_symbols(sym_dir: Path) -> dict[str, int]:
    """Parse FCEUX .nl symbol files produced by asm6f -n."""
    symbols: dict[str, int] = {}
    if not sym_dir.is_dir():
        return symbols
    for nl_file in sorted(sym_dir.glob("*.nl")):
        for line in nl_file.read_text(errors="replace").splitlines():
            if not line.startswith("$"):
                continue
            parts = line.split("#")
            if len(parts) >= 2:
                addr_str = parts[0][1:].split("/")[0]
                name = parts[1].strip()
                if name:
                    try:
                        symbols[name] = int(addr_str, 16)
                    except ValueError:
                        pass
    return symbols


def run_fceux_json(
    rom_path: Path | str,
    lua_script: Path | str,
    *,
    fourscore: bool = False,
    pal: bool = False,
    newppu: bool = False,
    timeout_s: float = 30.0,
    config: dict[str, Any] | None = None,
) -> tuple[dict[str, Any], dict[str, Any]]:
    """Run an FCEUX Lua script that reads CONFIG_PATH and writes RESULT_PATH as JSON/key-value."""
    with tempfile.TemporaryDirectory(prefix="m2_4p_test_") as tmp:
        tmp_dir = Path(tmp)
        cfg_path = tmp_dir / "config.json"
        out_path = tmp_dir / "result.json"
        if config is not None:
            cfg_path.write_text(json.dumps(config))
        env_extra = {
            "M2_CONFIG_PATH": str(cfg_path),
            "M2_RESULT_PATH": str(out_path),
        }
        if config:
            for k, v in config.items():
                env_extra[f"M2_CFG_{k.upper()}"] = str(v)

        run_info = run_fceux(
            rom_path,
            lua_script,
            fourscore=fourscore,
            pal=pal,
            newppu=newppu,
            timeout_s=timeout_s,
            env_extra=env_extra,
        )
        result: dict[str, Any] = {}
        if out_path.is_file():
            raw = out_path.read_text().strip()
            if raw and not run_info["timed_out"] and run_info["returncode"] == 0:
                try:
                    decoded = json.loads(raw)
                    if isinstance(decoded, dict):
                        result = decoded
                except json.JSONDecodeError:
                    result = {"raw": raw}
        return run_info, result
