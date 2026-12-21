#!/usr/bin/env python3
"""Embed the verified distribution patch and manifest in the standalone CLI."""

import base64
import hashlib
import json
from pathlib import Path
from pprint import pformat
from textwrap import wrap


def main():
    root = Path(__file__).resolve().parents[1]
    docs = root / "docs"
    manifest = json.loads((docs / "release-manifest.json").read_text(encoding="utf-8"))
    entry = manifest["patch"]
    patch = (docs / entry["name"]).read_bytes()
    if len(patch) != entry["size"] or hashlib.sha256(patch).hexdigest() != entry["sha256"]:
        raise SystemExit("Distribution patch does not match the manifest.")
    encoded = base64.b64encode(patch).decode("ascii")
    data = f"RELEASE = {pformat(manifest, sort_dicts=False)}\nPATCH_BASE64 = (\n"
    data += "".join(f"    {line!r}\n" for line in wrap(encoded, 76)) + ")\n"
    path = root / "code.py"
    before, rest = path.read_text(encoding="utf-8").split("# BEGIN RELEASE DATA\n", 1)
    _, after = rest.split("# END RELEASE DATA\n", 1)
    path.write_text(before + "# BEGIN RELEASE DATA\n" + data + "# END RELEASE DATA\n" + after, encoding="utf-8")


if __name__ == "__main__":
    main()
