#!/usr/bin/env python3
"""Build and sign ADM Companion with an owner-supplied keystore."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--sdk", type=Path, required=True)
parser.add_argument("--jdk", type=Path, required=True)
parser.add_argument("--keystore", type=Path, required=True)
parser.add_argument("--alias", required=True)
parser.add_argument("--output", type=Path, required=True)
parser.add_argument("--store-pass", default=None, help="Optional apksigner password source, e.g. env:ADM_STORE_PASS")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
src = root/"android"/"companion"
metadata = json.loads((root/"adm-version.json").read_text(encoding="utf-8"))
tools = args.sdk/"build-tools"/"35.0.0"
platform = args.sdk/"platforms"/"android-35"/"android.jar"
exe = ".exe" if os.name == "nt" else ""
java, javac = (args.jdk/"bin"/(name + exe) for name in ("java", "javac"))
args.output.parent.mkdir(parents=True, exist_ok=True)

def run(*command):
    subprocess.run(command, check=True)

with tempfile.TemporaryDirectory(prefix="adm-apk-") as temporary:
    stage = Path(temporary)
    classes = stage/"classes"
    classes.mkdir()
    constants = stage/"BuildInfo.java"
    constants.write_text("package local.adm.companion; final class BuildInfo { static final int PROTOCOL = "
                         + str(int(metadata["protocol"])) + "; }", encoding="utf-8")
    drawables = stage/"res"/"drawable"
    drawables.mkdir(parents=True)
    shutil.copyfile(root/"assets"/"adm.png", drawables/"adm.png")
    res = stage/"resources.zip"
    run(tools/("aapt2"+exe), "compile", "--dir", drawables.parent, "-o", res)
    run(javac, "-encoding", "UTF-8", "--release", "8", "-classpath", platform,
        "-d", classes, constants, *sorted(src.glob("*.java")))
    run(java, "-cp", tools/"lib"/"d8.jar", "com.android.tools.r8.D8", "--min-api", "27",
        "--lib", platform, "--output", stage, *sorted(classes.rglob("*.class")))
    unsigned = stage/"unsigned.apk"
    run(tools/("aapt2"+exe), "link", "--manifest", src/"AndroidManifest.xml", "-I", platform,
        "--version-name", metadata["companion"], "--version-code", str(int(metadata["companion_code"])), "-o", unsigned, res)
    with zipfile.ZipFile(unsigned, "a", compression=zipfile.ZIP_DEFLATED) as apk:
        apk.write(stage/"classes.dex", "classes.dex")
    aligned = stage/"aligned.apk"
    run(tools/("zipalign"+exe), "-f", "4", unsigned, aligned)
    signer = (java, "-jar", tools/"lib"/"apksigner.jar")
    password = ["--ks-pass", args.store_pass] if args.store_pass else []
    run(*signer, "sign", "--ks", args.keystore, "--ks-key-alias", args.alias,
        *password, "--v4-signing-enabled", "false", "--out", args.output, aligned)
    run(*signer, "verify", "--verbose", args.output)
