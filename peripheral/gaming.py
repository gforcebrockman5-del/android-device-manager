#!/usr/bin/env python3
"""PC-to-Android Gaming Mode using scrcpy UHID, with a separate control panel."""
import argparse
from collections import deque
import ctypes
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import tempfile
import threading
import time
import tkinter as tk
from tkinter import filedialog, messagebox, ttk
from component import mark_ready, version
from gamepad_backend import GamepadLock

DEFAULTS = dict(gamepad=True, keyboard=False, mouse=False, fullscreen=False,
                size=1080, fps=60, bitrate="12M", codec="h264", audio=True,
                audio_buffer=50, video_buffer=0, screen_off=False, no_wake=False,
                awake=False, top=False, borderless=False, controller_only=False)
PRESETS = {
    "USB Performance": dict(size=1920, bitrate="24M", fps=60),
    "Wireless Balanced": dict(size=1280, bitrate="10M", fps=60),
    "Wireless Low Latency": dict(size=960, bitrate="6M", fps=45, audio_buffer=40),
    "Controller Only": dict(controller_only=True, audio=False),
}


def build_args(binary, serial, profile, flags, recording=None):
    boolean = {key for key, val in DEFAULTS.items() if type(val) is bool}
    if any(type(profile.get(key)) is not bool for key in boolean):
        raise ValueError("Switch settings must be true or false.")
    result = [binary, "-s", serial]

    def add(option, value=None):
        if option not in flags:
            raise ValueError(f"This scrcpy build does not support {option}. Use a supported upstream build.")
        result.append(option if value is None else f"{option}={value}")

    for key in ("gamepad", "keyboard", "mouse"):
        if profile[key]:
            add("--" + key, "uhid")
    if profile["controller_only"]:
        if not any(profile[key] for key in ("gamepad", "keyboard", "mouse")):
            raise ValueError("Enable at least one UHID device for Controller Only.")
        if recording:
            raise ValueError("Controller Only has no audio or video to record.")
        add("--no-video")
        add("--no-audio")
    else:
        for key, option, bounds in (("size", "--max-size", (320, 4096)), ("fps", "--max-fps", (1, 240)),
                                    ("video_buffer", "--video-buffer", (0, 2500)),
                                    ("audio_buffer", "--audio-buffer", (0, 2500))):
            if key == "audio_buffer" and not profile["audio"]:
                continue
            try:
                number = int(profile.get(key))
            except (ValueError, TypeError):
                raise ValueError(f"{key.replace('_', ' ').capitalize()} must be an integer.") from None
            if not bounds[0] <= number <= bounds[1]:
                raise ValueError(f"{key.replace('_', ' ').capitalize()} must be between {bounds[0]} and {bounds[1]}.")
            add(option, number)
        bitrate = str(profile.get("bitrate", "")).upper()
        if not re.fullmatch(r"(?:[1-9]|[1-9][0-9])M", bitrate):
            raise ValueError("Enter a video bitrate from 1M to 99M.")
        if profile.get("codec") not in {"h264", "h265", "av1"}:
            raise ValueError("Choose h264, h265 or av1.")
        add("--video-bit-rate", bitrate)
        add("--video-codec", profile["codec"])
        if not profile["audio"]:
            add("--no-audio")
        if recording:
            add("--record", str(recording))
        for setting, option in (("fullscreen", "--fullscreen"), ("top", "--always-on-top"),
                                ("borderless", "--window-borderless"), ("screen_off", "--turn-screen-off")):
            if profile[setting]:
                add(option)
    for setting, option in (("no_wake", "--no-power-on"), ("awake", "--stay-awake")):
        if profile[setting]:
            add(option)
    return result


def scrcpy_help(binary):
    result = subprocess.run([binary, "--help"], check=True, capture_output=True, text=True, timeout=6)
    return frozenset(re.findall(r"--[a-z][a-z-]+", result.stdout))


def close_windows(pid):
    from ctypes import wintypes
    user = ctypes.WinDLL("user32", use_last_error=True)
    cb_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    user.GetWindowThreadProcessId.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.DWORD))
    user.PostMessageW.argtypes = (wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM)
    found = False

    @cb_type
    def notify(hwnd, _):
        nonlocal found
        owner = wintypes.DWORD()
        user.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and user.IsWindowVisible(hwnd):
            found |= bool(user.PostMessageW(hwnd, 0x0010, 0, 0))
        return True
    user.IsWindowVisible.argtypes = (wintypes.HWND,)
    user.EnumWindows.argtypes = (cb_type, wintypes.LPARAM)
    user.EnumWindows(notify, 0)
    return found


def profile_path(identity):
    import hashlib
    directory = Path(os.environ.get("APPDATA") or os.environ.get("XDG_CONFIG_HOME") or Path.home()/".config")
    key = hashlib.sha256(identity.encode()).hexdigest()[:24]
    return directory/"adm-universal"/"gaming"/f"{key}.json"


def save_profile(path, values):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as file:
        temp = Path(file.name)
        json.dump(values, file, indent=2)
    try:
        if path.exists():
            path.with_suffix(".json.bak").write_bytes(path.read_bytes())
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)


