#!/usr/bin/env python3
"""Optional desktop control panel for an authorized, foreground ADM Companion."""
import argparse
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import socket
import socketserver
import subprocess
import threading
import time
import sys
import tkinter as tk
from tkinter import filedialog, messagebox, ttk

from input_backend import WINDOWS_KEYS, native_input
from component import mark_ready, version
from gamepad_backend import VirtualController

PACKAGE = "local.adm.companion"
VERSION = version()["protocol"]
PORT_RANGE = range(1024, 65536)
MODES = {"Trackpad", "Numeric Keypad", "Macro Pad", "Drawing Tablet", "Stream Control", "Device Telemetry", "Virtual Gamepad"}
KEYPAD = {f"KP{n}" for n in range(10)} | {
    "KPDECIMAL", "KPENTER", "KPPLUS", "KPMINUS", "KPMULT", "KPDIV", "BACKSPACE", "NUMLOCK"
}
DEFAULT_MACROS = {
    "Copy": [["CTRL", "C"]], "Paste": [["CTRL", "V"]], "Undo": [["CTRL", "Z"]],
    "Play/pause": [["PLAYPAUSE"]], "Next": [["NEXT"]], "Mute": [["MUTE"]]
}


def validate_macros(value):
    if not isinstance(value, dict) or len(value) > 24:
        raise ValueError("A profile must contain at most 24 named buttons.")
    for label, sequence in value.items():
        if not isinstance(label, str) or not label.strip() or len(label) > 28 or not label.isprintable():
            raise ValueError("Button labels must be 1–28 printable characters.")
        if not isinstance(sequence, list) or not 1 <= len(sequence) <= 8:
            raise ValueError("Each button needs 1–8 chords.")
        for chord in sequence:
            if (not isinstance(chord, list) or not 1 <= len(chord) <= 4
                    or any(not isinstance(n, str) or n not in WINDOWS_KEYS for n in chord)
                    or len(set(chord)) != len(chord)):
                raise ValueError("Each chord needs 1–4 distinct supported key codes.")
    return value


