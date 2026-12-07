"""Native input adapters for the explicitly enabled ADM session."""
import ctypes as C
import ctypes.util
import os
import sys
from ctypes import wintypes as W

WINDOWS_KEYS = {
    **{chr(n): n for n in range(65, 91)},
    **{str(n): 48 + n for n in range(10)},
    **{f"F{n}": 111 + n for n in range(1, 13)},
    **{f"KP{n}": 96 + n for n in range(10)},
    "CTRL": 0xA2, "SHIFT": 0xA0, "ALT": 0xA4, "ENTER": 13, "ESC": 27,
    "TAB": 9, "BACKSPACE": 8, "SPACE": 32, "KPENTER": 13, "KPPLUS": 107,
    "KPMINUS": 109, "KPMULT": 106, "KPDIV": 111, "KPDECIMAL": 110, "NUMLOCK": 144,
    "PLAYPAUSE": 179, "NEXT": 176, "PREVIOUS": 177, "MUTE": 173,
}
X11_KEYS = {
    "CTRL": "Control_L", "SHIFT": "Shift_L", "ALT": "Alt_L", "ENTER": "Return",
    "ESC": "Escape", "TAB": "Tab", "BACKSPACE": "BackSpace", "SPACE": "space",
    "KPENTER": "KP_Enter", "KPPLUS": "KP_Add", "KPMINUS": "KP_Subtract",
    "KPMULT": "KP_Multiply", "KPDIV": "KP_Divide", "KPDECIMAL": "KP_Decimal",
    "NUMLOCK": "Num_Lock", "PLAYPAUSE": "XF86AudioPlay", "NEXT": "XF86AudioNext",
    "PREVIOUS": "XF86AudioPrev", "MUTE": "XF86AudioMute",
    **{f"KP{n}": f"KP_{n}" for n in range(10)},
}


class Mouse(C.Structure):
    _fields_ = [("x", W.LONG), ("y", W.LONG), ("data", W.DWORD),
                ("flags", W.DWORD), ("time", W.DWORD), ("extra", C.c_size_t)]


class Keyboard(C.Structure):
    _fields_ = [("vk", W.WORD), ("scan", W.WORD), ("flags", W.DWORD),
                ("time", W.DWORD), ("extra", C.c_size_t)]


class Payload(C.Union):
    _fields_ = [("mouse", Mouse), ("key", Keyboard)]


class Input(C.Structure):
    _fields_ = [("type", W.DWORD), ("event", Payload)]


class WindowsInput:
    def __init__(self):
        self.api = C.WinDLL("user32", use_last_error=True)
        self.api.SendInput.argtypes = [W.UINT, C.POINTER(Input), C.c_int]
        self.api.SendInput.restype = W.UINT

    def _send(self, items):
        batch = (Input * len(items))(*items)
        if self.api.SendInput(len(items), batch, C.sizeof(Input)) != len(items):
            raise OSError("Windows did not accept all input events. Check the target's privilege level.")

    def _mouse(self, flags, x=0, y=0, data=0):
        self._send([Input(0, Payload(mouse=Mouse(x, y, data & 0xffffffff, flags, 0, 0)))])

    def move(self, x, y):
        self._mouse(1, x, y)

    def absolute(self, x, y):
        self._mouse(0xC001, round(x * 65535), round(y * 65535))

    def button(self, button, down):
        flags = {"left": (2, 4), "right": (8, 16)}
        self._mouse(flags[button][not down])

    def scroll(self, x, y):
        if x:
            self._mouse(0x1000, data=x * 120)
        if y:
            self._mouse(0x800, data=y * 120)

    def chord(self, names):
        def event(name, down):
            flags = int(name in {"KPDIV", "KPENTER", "NUMLOCK"}) | (0 if down else 2)
            return Input(1, Payload(key=Keyboard(WINDOWS_KEYS[name], 0, flags, 0, 0)))
        try:
            self._send([event(name, True) for name in names] +
                       [event(name, False) for name in reversed(names)])
        except OSError:
            self._send([event(name, False) for name in reversed(names)])
            raise

    def close(self):
        pass


