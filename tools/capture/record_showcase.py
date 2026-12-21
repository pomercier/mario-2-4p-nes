#!/usr/bin/env python3
"""Record a multi-scene 60 fps gameplay showcase video of mario-2-4p-nes using FCEUX exclusively.

Outputs: artifacts/mario2_4p_showcase.mp4 (768x776: crisp 3x nearest-neighbor NES 768x720 + 56px French caption bar)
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

SCENES = [
    (
        "01_char_select",
        True,
        "1/8  Selection 1-4 Joueurs (Four Score) — Combinaison [Peach, Toad, Luigi, Mario]",
    ),
    (
        "02_w11_drop_cam",
        True,
        "2/8  Monde 1-1 (4P) — Camera predictive M6 : Peach flotte hors-ecran & reentre naturellement",
    ),
    (
        "03_m5b_carry_resist_escape",
        True,
        "3/8  Portage M5B (4P) — Toad rapide, resistance pieds, evasion 6x A & 2 paires simultanees",
    ),
    (
        "04_4p_veggies_damage_respawn",
        True,
        "4/8  Monde 1-1 (4P) — 4 legumes simultanes, degats (1 coeur HUD), mort & reapparition sure",
    ),
    (
        "05_2p_subspace_mushroom",
        False,
        "5/8  Mode 2 Joueurs [Luigi, Peach] — Banque CHR 2P, Potion, Subspace & Champignon",
    ),
    (
        "06_3p_world2_desert",
        True,
        "6/8  Mode 3 Joueurs [Toad, Mario, Peach] — Monde 2-1 Desert & palettes vertes adaptees",
    ),
    (
        "07_4p_world4_ice",
        True,
        "7/8  Monde 4-1 Glace (4P) — Physique glissante, flottaison Peach & portage sur glace",
    ),
    (
        "08_4p_wart_boss",
        True,
        "8/8  Boss Final Wart — Monde 7-2 (4P) : isolation OAM, HUD intact & combat cooperatif",
    ),
]


def _escape_drawtext(text: str) -> str:
    return (
        text.replace("\\", "\\\\")
        .replace(":", "\\:")
        .replace("'", "\\'")
        .replace("%", "\\%")
    )


def main() -> int:
    rom = ROOT / "roms" / "smb2_4p.nes"
    lua = ROOT / "tools" / "capture" / "showcase_scene.lua"
    out_dir = ROOT / "artifacts"
    out_dir.mkdir(parents=True, exist_ok=True)
    out_mp4 = out_dir / "mario2_4p_showcase.mp4"

    if not rom.is_file():
        print(f"ERROR: ROM not found: {rom}", file=sys.stderr)
        return 1

    with tempfile.TemporaryDirectory(prefix="m2_showcase_") as tmp:
        td = Path(tmp)
        segment_paths: list[Path] = []
        total_frames = 0

        for scene_id, fourscore, caption in SCENES:
            sdir = td / scene_id
            sdir.mkdir()
            print(f"[CAPTURE] {scene_id} (fourscore={fourscore})...", flush=True)
            run_info, data = run_fceux_json(
                rom,
                lua,
                fourscore=fourscore,
                timeout_s=90.0,
                config={"scene": scene_id, "out_dir": str(sdir)},
            )
            n_frames = int(data.get("frames", 0))
            if run_info["timed_out"] or not data.get("pass") or n_frames < 30:
                print(f"  [FAIL] {scene_id}: frames={n_frames} timed_out={run_info['timed_out']}", file=sys.stderr)
                return 1
            total_frames += n_frames
            print(f"  [OK] {n_frames} frames ({n_frames / 60.0:.1f}s) captured in {run_info['elapsed_s']}s", flush=True)

            # Encode crisp 3x integer nearest-neighbor segment with sleek bottom caption bar
            seg_mp4 = td / f"{scene_id}.mp4"
            cap_esc = _escape_drawtext(caption)
            vf = (
                "scale=768:720:flags=neighbor,"
                "pad=768:776:0:0:color=0x10141c,"
                "drawbox=x=0:y=720:w=768:h=2:color=0x38bdf8@0.9:t=fill,"
                f"drawtext=fontfile={FONT_PATH}:text='{cap_esc}':"
                "fontcolor=white:fontsize=15:x=(w-text_w)/2:y=740"
            )
            cmd = [
                "ffmpeg",
                "-y",
                "-framerate", "60",
                "-i", str(sdir / "f_%05d.png"),
                "-vf", vf,
                "-c:v", "libx264",
                "-preset", "medium",
                "-crf", "16",
                "-pix_fmt", "yuv420p",
                "-movflags", "+faststart",
                str(seg_mp4),
            ]
            enc = subprocess.run(cmd, capture_output=True, text=True, check=False)
            if enc.returncode != 0:
                print(f"  [FFMPEG ERR] {enc.stderr[-600:]}", file=sys.stderr)
                return 1
            segment_paths.append(seg_mp4)
            # Free raw PNGs immediately to keep /tmp lean
            shutil.rmtree(sdir)

        # Concatenate all 8 segments losslessly into final showcase MP4
        concat_list = td / "concat.txt"
        concat_list.write_text("\n".join(f"file '{p}'" for p in segment_paths) + "\n")
        cmd_cat = [
            "ffmpeg",
            "-y",
            "-f", "concat",
            "-safe", "0",
            "-i", str(concat_list),
            "-c", "copy",
            "-movflags", "+faststart",
            str(out_mp4),
        ]
        cat = subprocess.run(cmd_cat, capture_output=True, text=True, check=False)
        if cat.returncode != 0:
            print(f"[CONCAT ERR] {cat.stderr[-600:]}", file=sys.stderr)
            return 1

    size_mb = out_mp4.stat().st_size / (1024 * 1024)
    print(f"[DONE] {out_mp4} ({total_frames} frames, {total_frames / 60.0:.1f}s @ 60fps, {size_mb:.2f} MB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