class Session:
    def __init__(self, adb, serial, macros):
        self.adb, self.serial, self.macros = adb, serial, macros
        self.code = secrets.token_hex(6)
        self.lock = threading.Lock()
        self.stopped = False
        self.used = False
        self.attempts = 0
        self.deadline = time.monotonic() + 120
        self.mode = ""
        self.status = "Waiting for the phone"
        self.telemetry = {}
        self.backend = None
        self.controller = None
        self.held = set()
        self.remote_port = None
        self.connection = None
        self.server = Server(("127.0.0.1", 0), Handler)
        self.server.session = self
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def command(self, *args):
        result = subprocess.run([self.adb, "-s", self.serial, *args], check=True,
                                capture_output=True, text=True, timeout=6)
        return result.stdout.strip()

    def launch(self):
        port = self.server.server_address[1]
        result = self.command("reverse", "--no-rebind", "tcp:0", f"tcp:{port}")
        if not result.isdecimal() or int(result) not in PORT_RANGE:
            raise RuntimeError("ADB did not return an allocated reverse port.")
        self.remote_port = int(result)
        output = self.command("shell", "am", "start", "-W", "-n", f"{PACKAGE}/.CompanionActivity",
                              "--ei", "adm_port", str(self.remote_port))
        if "Error" in output or "Status: ok" not in output:
            raise RuntimeError("ADM Companion could not be opened on this device.")

    def authenticate(self, message, connection):
        with self.lock:
            self.attempts += 1
            code = message.get("code")
            if (self.stopped or self.used or self.attempts > 6 or time.monotonic() > self.deadline
                    or message.get("type") != "hello" or type(message.get("version")) is not int
                    or message["version"] != VERSION
                    or not isinstance(code, str) or not code.isascii()
                    or not hmac.compare_digest(self.code, code)):
                raise ValueError("Session code invalid or expired.")
            self.used = True
            self.connection = connection
            self.status = "Connected · choose a mode on the phone"
            return {"type": "ready", "version": VERSION, "pc": socket.gethostname()[:64],
                    "macros": list(self.macros), "gamepad": sys.platform.startswith("linux")}

    def release(self):
        if self.controller:
            self.controller.close()
            self.controller = None
        if self.backend:
            for button in tuple(self.held):
                try:
                    self.backend.button(button, False)
                except OSError:
                    continue
                self.held.discard(button)

    @staticmethod
    def coords(message, minimum, maximum, ints=False):
        values = tuple(message.get(key) for key in ("x", "y"))
        expected = (int,) if ints else (float, int)
        if any(type(v) not in expected or not minimum <= v <= maximum for v in values):
            raise ValueError("Coordinates outside the permitted range.")
        return values

    def apply(self, message):
        kind = message.get("type")
        with self.lock:
            if self.stopped:
                raise ValueError("Session stopped.")
            if kind == "ping":
                return
            if kind == "mode":
                mode = message.get("mode")
                if not isinstance(mode, str) or (mode != "" and mode not in MODES):
                    raise ValueError("Mode unavailable.")
                self.release()
                if self.held:
                    raise OSError("Unable to release the previous mode's input.")
                self.mode = ""
                self.telemetry = {}
                if mode == "Virtual Gamepad":
                    self.controller = VirtualController()
                elif mode and mode != "Device Telemetry" and self.backend is None:
                    self.backend = native_input()
                self.mode = mode
                self.status = f"Active · {mode}" if mode else "Connected · idle"
                return {"type": "mode", "mode": mode}
            if self.mode == "Virtual Gamepad" and kind == "gamepad":
                self.controller.report(message)
                return
            if kind == "telemetry" and self.mode == "Device Telemetry":
                names = {"percent", "millivolts", "temperature_tenths_c", "current_ua",
                         "average_current_ua", "charge_uah", "energy_nwh",
                         "thermal_status", "free_bytes", "status"}
                self.telemetry = {k: v for k, v in message.items() if k in names and type(v) is int
                                  and -(2**63) <= v < 2**63}
                return
            if self.mode == "Trackpad" and kind in {"move", "scroll"}:
                bound = 250 if kind == "move" else 8
                getattr(self.backend, kind)(*self.coords(message, -bound, bound, ints=True))
                return
            if self.mode == "Drawing Tablet" and kind == "absolute":
                self.backend.absolute(*self.coords(message, 0, 1))
                return
            if self.mode in {"Trackpad", "Drawing Tablet"} and kind == "button":
                button, down = message.get("button"), message.get("down")
                if not isinstance(button, str) or button not in {"left", "right"} or type(down) is not bool:
                    raise ValueError("Invalid mouse button.")
                if down:
                    if button in self.held:
                        return
                    self.held.add(button)
                self.backend.button(button, down)
                if not down:
                    self.held.discard(button)
                return
            key = message.get("key")
            if self.mode == "Numeric Keypad" and kind == "key" and isinstance(key, str) and key in KEYPAD:
                self.backend.chord([key])
                return
            if self.mode in {"Macro Pad", "Stream Control"} and kind == "macro":
                label = message.get("label")
                if isinstance(label, str) and label in self.macros:
                    for chord in self.macros[label]:
                        self.backend.chord(chord)
                    return
            raise ValueError("Event unavailable in the active mode.")

    def detached(self):
        with self.lock:
            self.connection = None
            self.release()
            self.mode = ""
            self.telemetry = {}
            self.status = "Phone disconnected · start a new session"

    def stop(self):
        with self.lock:
            self.stopped = True
            if self.connection:
                try:
                    self.connection.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
            self.release()
            if self.backend:
                self.backend.close()
                self.backend = None
            self.telemetry = {}
        self.server.shutdown()
        self.server.server_close()
        if self.remote_port is not None:
            try:
                self.command("reverse", "--remove", f"tcp:{self.remote_port}")
            except (OSError, subprocess.SubprocessError):
                pass


class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True
    request_queue_size = 4

    def __init__(self, *args):
        self.slots = threading.BoundedSemaphore(4)
        super().__init__(*args)

    def process_request(self, request, address):
        if not self.slots.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, address)
        except Exception:
            self.slots.release()
            raise

    def process_request_thread(self, request, address):
        try:
            super().process_request_thread(request, address)
        finally:
            self.slots.release()


