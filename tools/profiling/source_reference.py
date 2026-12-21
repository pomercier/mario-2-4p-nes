"""Identity check for the canonical local, read-only source ROM."""

from __future__ import annotations

import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE_ROM = ROOT / "Super Mario Bros. 2 (USA) (Rev 1).nes"
SOURCE_SHA256 = "7aaaf89257b1653b70104c6ac1539eafa87b714d38a2f118eb419bf6f67f1559"


def require_source_rom() -> Path:
    """Reject missing, substituted or modified local reference inputs."""
    if not SOURCE_ROM.is_file():
        raise FileNotFoundError(f"Required source ROM is missing: {SOURCE_ROM}")
    digest = hashlib.sha256(SOURCE_ROM.read_bytes()).hexdigest()
    if digest != SOURCE_SHA256:
        raise ValueError(
            f"Source ROM checksum mismatch: {SOURCE_ROM}\n"
            f"Expected {SOURCE_SHA256}\n"
            f"Got      {digest}"
        )
    return SOURCE_ROM


if __name__ == "__main__":
    print(f"{SOURCE_SHA256}  {require_source_rom()}")
