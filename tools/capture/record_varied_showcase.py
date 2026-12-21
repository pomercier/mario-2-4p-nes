#!/usr/bin/env python3
"""Record a varied 60 fps 4-player gameplay showcase video using FCEUX 2.8.0 exclusively.

Scenes:
  1. Character Select (-4 PLAYERS-, clean P1..P4, 0 shake)
  2. World 1-1 Area 0 (Toad lifts Mario overhead, 4P duck without floating, door)
  3. World 1-1 Outdoor (Turnip pulls, Red Potion -> Subspace Door -> Black Mirror World + Mushroom 3rd Heart)
  4. World 1-3 Warp Zone (Potion -> Subspace -> Jar -> WARP TO WORLD 4)
  5. World 1-1 Area 3 Birdo Boss Fight (4P vs Dinosaur, Crystal Ball, Hawkmouth)
  6. Shared Group Bonus Chance Slot Machine (P1, P2, P3 each stop a reel!)

Output: artifacts/mario2_4p_varied_showcase.mp4 + artifacts/verify_shots/varied_showcase_contact.png
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.profiling.emulator_runner import run_fceux_json

FONT_PATH = "/usr/share/fonts/noto/NotoSans-Regular.ttf"


def main() -> int:
    rom = ROOT / "roms" / "smb2_4p.nes"
    lua = ROOT / "tools" / "capture" / "varied_showcase.lua"
    out_mp4 = ROOT / "artifacts" / "mario2_4p_varied_showcase.mp4"
    contact_png = ROOT / "artifacts" / "verify_shots" / "varied_showcase_contact.png"
    out_mp4.parent.mkdir(parents=True, exist_ok=True)
    contact_png.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="m2_varied_vid_") as tmp:
        td = Path(tmp)
        fdir = td / "frames"
        fdir.mkdir()

        print("[1/3] Capturing varied 4P gameplay showcase in FCEUX 2.8.0...", flush=True)
        run_info, data = run_fceux_json(
            rom,
            lua,
            fourscore=True,
            timeout_s=150.0,
            config={"out_dir": str(fdir)},
        )
        n_frames = int(data.get("frames", 0))
        if run_info["timed_out"] or not data.get("pass") or n_frames < 120:
            print(f"[FAIL] timed_out={run_info['timed_out']} data={data}", file=sys.stderr)
            return 1
        print(
            f"      Captured {n_frames} frames ({n_frames / 60.0:.1f}s @ 60fps) in {run_info['elapsed_s']}s "
            f"| data={data}",
            flush=True,
        )

        print("[2/3] Encoding crisp 3x integer-scaled MP4 via ffmpeg...", flush=True)
        caption = "Super Mario Bros. 2 NES (4P) — Navets / Potion / Subspace / Warp / Birdo / Bonus Chance (FCEUX 2.8.0)"
        cap_esc = caption.replace("\\", "\\\\").replace(":", "\\:").replace("'", "\\'")
        vf = (
            "scale=768:720:flags=neighbor,"
            "pad=768:776:0:0:color=0x10141c,"
            "drawbox=x=0:y=720:w=768:h=2:color=0x38bdf8@0.9:t=fill,"
            f"drawtext=fontfile={FONT_PATH}:text='{cap_esc}':"
            "fontcolor=white:fontsize=14:x=(w-text_w)/2:y=740"
        )
        enc = subprocess.run(
            [
                "ffmpeg", "-y",
                "-framerate", "60",
                "-i", str(fdir / "f_%05d.png"),
                "-vf", vf,
                "-c:v", "libx264",
                "-preset", "medium",
                "-crf", "16",
                "-pix_fmt", "yuv420p",
                "-movflags", "+faststart",
                str(out_mp4),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        if enc.returncode != 0:
            print(f"[FFMPEG ERR] {enc.stderr[-600:]}", file=sys.stderr)
            return 1

        print("[3/3] Generating 4x3 visual verification contact sheet...", flush=True)
        step_n = max(1, n_frames // 12)
        cs = subprocess.run(
            [
                "ffmpeg", "-y",
                "-framerate", "60",
                "-i", str(fdir / "f_%05d.png"),
                "-vf", f"select='not(mod(n\\,{step_n}))',scale=256:240:flags=neighbor,tile=4x3",
                "-frames:v", "1",
                str(contact_png),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        if cs.returncode != 0:
            print(f"[CONTACT ERR] {cs.stderr[-400:]}", file=sys.stderr)

        shutil.rmtree(fdir, ignore_errors=True)

    size_mb = out_mp4.stat().st_size / (1024 * 1024)
    print(f"[DONE] {out_mp4} ({n_frames} frames, {n_frames / 60.0:.1f}s @ 60fps, {size_mb:.2f} MB)")
    print(f"[SHOT] {contact_png}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