class Handler(socketserver.StreamRequestHandler):
    def read_message(self):
        line = self.rfile.readline(4097)
        if not line:
            return None
        if len(line) > 4096 or not line.endswith(b"\n"):
            raise ValueError("Frame must be a JSON line of at most 4096 bytes.")
        value = json.loads(line)
        if not isinstance(value, dict):
            raise ValueError("Frame must be a JSON object.")
        return value

    def write_message(self, value):
        self.wfile.write(json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode("utf-8") + b"\n")

    def handle(self):
        self.request.settimeout(4)
        session = self.server.session
        paired = False
        bucket, count = time.monotonic(), 0
        try:
            with session.lock:
                if session.used or session.stopped:
                    return
            message = self.read_message()
            if message is None:
                return
            response = session.authenticate(message, self.request)
            paired = True
            self.write_message(response)
            while (message := self.read_message()) is not None:
                now = time.monotonic()
                if now - bucket >= 1:
                    bucket, count = now, 0
                count += 1
                if count > 240:
                    raise ValueError("Event rate exceeded.")
                try:
                    response = session.apply(message)
                except (RuntimeError, OSError) as error:
                    self.write_message({"type": "error", "message": str(error)})
                    return
                if response is not None:
                    self.write_message(response)
        except (UnicodeError, ValueError, OSError, RecursionError):
            pass
        finally:
            if paired:
                session.detached()


