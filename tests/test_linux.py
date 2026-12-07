import json
from pathlib import Path
import runpy
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "linux" / "adm-universal"


class RegistryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.module = runpy.run_path(str(SOURCE))
        self.resolve = self.module["resolve"]
        self.scope = self.resolve.__globals__
        self.scope["CONFIG"] = Path(self.temp.name) / "adm-universal" / "devices.json"

    def test_usb_ip_refresh_keeps_port_and_profile(self):
        profile = {"name": "Demo", "usb": "demo-serial", "wifi": "192.0.2.5:5555", "fps": 30}

        def adb(*args, **kwargs):
            if args == ("devices", "-l"):
                return "demo-serial device model:Demo\n"
            if args == ("mdns", "services"):
                return ""
            if args[:5] == ("-s", "demo-serial", "shell", "ip", "-o"):
                return "3: wlan0 inet 192.0.2.8/24 scope global wlan0"
            self.fail(f"Unexpected ADB command: {args}")

        self.scope["adb"] = adb
        self.assertEqual(self.resolve(profile, [profile], "USB"), "demo-serial")
        self.assertEqual(profile["wifi"], "192.0.2.8:5555")
        self.assertEqual(json.loads(self.scope["CONFIG"].read_text()), [profile])
        self.assertEqual(profile["fps"], 30)

    def test_rejects_tls_endpoint_with_different_serial(self):
        profile = {"name": "Demo", "usb": "demo-serial", "wifi": "192.0.2.5:5555"}
        commands = {
            ("devices", "-l"): "demo-serial device model:Demo\n",
            ("mdns", "services"): "adb-demo-serial-id _adb-tls-connect._tcp 192.0.2.8:45678\n",
            ("connect", "192.0.2.8:45678"): "",
            ("-s", "192.0.2.8:45678", "shell", "getprop", "ro.serialno"): "different-device",
            ("-s", "demo-serial", "shell", "ip", "-o", "-4", "addr", "show", "scope", "global"): "",
        }
        self.scope["adb"] = lambda *args, **kwargs: commands[args]
        self.assertEqual(self.resolve(profile, [profile]), "demo-serial")
        self.assertEqual(profile["wifi"], "192.0.2.5:5555")
        self.assertFalse(self.scope["CONFIG"].exists())
