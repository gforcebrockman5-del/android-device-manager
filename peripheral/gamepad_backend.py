"""Optional Linux virtual controller. No permissions or drivers are installed by ADM."""
import os
from pathlib import Path
import sys

BUTTON_NAMES=("BTN_SOUTH","BTN_EAST","BTN_WEST","BTN_NORTH","BTN_TL","BTN_TR",
              "BTN_SELECT","BTN_START","BTN_THUMBL","BTN_THUMBR","BTN_MODE")
KEYS_MASK=(1<<len(BUTTON_NAMES))-1


def validate(report, previous):
    sequence=report.get("seq")
    axes=report.get("axes")
    buttons=report.get("buttons")
    hat=report.get("hat")
    if (type(sequence) is not int or not previous<sequence<=2**31-1
            or not isinstance(axes,list) or len(axes)!=6
            or any(type(x) is not int or not (-32767 if i<4 else 0)<=x<=32767 for i,x in enumerate(axes))
            or type(buttons) is not int or not 0<=buttons<=KEYS_MASK
            or not isinstance(hat,list) or len(hat)!=2 or any(type(x) is not int or x not in {-1,0,1} for x in hat)):
        raise ValueError("Invalid controller state.")
    return sequence, tuple(axes), buttons, tuple(hat)


class GamepadLock:
    def __init__(self):
        self.file=None
        if not sys.platform.startswith("linux"):
            return
        import fcntl
        base=Path(os.environ.get("XDG_RUNTIME_DIR") or (Path.home()/".local/state"))/"adm-universal"
        base.mkdir(mode=0o700,parents=True,exist_ok=True)
        self.file=(base/"controller.lock").open("a")
        try:
            fcntl.flock(self.file, fcntl.LOCK_EX|fcntl.LOCK_NB)
        except OSError:
            self.close()
            raise RuntimeError("Stop the other ADM controller session first. This prevents input feedback.") from None

    def close(self):
        if self.file:
            self.file.close()
            self.file=None


class VirtualController:
    def __init__(self):
        if not sys.platform.startswith("linux"):
            raise RuntimeError("Virtual Gamepad is experimental on Linux. No Windows virtual controller driver is included.")
        try:
            from evdev import AbsInfo, UInput, ecodes as e
            from evdev.uinput import UInputError
        except ImportError:
            raise RuntimeError("Install python-evdev and check your user's /dev/uinput access.") from None
        self.ev=e
        self.axes=(e.ABS_X,e.ABS_Y,e.ABS_RX,e.ABS_RY,e.ABS_Z,e.ABS_RZ,e.ABS_HAT0X,e.ABS_HAT0Y)
        self.buttons=tuple(getattr(e,name) for name in BUTTON_NAMES)
        ranges=[(-32767,32767)]*4+[(0,32767)]*2+[(-1,1)]*2
        caps={e.EV_KEY:list(self.buttons),e.EV_ABS:[
            (code,AbsInfo(0,minimum,maximum,0,0,0)) for code,(minimum,maximum) in zip(self.axes,ranges)
        ]}
        self.lock=GamepadLock()
        try:
            self.device=UInput(caps,name="ADM Virtual Controller",vendor=0,product=0)
        except (OSError, UInputError):
            self.lock.close()
            raise RuntimeError("Could not open /dev/uinput. Ask the system owner for scoped access.") from None
        self.last=None
        self.sequence=-1
        try:
            self.emit((0,)*6,0,(0,0))
        except OSError:
            self.close()
            raise

    def report(self,message):
        sequence,axes,buttons,hat=validate(message,self.sequence)
        self.sequence=sequence
        self.emit(axes,buttons,hat)

    def emit(self,axes,buttons,hat):
        values=axes+hat
        state=(values,buttons)
        if state==self.last:
            return
        old_axes,old_buttons=self.last if self.last else ((None,)*8,0)
        for code,value,old in zip(self.axes,values,old_axes):
            if value!=old:
                self.device.write(self.ev.EV_ABS,code,value)
        for i,code in enumerate(self.buttons):
            if (buttons^old_buttons)&(1<<i):
                self.device.write(self.ev.EV_KEY,code,int(bool(buttons&(1<<i))))
        self.device.syn()
        self.last=state

    def close(self):
        try:
            self.emit((0,)*6,0,(0,0))
        except OSError:
            pass
        finally:
            try:
                self.device.close()
            finally:
                self.lock.close()
