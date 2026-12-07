#!/usr/bin/env python3
"""Stage a dedicated Python/Tk runtime from an approved CPython x64 installation."""
import argparse
from pathlib import Path
import shutil
import zipfile

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("cpython",type=Path,help="Approved CPython Windows x64 installation root")
parser.add_argument("destination",type=Path)
parser.add_argument("--licenses",type=Path,required=True,help="Matching Tcl, zlib, and libffi notices")
args=parser.parse_args()
source, target=args.cpython.resolve(), args.destination.resolve()
target.mkdir(parents=True)
(target/"DLLs").mkdir()
shutil.copytree(args.licenses,target/"licenses")
for name in ("libffi-LICENSE.txt","zlib-LICENSE.txt","tcl-license.terms"):
    if not (target/"licenses"/name).is_file():
        raise FileNotFoundError(f"Missing runtime notice {name}")
for name in ("python.exe","python312.dll","python3.dll","vcruntime140.dll","vcruntime140_1.dll","LICENSE.txt"):
    shutil.copyfile(source/name,target/name)
for name in ("_socket.pyd","select.pyd","_tkinter.pyd","_ctypes.pyd","libffi-8.dll",
             "tcl86t.dll","tk86t.dll","zlib1.dll","unicodedata.pyd"):
    shutil.copyfile(source/"DLLs"/name,target/"DLLs"/name)
for name in ("tcl8","tcl8.6","tk8.6"):
    shutil.copytree(source/"tcl"/name,target/"tcl"/name,
                    ignore=shutil.ignore_patterns("demos","*.lib","*.sh"))
with zipfile.ZipFile(target/"python312.zip","w",zipfile.ZIP_DEFLATED) as archive:
    for path in (source/"Lib").rglob("*.py"):
        relative=path.relative_to(source/"Lib")
        if any(piece in {"test","tests","site-packages","ensurepip","idlelib","turtledemo"} for piece in relative.parts):
            continue
        archive.write(path,relative.as_posix())
(target/"python312._pth").write_text("python312.zip\nDLLs\n.\n",encoding="ascii")
