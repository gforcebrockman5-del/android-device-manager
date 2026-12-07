from pathlib import Path
import sys
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"peripheral"))
from gamepad_backend import validate
from gaming import DEFAULTS, PRESETS, build_args


class GamingTests(unittest.TestCase):
    def test_controller_only_has_no_video_or_audio(self):
        flags={"--gamepad","--no-video","--no-audio","--no-power-on"}
        profile=DEFAULTS|PRESETS["Controller Only"]|{"no_wake":True}
        self.assertEqual(build_args("scrcpy","fixture",profile,flags),
                         ["scrcpy","-s","fixture","--gamepad=uhid","--no-video","--no-audio","--no-power-on"])

    def test_controller_only_requires_forwarded_input(self):
        with self.assertRaisesRegex(ValueError,"Enable at least"):
            build_args("scrcpy","fixture",DEFAULTS|{"controller_only":True,"gamepad":False},set())

    def test_unsupported_client_reports_exact_capability(self):
        with self.assertRaisesRegex(ValueError,"--gamepad"):
            build_args("scrcpy","fixture",DEFAULTS,{"--no-audio"})

    def test_virtual_reports_require_bounds_and_increasing_sequence(self):
        report={"seq":1,"axes":[-32767,0,1,32767,0,32767],"buttons":3,"hat":[-1,1]}
        self.assertEqual(validate(report,0), (1,(-32767,0,1,32767,0,32767),3,(-1,1)))
        for invalid in (report|{"seq":0},report|{"axes":[0,0,0,0,-1,0]},
                        report|{"hat":[0,2]},report|{"buttons":True}):
            with self.assertRaises(ValueError):
                validate(invalid,0)