class Manager:
    def __init__(self, args):
        self.args = args
        self.session = None
        self.emergency = threading.Event()
        self.hotkey_registered = threading.Event()
        self.root = tk.Tk()
        self.root.title(f"ADM Peripheral Manager · {args.name} · {version()['channel']}")
        self.root.minsize(520, 450)
        self.root.protocol("WM_DELETE_WINDOW", self.close)
        self.root.bind("<Escape>", lambda event: self.stop())
        self.status = tk.StringVar(value="Select Start session when you are ready to enable a peripheral.")
        self.readings = tk.StringVar()
        frame = ttk.Frame(self.root, padding=18)
        frame.pack(fill="both", expand=True)
        ttk.Label(frame, text=args.name, font=("TkDefaultFont", 15, "bold")).pack(anchor="w")
        ttk.Label(frame, text=str(socket.gethostname()), wraplength=480).pack(anchor="w")
        ttk.Label(frame, textvariable=self.status, wraplength=480).pack(anchor="w", pady=8)
        ttk.Label(frame, textvariable=self.readings, wraplength=480).pack(anchor="w")
        self.hotkey_label = ttk.Label(frame, text="Esc stops input while this window is focused.")
        self.hotkey_label.pack(anchor="w")
        if sys.platform == "win32":
            threading.Thread(target=self.watch_windows_hotkey, daemon=True).start()
        controls = ttk.Frame(frame)
        controls.pack(fill="x", pady=5)
        for name, action in (("Check companion", self.check), ("Install APK…", self.install),
                             ("Start session", self.start), ("Stop input (Esc)", self.stop)):
            ttk.Button(controls, text=name, command=action).pack(side="left")
        ttk.Label(frame, text="Macro and stream shortcuts · JSON key chords").pack(anchor="w", pady=(12, 2))
        self.editor = tk.Text(frame, height=10, width=62)
        self.editor.pack(fill="both", expand=True)
        folder = Path(os.environ.get("APPDATA") or os.environ.get("XDG_CONFIG_HOME") or Path.home()/".config")
        identity = hashlib.sha256(args.profile_id.encode()).hexdigest()[:24]
        self.profile = folder/"adm-universal"/"peripherals"/f"{identity}.json"
        try:
            macros = validate_macros(json.loads(self.profile.read_text("utf-8"))) if self.profile.exists() else DEFAULT_MACROS
        except (ValueError, OSError):
            macros = DEFAULT_MACROS
        self.editor.insert("1.0", json.dumps(macros, indent=2))
        profiles = ttk.Frame(frame)
        profiles.pack(fill="x", pady=(8, 0))
        for name, action in (("Save profile", self.save), ("Import…", self.import_profile), ("Export…", self.export_profile)):
            ttk.Button(profiles, text=name, command=action).pack(side="left")
        self.root.after(300, self.refresh)

    def watch_windows_hotkey(self):
        import ctypes as c
        from ctypes import wintypes
        user = c.WinDLL("user32")
        if not user.RegisterHotKey(None, 1, 0x4003, 0x7B):
            return
        self.hotkey_registered.set()
        message = wintypes.MSG()
        try:
            while user.GetMessageW(c.byref(message), None, 0, 0) > 0:
                if message.message == 0x0312:
                    self.emergency.set()
        finally:
            user.UnregisterHotKey(None, 1)

    def command(self, *args):
        return subprocess.run([self.args.adb, "-s", self.args.serial, *args], check=True,
                              capture_output=True, text=True, timeout=15).stdout.strip()

    def check(self):
        try:
            result = self.command("shell", "dumpsys", "package", PACKAGE)
            version = re.search(r"(?m)^\s*versionName=(\S+)", result)
            self.status.set(f"ADM Companion {version[1]} detected." if version else "ADM Companion is not installed.")
        except (OSError, subprocess.SubprocessError):
            self.status.set("Could not query the selected ADB device.")

    def install(self):
        path = filedialog.askopenfilename(filetypes=[("Android package", "*.apk")])
        if path and messagebox.askyesno("Install or update APK", f"Install the selected APK on {self.args.name}?\n{Path(path).name}"):
            try:
                result = self.command("install", "-r", path)
                if "Success" not in result:
                    raise RuntimeError(result)
                self.check()
            except (OSError, RuntimeError, subprocess.SubprocessError):
                self.status.set("APK install failed. Check device approval and signing compatibility.")

    def read_profile(self):
        return validate_macros(json.loads(self.editor.get("1.0", "end")))

    def save(self):
        try:
            profile = self.read_profile()
            self.profile.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.profile.with_suffix(".tmp")
            if self.profile.exists():
                shutil.copyfile(self.profile, self.profile.with_suffix(".json.bak"))
            tmp.write_text(json.dumps(profile, indent=2), encoding="utf-8")
            tmp.replace(self.profile)
            self.status.set("Profile saved for this device.")
        except (ValueError, OSError) as error:
            messagebox.showerror("Profile", str(error))

    def import_profile(self):
        self.exchange_profile(True)

    def export_profile(self):
        self.exchange_profile(False)

    def exchange_profile(self, load):
        dialog = filedialog.askopenfilename if load else filedialog.asksaveasfilename
        path = dialog(filetypes=[("JSON macro profile", "*.json")], defaultextension=".json")
        if not path:
            return
        try:
            path = Path(path)
            if load:
                if path.stat().st_size > 32768:
                    raise ValueError("Profile is too large.")
                value = validate_macros(json.loads(path.read_text("utf-8")))
                self.editor.delete("1.0", "end")
                self.editor.insert("1.0", json.dumps(value, indent=2))
            else:
                path.write_text(json.dumps(self.read_profile(), indent=2), encoding="utf-8")
        except (ValueError, OSError) as error:
            messagebox.showerror("Profile", str(error))

    def start(self):
        if self.session:
            self.stop()
        try:
            self.session = Session(self.args.adb, self.args.serial, self.read_profile())
            self.session.launch()
        except (ValueError, RuntimeError, OSError, subprocess.SubprocessError) as error:
            self.stop()
            messagebox.showerror("Companion connection", str(error))

    def stop(self):
        if self.session:
            self.session.stop()
            self.session = None
        self.status.set("Stopped")
        self.readings.set("")

    def close(self):
        self.stop()
        self.root.destroy()

    def refresh(self):
        if self.hotkey_registered.is_set():
            self.hotkey_label.configure(text="Global emergency stop: Ctrl+Alt+F12")
        if self.emergency.is_set():
            self.emergency.clear()
            self.stop()
        session = self.session
        if session:
            expired = False
            ended = False
            with session.lock:
                if not session.used and time.monotonic() > session.deadline:
                    expired = True
                elif session.used:
                    self.status.set(session.status)
                    ended = session.connection is None
                else:
                    self.status.set(f"{session.status}. Enter code {session.code} on the phone.")
                self.readings.set("  ·  ".join(f"{key} {value}" for key, value in session.telemetry.items()))
            if expired or ended:
                self.stop()
                self.status.set("Connection code expired. Start another session." if expired
                                else "Phone disconnected. Start another session.")
        self.root.after(300, self.refresh)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", required=True)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--name", required=True)
    parser.add_argument("--profile-id", required=True)
    args = parser.parse_args()
    manager = Manager(args)
    signal.signal(signal.SIGTERM, lambda *_: manager.emergency.set())
    mark_ready()
    manager.root.mainloop()


if __name__ == "__main__":
    main()
