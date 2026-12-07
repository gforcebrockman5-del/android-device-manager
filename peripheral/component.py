#!/usr/bin/env python3
"""Launch a known ADM component and report initialization to the desktop launcher."""
import argparse
import json
import os
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))


def version():
    path = Path(__file__).resolve().parents[1] / "adm-version.json"
    return json.loads(path.read_text(encoding="utf-8"))


def append_diagnostic(component, reason):
    if component not in {"gaming", "manager", "probe"}:
        return
    try:
        from time import strftime
        base = Path(os.environ.get("LOCALAPPDATA") or os.environ.get("XDG_STATE_HOME") or Path.home()/".local/state")
        folder = base/"adm-universal"
        folder.mkdir(parents=True, exist_ok=True)
        path = folder/"startup.log"
        tail = b""
        if path.exists():
            with path.open("rb") as old:
                old.seek(max(0, path.stat().st_size-32768))
                tail = old.read(32768)
        line = f"{strftime('%Y-%m-%d %H:%M:%S')} {component}: {reason}\n".encode()
        path.write_bytes((tail+line)[-32768:])
    except OSError:
        pass


def mark_ready():
    if destination := os.environ.get("ADM_STARTUP_FILE"):
        Path(destination).write_text("ready", encoding="ascii")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("component", choices=("manager","gaming","probe"))
    parser.add_argument("--startup-file")
    options, arguments=parser.parse_known_args()
    if options.startup_file:
        os.environ["ADM_STARTUP_FILE"]=options.startup_file
    try:
        if sys.version_info < (3,10):
            raise ImportError("Python version")
        import tkinter as tk
        if options.component=="probe":
            app=tk.Tk()
            app.withdraw()
            app.update_idletasks()
            print(json.dumps({"python":list(sys.version_info[:3]),"tk":app.tk.call("info","patchlevel"),"version":version()}))
            app.destroy()
            return 0
        version()
        if options.component=="manager":
            import manager as target
        else:
            import gaming as target
        sys.argv=[f"{options.component}.py",*arguments]
        target.main()
        return 0
    except ImportError:
        reason="Python 3.10 or later with Tcl/Tk is required. Re-extract the ADM runtime."
    except (OSError, ValueError):
        reason="ADM could not locate or initialize its application files or selected runtime."
    except Exception:
        reason="ADM could not initialize this component. Check Tcl/Tk or scrcpy and retry."
    append_diagnostic(options.component,reason)
    print(reason,file=sys.stderr)
    return 1


if __name__=="__main__":
    raise SystemExit(main())
