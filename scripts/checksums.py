#!/usr/bin/env python3
"""Write SHA256SUMS.txt for the explicit list of release files in a directory."""
import argparse
import hashlib
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("directory", type=Path)
args = parser.parse_args()
index = args.directory / "SHA256SUMS.txt"
files = sorted(path for path in args.directory.iterdir() if path.is_file() and path != index)
if not files:
    parser.error("the release directory has no files")
lines = [f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}" for path in files]
index.write_text("\n".join(lines) + "\n", encoding="ascii", newline="\n")
