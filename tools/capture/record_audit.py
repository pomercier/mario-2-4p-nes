#!/usr/bin/env python3
"""Capture a chaptered, unretimed FCEUX gameplay audit from an existing local ROM."""
from pathlib import Path
import hashlib
import json
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.profiling.emulator_runner import run_fceux_json
from tools.profiling.source_reference import require_source_rom

SCENES = [
    ("w11_gameplay", "01 | Continuous 1-1: menu, vertical camera, carry, throw, outdoor"),
    ("varied_showcase", "02 | Scripted scenarios: objects, Subspace, warp, boss, bonus"),
    ("size_death_showcase", "03 | Mixed health: shrinking, growing, jumps, real damage and death"),
    ("extra_situations", "04 | Scripted scenarios: respawn, desert, waterfall, ice, Wart"),
]

def main():
    require_source_rom()
    rom = Path(sys.argv[1]).resolve()
    output = Path(sys.argv[2]).resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    digest = hashlib.sha256(rom.read_bytes()).hexdigest()
    entries = []
    with tempfile.TemporaryDirectory(prefix="m2_audit_") as tmp:
        work = Path(tmp)
        clips = []
        for scene, title in SCENES:
            frames = work / scene
            frames.mkdir()
            info, data = run_fceux_json(rom, ROOT / "tools/capture" / (scene + ".lua"),
                fourscore=True, timeout_s=200, config={"out_dir": str(frames)})
            paths = sorted(frames.glob("f_*.png"))
            print(scene, len(paths), data, flush=True)
            if info["timed_out"] or info["returncode"] != 0 or not data.get("pass") or len(paths) < 120:
                raise RuntimeError(f"Capture failed: {scene}: {info}")
            first = int(paths[0].stem.split("_")[-1])
            if [int(x.stem.split("_")[-1]) for x in paths] != list(range(first, first + len(paths))):
                raise RuntimeError("Missing capture frames")
            clip = work / (scene + ".mp4")
            # Each captured emulated frame is preserved, including repeats.
            cap = title.replace(":", r"\:").replace("'", r"\'")
            vf = ("scale=768:720:flags=neighbor,pad=768:768:0:0:color=0x151923,"
                  "drawtext=fontfile=/usr/share/fonts/noto/NotoSans-Regular.ttf:"
                  f"text='{cap}':fontcolor=white:fontsize=16:x=(w-tw)/2:y=732")
            subprocess.run(["ffmpeg","-hide_banner","-loglevel","error","-y","-framerate","60",
                "-start_number",str(first),"-i",str(frames / "f_%05d.png"),
                "-vf",vf,"-c:v","libx264","-preset","fast","-crf","16","-pix_fmt","yuv420p",
                "-threads","4",str(clip)],check=True)
            clips.append(clip)
            entries.append({"chapter":title,"frames":len(paths),"seconds":len(paths)/60,"capture":data})
            # Free temporary screenshot space before next capture.
            for p in paths: p.unlink()
        concat = work/"concat.txt"
        concat.write_text("".join(f"file '{p}'\n" for p in clips))
        subprocess.run(["ffmpeg","-hide_banner","-loglevel","error","-y","-f","concat","-safe","0",
            "-i",str(concat),"-c","copy","-movflags","+faststart",str(output)],check=True)
    output.with_suffix(".json").write_text(json.dumps({"rom_sha256":digest,"audio":False,"chapters":entries},indent=2))
    print(output, flush=True)
if __name__ == "__main__":
    main()