class GamingPanel:
    def __init__(self, args, flags):
        self.args, self.flags = args, flags
        self.path = profile_path(args.profile_id)
        try:
            saved = json.loads(self.path.read_text("utf-8")) if self.path.is_file() else {}
        except (ValueError, OSError):
            saved = {}
        preset = "USB Performance" if args.transport == "USB" else "Wireless Balanced"
        values = DEFAULTS | PRESETS[preset] | (saved if isinstance(saved, dict) else {})
        self.process = None
        self.controller_lock = None
        self.records = deque(maxlen=30)
        self.session_recording = False
        self.started_at = 0
        self.stop_requested_at = None
        self.last_sample = 0
        self.last_battery = None
        self.battery_reading = None
        self.battery_busy = False
        self.closing = False
        self.root = tk.Tk()
        self.root.title(f"ADM Gaming Mode · PC → Android · {version()['channel']}")
        self.root.protocol("WM_DELETE_WINDOW", self.close)
        frame = ttk.Frame(self.root, padding=18)
        frame.pack(fill="both", expand=True)
        ttk.Label(frame, text=f"{args.name} · {args.transport}", font=("TkDefaultFont", 14, "bold")).grid(
            row=0, columnspan=2, sticky="w")
        self.status = tk.StringVar(value="Configure a session. UHID requires no ADM Companion.")
        self.status_label = ttk.Label(frame, textvariable=self.status, wraplength=560)
        self.status_label.grid(row=1, columnspan=2, sticky="w", pady=5)
        self.battery = tk.StringVar(value="Battery: waiting for device")
        ttk.Label(frame, textvariable=self.battery).grid(row=2, columnspan=2, sticky="w")
        self.preset = tk.StringVar(value=preset)
        choices = ttk.Combobox(frame, textvariable=self.preset, values=list(PRESETS), state="readonly")
        choices.grid(row=3, columnspan=2, sticky="ew", pady=6)
        choices.bind("<<ComboboxSelected>>", self.set_preset)
        options = (("gamepad", "Forward physical gamepad"), ("keyboard", "Forward physical keyboard"),
                   ("mouse", "Forward relative mouse"), ("audio", "Forward audio"), ("fullscreen", "Fullscreen"),
                   ("screen_off", "Turn Android screen off"), ("no_wake", "Do not wake Android"),
                   ("awake", "Stay awake while plugged in"), ("top", "Always on top"), ("borderless", "Borderless"),
                   ("controller_only", "Controller only · no video or audio"))
        self.variables = {}
        for index, (key, text) in enumerate(options):
            variable = tk.BooleanVar(value=values[key])
            self.variables[key] = variable
            ttk.Checkbutton(frame, text=text, variable=variable).grid(row=4+index//2,column=index%2,sticky="w")
        for index, (key, text) in enumerate((("size", "Maximum video dimension"), ("fps", "Maximum FPS"),
                 ("bitrate", "Video bitrate"), ("codec", "Video codec"), ("audio_buffer", "Audio buffer ms"),
                 ("video_buffer", "Video buffer ms"))):
            ttk.Label(frame,text=text).grid(row=10+index,column=0,sticky="w")
            variable = tk.StringVar(value=values[key])
            self.variables[key] = variable
            control = (ttk.Combobox(frame,textvariable=variable,values=("h264","h265","av1"),state="readonly")
                       if key=="codec" else ttk.Entry(frame,textvariable=variable))
            control.grid(row=10+index,column=1,sticky="ew")
        buttons = ttk.Frame(frame)
        buttons.grid(row=16,columnspan=2,pady=(10,4),sticky="w")
        for label, action in (("Start", self.start), ("Start recording…", self.record), ("Stop", self.stop),
                              ("Save settings", self.save)):
            ttk.Button(buttons,text=label,command=action).pack(side="left")
        ttk.Label(frame,text="Release captured mouse in scrcpy: press and release Alt or Super.",
                  wraplength=550).grid(row=17,columnspan=2,sticky="w")
        ttk.Label(frame,text="Changes apply at the next launch. Stop and restart to switch settings.",
                  wraplength=550).grid(row=18,columnspan=2,sticky="w")
        self.root.after(200, self.refresh)

    def set_preset(self, _=None):
        for key, value in (DEFAULTS | PRESETS[self.preset.get()]).items():
            self.variables[key].set(value)

    def settings(self):
        return {key: value.get() for key, value in self.variables.items()}

    def save(self):
        try:
            build_args(self.args.scrcpy,self.args.serial,self.settings(),self.flags)
            save_profile(self.path,self.settings())
        except (ValueError,OSError) as error:
            messagebox.showerror("Gaming settings",str(error),parent=self.root)

    def record(self):
        path = filedialog.asksaveasfilename(parent=self.root, defaultextension=".mkv",
                                            filetypes=[("Matroska video","*.mkv")])
        if path:
            self.start(Path(path))

    def start(self, recording=None):
        if self.process is not None:
            self.status.set("Stop the current session before changing settings.")
            return
        if self.settings()["gamepad"] and self.args.virtual_controller_active:
            self.status.set("Stop the virtual controller first to avoid forwarding its input back to Android.")
            return
        try:
            command = build_args(self.args.scrcpy,self.args.serial,self.settings(),self.flags,recording)
            if self.settings()["gamepad"]:
                self.controller_lock = GamepadLock()
            env = dict(os.environ, ADB=self.args.adb)
            self.process = subprocess.Popen(command, cwd=Path(self.args.scrcpy).resolve().parent,
                                            env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                            text=True, errors="replace", start_new_session=os.name != "nt")
        except (ValueError,OSError,RuntimeError) as error:
            if self.controller_lock:
                self.controller_lock.close()
                self.controller_lock = None
            messagebox.showerror("Gaming Mode",str(error),parent=self.root)
            return
        self.started_at = time.monotonic()
        self.session_recording = bool(recording)
        self.records.clear()
        self.stop_requested_at = None
        self.status.set("Starting scrcpy…")
        threading.Thread(target=self.capture,args=(self.process,),daemon=True).start()

    def capture(self, process):
        with process.stdout as stream:
            for line in stream:
                # Keep only classifications. Raw scrcpy logs may include the ADB serial and file paths.
                lower=line.lower()
                if "error:" in lower:
                    cause = next((v for k, v in (
                        ("uhid","UHID is unavailable on this Android build."),
                        ("unauthorized","Approve ADB debugging on the phone."),
                        ("device","Check the selected ADB connection."),
                        ("encoder","Try another codec or a smaller video size."),
                    ) if k in lower), "scrcpy reported a startup or session error.")
                    self.records.append(cause)

    def stop(self):
        if not self.process or self.stop_requested_at is not None:
            return
        try:
            if os.name == "nt":
                if not close_windows(self.process.pid):
                    if self.session_recording:
                        self.status.set("Close the scrcpy window to finalize the recording.")
                        return
                    self.process.terminate()
            else:
                os.killpg(self.process.pid, signal.SIGINT)
            self.stop_requested_at = time.monotonic()
            self.status.set("Stopping scrcpy…")
        except OSError:
            pass

    def close(self):
        if self.process:
            self.closing = True
            self.stop()
        else:
            self.root.destroy()

    def sample_battery(self):
        try:
            data=subprocess.run([self.args.adb,"-s",self.args.serial,"shell","dumpsys","battery"],
                                capture_output=True,text=True,check=True,timeout=2).stdout
            level=re.search(r"(?m)^\s*level:\s*(\d+)",data)
            temp=re.search(r"(?m)^\s*temperature:\s*(-?\d+)",data)
            status=re.search(r"(?m)^\s*status:\s*(\d+)",data)
            charge=re.search(r"(?m)^\s*Charge counter:\s*(\d+)",data)
            label={"2":"charging","3":"discharging","4":"not charging","5":"full"}.get(status[1],"unknown") if status else "unknown"
            pieces=[f"Battery: {level[1]}%" if level else "Battery unavailable", label]
            if temp:
                pieces.append(f"{int(temp[1])/10:.1f} °C")
            current=(time.monotonic(), int(charge[1]), label) if charge else None
            if current and self.last_battery and current[2]==self.last_battery[2] and current[0]-self.last_battery[0]>=300:
                delta=(current[1]-self.last_battery[1])*3.6/(current[0]-self.last_battery[0])
                pieces.append(f"estimated battery trend {delta:+.0f} mA")
                self.last_battery=current
            elif current and (not self.last_battery or current[2]!=self.last_battery[2]):
                self.last_battery=current
            self.battery_reading=" · ".join(pieces)
        except (OSError,subprocess.SubprocessError):
            self.battery_reading="Battery telemetry unavailable."
        finally:
            self.battery_busy=False

    def refresh(self):
        if self.battery_reading is not None:
            self.battery.set(self.battery_reading)
        if not self.battery_busy and time.monotonic()-self.last_sample>10:
            self.battery_busy=True
            self.last_sample=time.monotonic()
            threading.Thread(target=self.sample_battery,daemon=True).start()
        if self.process:
            code=self.process.poll()
            if code is not None:
                self.status.set(self.records[-1] if self.records else f"Session ended (scrcpy exit {code}).")
                self.process=None
                if self.controller_lock:
                    self.controller_lock.close()
                    self.controller_lock = None
                if self.closing:
                    self.root.destroy()
                    return
            elif self.stop_requested_at is None and time.monotonic()-self.started_at>2:
                self.status.set(self.records[-1] if self.records else "Session running on the selected transport.")
        self.root.after(250,self.refresh)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for key in ("adb","scrcpy","serial","name","profile-id","transport"):
        parser.add_argument("--"+key,required=True)
    parser.add_argument("--virtual-controller-active", action="store_true")
    args=parser.parse_args()
    app=GamingPanel(args,scrcpy_help(args.scrcpy))
    mark_ready()
    app.root.mainloop()


if __name__=="__main__":
    main()