class X11Input:
    def __init__(self):
        if os.environ.get("XDG_SESSION_TYPE", "").lower() == "wayland" or os.environ.get("WAYLAND_DISPLAY"):
            raise RuntimeError("Input requires an X11 session. Fill Light and telemetry remain available.")
        self.x11 = C.CDLL(ctypes.util.find_library("X11") or "libX11.so.6")
        self.xtst = C.CDLL(ctypes.util.find_library("Xtst") or "libXtst.so.6")
        D, I, U, L = C.c_void_p, C.c_int, C.c_uint, C.c_ulong
        self.x11.XOpenDisplay.argtypes, self.x11.XOpenDisplay.restype = [C.c_char_p], D
        for name, spec in {
            "XCloseDisplay": [D], "XFlush": [D], "XDefaultScreen": [D],
            "XDisplayWidth": [D, I], "XDisplayHeight": [D, I]
        }.items():
            getattr(self.x11, name).argtypes = spec
        self.x11.XStringToKeysym.argtypes, self.x11.XStringToKeysym.restype = [C.c_char_p], L
        self.x11.XKeysymToKeycode.argtypes = [D, L]
        self.x11.XKeysymToKeycode.restype = C.c_ubyte
        for name, spec in {
            "XTestFakeRelativeMotionEvent": [D, I, I, L],
            "XTestFakeMotionEvent": [D, I, I, I, L],
            "XTestFakeKeyEvent": [D, U, I, L],
            "XTestFakeButtonEvent": [D, U, I, L],
            "XTestQueryExtension": [D] + [C.POINTER(I)] * 4,
        }.items():
            getattr(self.xtst, name).argtypes = spec
        self.display = self.x11.XOpenDisplay(None)
        if not self.display:
            raise RuntimeError("No accessible X11 display.")
        if not self.xtst.XTestQueryExtension(self.display, *(C.byref(I()) for _ in range(4))):
            self.close()
            raise RuntimeError("The X11 server does not expose XTEST.")
        self.screen = self.x11.XDefaultScreen(self.display)

    def _emit(self, function, *args):
        if not getattr(self.xtst, function)(self.display, *args, 0):
            raise OSError("XTEST rejected an input event.")
        self.x11.XFlush(self.display)

    def move(self, x, y):
        self._emit("XTestFakeRelativeMotionEvent", x, y)

    def absolute(self, x, y):
        width = self.x11.XDisplayWidth(self.display, self.screen)
        height = self.x11.XDisplayHeight(self.display, self.screen)
        self._emit("XTestFakeMotionEvent", self.screen, round(x * (width - 1)), round(y * (height - 1)))

    def button(self, button, down):
        self._emit("XTestFakeButtonEvent", {"left": 1, "right": 3}[button], down)

    def scroll(self, x, y):
        for amount, positive, negative in ((x, 7, 6), (y, 4, 5)):
            for _ in range(abs(amount)):
                button = positive if amount > 0 else negative
                self._emit("XTestFakeButtonEvent", button, True)
                self._emit("XTestFakeButtonEvent", button, False)

    def chord(self, names):
        keys = [self.x11.XKeysymToKeycode(
            self.display, self.x11.XStringToKeysym(X11_KEYS.get(name, name.lower() if len(name) == 1 else name).encode("ascii")))
            for name in names]
        if not all(keys):
            raise RuntimeError("A key is unavailable in the current X11 layout.")
        held = []
        try:
            for key in keys:
                self._emit("XTestFakeKeyEvent", key, True)
                held.append(key)
        finally:
            for key in reversed(held):
                self._emit("XTestFakeKeyEvent", key, False)

    def close(self):
        self.x11.XCloseDisplay(self.display)


def native_input():
    if sys.platform == "win32":
        return WindowsInput()
    if sys.platform.startswith("linux"):
        return X11Input()
    raise RuntimeError("Native input is available on Windows and X11 Linux.")
