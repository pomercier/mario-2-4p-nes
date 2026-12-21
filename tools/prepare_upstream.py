#!/usr/bin/env python3
"""Stage the pinned upstream assembly sources and apply the multiplayer changes."""

import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
REVISION = "b73415e1953d7fdffd4957d5fb43fa7a13844c1c"
TOP_LEVEL = ("config.asm", "constants.asm", "smb2.asm")


def prepare(clone):
    destination = ROOT / "src" / "upstream"
    if destination.exists():
        raise FileExistsError(f"Upstream sources already exist: {destination}")
    tree = subprocess.check_output(
        ["git", "-C", str(clone), "ls-tree", "-r", "--name-only", REVISION, "src/"],
        text=True,
    )
    sources = [name for name in tree.splitlines() if name.endswith(".asm")]
    if not sources:
        raise ValueError(f"No assembly sources found in upstream revision {REVISION}.")
    with tempfile.TemporaryDirectory(dir=destination.parent) as temporary:
        stage = Path(temporary) / "upstream"
        for name in (*TOP_LEVEL, *sources):
            relative = name.removeprefix("src/")
            path = stage / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(subprocess.check_output(["git", "-C", str(clone), "show", f"{REVISION}:{name}"]))
        overlay = ROOT / "patches" / "upstream-multiplayer.patch"
        # A relative path outside the parent Git checkout avoids Git's subdirectory filtering.
        with tempfile.TemporaryDirectory() as apply_folder:
            patch_root = Path(apply_folder) / "upstream"
            shutil.move(stage, patch_root)
            subprocess.run(["git", "apply", str(overlay)], cwd=patch_root, check=True)
            shutil.copytree(patch_root, stage)
        stage.rename(destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clone", type=Path, help="path to a clone of Xkeeper0/smb2")
    args = parser.parse_args()
    try:
        prepare(args.clone.resolve())
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Error: {error}\n")


if __name__ == "__main__":
    main()
