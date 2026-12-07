import json
from pathlib import Path
import socket
import sys
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "peripheral"))
import manager


class FakeInput:
    def __init__(self):
        self.calls = []

    def move(self, x, y):
        self.calls.append(("move", x, y))

    def absolute(self, x, y):
        self.calls.append(("absolute", x, y))

    def scroll(self, x, y):
        self.calls.append(("scroll", x, y))

    def button(self, button, down):
        self.calls.append(("button", button, down))

    def chord(self, keys):
        self.calls.append(("chord", tuple(keys)))

    def close(self):
        self.calls.append(("close",))


class ProtocolTests(unittest.TestCase):
    def setUp(self):
        self.backend = FakeInput()
        native = patch.object(manager, "native_input", return_value=self.backend)
        native.start()
        self.addCleanup(native.stop)
        self.session = manager.Session("unused", "test-device", {"Copy": [["CTRL", "C"]]})
        self.addCleanup(self.session.stop)

    @staticmethod
    def write(stream, message):
        stream.write(json.dumps(message).encode() + b"\n")
        stream.flush()

    def client(self, code=None, version=1):
        connection = socket.create_connection(self.session.server.server_address, timeout=2)
        stream = connection.makefile("rwb")
        self.addCleanup(connection.close)
        self.addCleanup(stream.close)
        self.write(stream, {"type": "hello", "version": version, "code": code or self.session.code})
        return connection, stream

    def test_only_one_versioned_authorized_client(self):
        self.assertEqual(self.session.server.server_address[0], "127.0.0.1")
        _, bad = self.client("f" * 12)
        self.assertEqual(bad.readline(), b"")
        _, incompatible = self.client(version=2)
        self.assertEqual(incompatible.readline(), b"")
        _, good = self.client()
        self.assertEqual(json.loads(good.readline())["type"], "ready")
        _, replay = self.client()
        self.assertEqual(replay.readline(), b"")

    def test_disconnect_releases_held_input(self):
        connection, stream = self.client()
        self.assertEqual(json.loads(stream.readline())["macros"], ["Copy"])
        self.write(stream, {"type": "mode", "mode": "Trackpad"})
        self.assertEqual(json.loads(stream.readline())["mode"], "Trackpad")
        self.write(stream, {"type": "move", "x": 2, "y": -2})
        self.write(stream, {"type": "button", "button": "left", "down": True})
        stream.close()
        connection.close()
        deadline = time.monotonic() + 2
        while ("button", "left", False) not in self.backend.calls and time.monotonic() < deadline:
            time.sleep(.02)
        self.assertEqual(self.backend.calls,
                         [("move", 2, -2), ("button", "left", True), ("button", "left", False)])

    def test_input_requires_explicit_mode_and_typed_fields(self):
        _, stream = self.client()
        stream.readline()
        self.write(stream, {"type": "move", "x": 2, "y": 1})
        self.assertEqual(stream.readline(), b"")
        self.assertEqual(self.backend.calls, [])

    def test_macros_numeric_keys_and_telemetry_are_mode_scoped(self):
        _, stream = self.client()
        stream.readline()
        for mode, message in (
            ("Numeric Keypad", {"type": "key", "key": "KP7"}),
            ("Macro Pad", {"type": "macro", "label": "Copy"}),
            ("Device Telemetry", {"type": "telemetry", "percent": 14, "current_ua": -200000,
                                  "unrelated": 5}),
        ):
            self.write(stream, {"type": "mode", "mode": mode})
            self.assertEqual(json.loads(stream.readline())["mode"], mode)
            self.write(stream, message)
        deadline = time.monotonic() + 2
        while not self.session.telemetry and time.monotonic() < deadline:
            time.sleep(.02)
        self.assertEqual(self.session.telemetry, {"percent": 14, "current_ua": -200000})
        self.assertEqual(self.backend.calls, [("chord", ("KP7",)), ("chord", ("CTRL", "C"))])

    def test_macro_profile_rejects_command_payload(self):
        with self.assertRaises(ValueError):
            manager.validate_macros({"Run": [["powershell.exe"]]})
        with self.assertRaises(ValueError):
            manager.validate_macros({"Bad": [[]]})
