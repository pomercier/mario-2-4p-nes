#!/usr/bin/env python3
"""Record a continuous 60 fps 4-player World 1-1 gameplay validation video using FCEUX exclusively.

Output: artifacts/mario2_4p_w11_gameplay.mp4 (768x776: crisp 3x integer nearest-neighbor NES + caption bar)
Also saves a 4x3 contact sheet at artifacts/verify_shots/w11_gameplay_contact.png for visual verification.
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
    lua = ROOT / "tools" / "capture" / "w11_gameplay.lua"
    out_mp4 = ROOT / "artifacts" / "mario2_4p_w11_gameplay.mp4"
    contact_png = ROOT / "artifacts" / "verify_shots" / "w11_gameplay_contact.png"
    out_mp4.parent.mkdir(parents=True, exist_ok=True)
    contact_png.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="m2_w11_vid_") as tmp:
        td = Path(tmp)
        fdir = td / "frames"
        fdir.mkdir()

        print("[1/3] Capturing continuous 4P World 1-1 gameplay in FCEUX 2.8.0...", flush=True)
        run_info, data = run_fceux_json(
            rom,
            lua,
            fourscore=True,
            timeout_s=120.0,
            config={"out_dir": str(fdir)},
        )
        n_frames = int(data.get("frames", 0))
        lag = int(data.get("lag_frames", -1))
        cam_x = int(data.get("final_cam_x", 0))
        if run_info["timed_out"] or not data.get("pass") or n_frames < 120:
            print(f"[FAIL] timed_out={run_info['timed_out']} data={data}", file=sys.stderr)
            return 1
        print(
            f"      Captured {n_frames} frames ({n_frames / 60.0:.1f}s @ 60fps) in {run_info['elapsed_s']}s "
            f"| lag={lag} | final_cam_x={cam_x}",
            flush=True,
        )

        print("[2/3] Encoding crisp 3x integer-scaled MP4 via ffmpeg...", flush=True)
        caption = "Super Mario Bros. 2 NES (4 Joueurs) — Gameplay Multi-Mondes 1-1 / 2-1 / 4-1 / Wart (FCEUX 2.8.0)"
        cap_esc = caption.replace("\\", "\\\\").replace(":", "\\:").replace("'", "\\'")
        vf = (
            "scale=768:720:flags=neighbor,"
            "pad=768:776:0:0:color=0x10141c,"
            "drawbox=x=0:y=720:w=768:h=2:color=0x38bdf8@0.9:t=fill,"
            f"drawtext=fontfile={FONT_PATH}:text='{cap_esc}':"
            "fontcolor=white:fontsize=15:x=(w-text_w)/2:y=740"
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
