import ipaddress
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
        self.resolve = runpy.run_path(str(SOURCE))["resolve"]
        self.scope = self.resolve.__globals__
        self.scope["CONFIG"] = Path(self.temp.name) / "adm-universal" / "devices.json"
        self.scope["pc_addresses"] = lambda: [("fixture-pc", ipaddress.ip_interface("192.0.2.200/24"))]
        self.online = ["demo-usb"]
        self.ids = {"demo-usb": "demo-hardware", "192.0.2.8:5555": "demo-hardware"}
        self.replies = {}
        self.scope["adb"] = self.adb

    def adb(self, *args, **kwargs):
        if args in self.replies:
            return self.replies[args]
        if args == ("devices", "-l"):
            return "".join(f"{serial} device model:SameModel\n" for serial in self.online)
        if args == ("mdns", "services") or args[0] == "connect":
            return ""
        if args[2:4] == ("shell", "getprop"):
            return self.ids.get(args[1], "")
        if args[2:5] == ("shell", "ip", "-o"):
            return "3: swlan0 inet 192.0.2.8/24 scope global swlan0"
        self.fail(f"Unexpected ADB command: {args}")

    def test_hotspot_address_uses_same_subnet_and_verified_identity(self):
        device = {"name": "Demo", "usb": "demo-usb", "wifi": "192.0.2.5:5555", "fps": 30}
        self.assertEqual(self.resolve(device, [device]), "demo-usb")
        self.assertEqual(device["wifi"], "192.0.2.8:5555")
        self.assertEqual(json.loads(self.scope["CONFIG"].read_text()), [device])
        self.assertEqual(device["fps"], 30)
        self.assertEqual(device["hardware_id"], "demo-hardware")

    def test_usb_only_does_not_connect_standby(self):
        device = {"name": "Demo", "usb": "demo-usb", "wifi": "192.0.2.5:5555"}
        self.assertEqual(self.resolve(device, [device], "USB"), "demo-usb")
        self.assertEqual(device["wifi"], "192.0.2.5:5555")

    def test_rejects_wrong_hardware_even_when_model_matches(self):
        device = {"name": "Demo", "usb": "demo-usb", "wifi": "192.0.2.5:5555"}
        self.ids["192.0.2.8:5555"] = "different-device"
        self.assertEqual(self.resolve(device, [device]), "demo-usb")
        self.assertEqual(device["wifi"], "192.0.2.5:5555")
        self.online = ["192.0.2.8:5555"]
        with self.assertRaises(RuntimeError):
            self.resolve(device, [device])

    def test_usb_loss_preserves_the_physical_profile(self):
        device = {"name": "Demo", "usb": "demo-usb", "wifi": "192.0.2.8:5555"}
        self.online.append("192.0.2.8:5555")
        self.assertEqual(self.resolve(device, [device]), "demo-usb")
        identity = device["id"]
        self.online.remove("demo-usb")
        self.assertEqual(self.resolve(device, [device]), "192.0.2.8:5555")
        self.assertEqual(device["id"], identity)
        self.online.append("demo-usb")
        self.assertEqual(self.resolve(device, [device]), "demo-usb")
        self.assertEqual(device["id"], identity)

    def test_topology_filters_cellular_and_supports_ipv6(self):
        raw = ("2: rmnet_data0 inet 192.0.2.20/24 scope global rmnet_data0\n"
               "3: swlan0 inet 192.0.2.8/24 scope global swlan0\n"
               "4: rndis0 inet6 fd00:1234::50/64 scope global\n"
               "5: lan0 inet 198.51.100.1/24 scope global\n")
        host = self.scope["pc_addresses"]() + [("usb-test", ipaddress.ip_interface("fd00:1234::1/64"))]
        facts = list(self.scope["reachable_addresses"](raw, host))
        self.assertEqual([item[0] for item in facts], ["swlan0", "rndis0"])
        self.assertTrue(facts[0][3].startswith("Android-hosted hotspot"))
        self.assertEqual(self.scope["format_endpoint"](facts[1][1].ip, 5555), "[fd00:1234::50]:5555")
