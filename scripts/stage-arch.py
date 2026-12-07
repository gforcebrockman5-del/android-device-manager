#!/usr/bin/env python3
"""Stage the local sources and checksummed PKGBUILD for makepkg."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("directory", type=Path)
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
args.directory.mkdir(parents=True)
payload = {
    "adm-universal": "linux/adm-universal",
    "adm-file-manager": "linux/adm-file-manager",
    "adm-universal.desktop": "packaging/arch/adm-universal.desktop",
    "adm-universal.png": "assets/adm.png",
    "LICENSE": "LICENSE",
    "INSTALL.md": "docs/INSTALL.md",
    "THIRD_PARTY_NOTICES.md": "THIRD_PARTY_NOTICES.md",
    "adm-peripheral-manager.py": "peripheral/manager.py",
    "input_backend.py": "peripheral/input_backend.py",
    "PERIPHERALS.md": "docs/PERIPHERALS.md",
    "NETWORK_TRANSPORTS.md": "docs/NETWORK_TRANSPORTS.md",
    "adm-version.json": "adm-version.json",
    "component.py": "peripheral/component.py",
    "gaming.py": "peripheral/gaming.py",
    "gamepad_backend.py": "peripheral/gamepad_backend.py",
    "GAMING.md": "docs/GAMING.md",
}
checksums = []
for name, source in payload.items():
    data = (root / source).read_bytes()
    (args.directory / name).write_bytes(data)
    checksums.append(f"    '{hashlib.sha256(data).hexdigest()}'")
template = root / "packaging/arch/PKGBUILD"
metadata = json.loads((root / "adm-version.json").read_text(encoding="utf-8"))
(args.directory / "PKGBUILD").write_text(
    template.read_text(encoding="utf-8").replace("@SHA256SUMS@", "\n".join(checksums))
    .replace("@ADM_VERSION@", metadata["universal"]).replace("@ADM_PKGREL@", str(metadata["arch_pkgrel"])),
    encoding="utf-8", newline="\n"
)
