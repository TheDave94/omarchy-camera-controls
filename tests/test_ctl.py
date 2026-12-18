#!/usr/bin/env python3
"""Tests for bin/camera-ctl using a fake v4l2-ctl on PATH."""

import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CTL = os.path.join(ROOT, "bin", "camera-ctl")

FAKE_V4L2 = r'''#!{python}
import json, os, sys

state_path = os.environ["FAKE_V4L2_STATE"]
log_path = os.environ.get("FAKE_V4L2_LOG", "")
args = sys.argv[1:]
if log_path:
    with open(log_path, "a", encoding="utf-8") as fh:
        fh.write(" ".join(args) + "\n")
with open(state_path, "r", encoding="utf-8") as fh:
    state = json.load(fh)

def save():
    with open(state_path, "w", encoding="utf-8") as fh:
        json.dump(state, fh)

def emit_controls():
    for name, spec in state["controls"].items():
        mn, mx, step, default, value = spec
        if mn == 0 and mx == 1 and step == 1:
            print("%s 0x00000000 (bool)   : default=%d value=%d"
                  % (name, default, value))
        else:
            print("%s 0x00000000 (int)    : min=%d max=%d step=%d default=%d value=%d"
                  % (name, mn, mx, step, default, value))

for arg in args:
    if arg == "--list-ctrls":
        emit_controls()
        sys.exit(0)
    if arg == "--get-fmt-video":
        w, h = state["format"]
        print("Format Video Capture:")
        print("        Width/Height      : %d/%d" % (w, h))
        sys.exit(0)
    if arg.startswith("--set-ctrl="):
        pair = arg.split("=", 1)[1]
        if "=" not in pair:
            sys.stderr.write("bad set-ctrl\n")
            sys.exit(1)
        name, value = pair.split("=", 1)
        if name not in state["controls"]:
            sys.stderr.write("Control %s not found\n" % name)
            sys.exit(1)
        spec = state["controls"][name]
        if os.environ.get("FAKE_V4L2_FAIL_CTRL") == name:
            sys.stderr.write("simulated v4l2 failure\n")
            sys.exit(1)
        try:
            num = int(value)
        except ValueError:
            sys.stderr.write("bad value\n")
            sys.exit(1)
        if num < spec[0] or num > spec[1]:
            sys.stderr.write("value out of range\n")
            sys.exit(1)
        spec[4] = num
        save()
        sys.exit(0)
    if arg.startswith("--set-fmt-video="):
        if os.environ.get("FAKE_V4L2_FAIL_FMT"):
            sys.stderr.write("VIDIOC_S_FMT: failed: Device or resource busy\n")
            sys.exit(1)
        spec = arg.split("=", 1)[1]
        parts = dict(p.split("=", 1) for p in spec.split(","))
        state["format"] = [int(parts["width"]), int(parts["height"])]
        save()
        sys.exit(0)

if args:
    sys.stderr.write("unsupported fake v4l2-ctl args: %r\n" % (args,))
    sys.exit(1)
'''

INITIAL_CONTROLS = {
    "brightness": [0, 100, 1, 50, 50],
    "contrast": [0, 100, 1, 50, 50],
    "saturation": [0, 100, 1, 50, 50],
    "sharpness": [0, 100, 1, 50, 50],
    "white_balance_temperature": [2300, 6500, 1, 4500, 4500],
    "white_balance_temperature_auto": [0, 1, 1, 1, 1],
    "focus_absolute": [300, 650, 1, 300, 300],
    "focus_auto": [0, 1, 1, 1, 1],
    "zoom_absolute": [100, 400, 1, 100, 100],
    "tilt_absolute": [-36000, 36000, 3600, 0, 0],
    "pan_absolute": [-36000, 36000, 3600, 0, 0],
    "power_line_frequency": [0, 3, 1, 0, 0],
    "horizontal_flip": [0, 1, 1, 0, 0],
}


class CtlTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = self.tmp.name
        self.bin_dir = os.path.join(self.dir, "bin")
        os.makedirs(self.bin_dir)
        self.fake = os.path.join(self.bin_dir, "v4l2-ctl")
        with open(self.fake, "w", encoding="utf-8") as fh:
            fh.write(FAKE_V4L2.replace("{python}", sys.executable))
        os.chmod(self.fake, 0o755)
        self.device = os.path.join(self.dir, "video0")
        open(self.device, "w").close()
        self.state_file = os.path.join(self.dir, "state")
        self.fake_state = os.path.join(self.dir, "fake_state.json")
        self.log = os.path.join(self.dir, "v4l2.log")
        self.write_device({"controls": json.loads(json.dumps(INITIAL_CONTROLS)), "format": [1920, 1080]})
        self.env = dict(os.environ)
        self.env["PATH"] = self.bin_dir + os.pathsep + self.env.get("PATH", "")
        self.env["CAMERA_CONTROLS_STATE"] = self.state_file
        self.env["CAMERA_CONTROLS_DEVICE"] = self.device
        self.env["FAKE_V4L2_STATE"] = self.fake_state
        self.env["FAKE_V4L2_LOG"] = self.log

    def tearDown(self):
        self.tmp.cleanup()

    def write_device(self, data):
        with open(self.fake_state, "w", encoding="utf-8") as fh:
            json.dump(data, fh)

    def read_device(self):
        with open(self.fake_state, "r", encoding="utf-8") as fh:
            return json.load(fh)

    def log_lines(self):
        if not os.path.exists(self.log):
            return []
        with open(self.log, "r", encoding="utf-8") as fh:
            return [line.strip() for line in fh if line.strip()]

    def clear_log(self):
        if os.path.exists(self.log):
            os.remove(self.log)

    def run_ctl(self, *args, env=None, expect=0):
        proc = subprocess.run(
            [sys.executable, CTL] + list(args),
            env=env or self.env,
            capture_output=True,
            text=True,
            timeout=10,
        )
        if expect is not None:
            self.assertEqual(proc.returncode, expect, "stderr=%r stdout=%r" % (proc.stderr, proc.stdout))
        return proc

    def status(self):
        out = self.run_ctl("status").stdout
        data = json.loads(out)
        self.assertTrue(data["ok"])
        return data

    def set(self, *args):
        out = self.run_ctl("set", *args).stdout
        data = json.loads(out)
        self.assertTrue(data["ok"])
        return data

    # ------------------------------------------------------------------ tests

    def test_status_reports_device_and_state(self):
        data = self.status()
        self.assertTrue(data["connected"])
        self.assertEqual(data["device"], self.device)
        self.assertEqual(data["state"]["resolution"], "1080P")
        self.assertEqual(data["state"]["hdr"], False)
        self.assertEqual(data["state"]["brightness"], 50)
        self.assertEqual(data["ranges"]["zoom"]["max"], 400)
        self.assertEqual(data["ranges"]["white_balance"]["min"], 2300)
        self.assertEqual(data["stored_only"], ["hdr", "fov", "pickup_mode"])

    def test_set_brightness_applies_and_saves(self):
        self.clear_log()
        data = self.set("brightness", "70")
        self.assertEqual(data["state"]["brightness"], 70)
        self.assertTrue(any("brightness=70" in line for line in self.log_lines()))
        with open(self.state_file, "r", encoding="utf-8") as fh:
            self.assertIn("brightness=70\n", fh.read())
        self.assertEqual(self.read_device()["controls"]["brightness"][4], 70)

    def test_white_balance_auto_manual_rules(self):
        self.clear_log()
        data = self.set("white_balance_mode", "manual")
        self.assertEqual(data["state"]["white_balance_mode"], "manual")
        lines = self.log_lines()
        ctrl_lines = [l for l in lines if "--set-ctrl" in l]
        self.assertTrue(any("white_balance_temperature_auto=0" in l for l in ctrl_lines))
        self.assertTrue(any("white_balance_temperature=4500" in l for l in ctrl_lines))
        self.assertLess(
            next(i for i, l in enumerate(ctrl_lines) if "auto=0" in l),
            next(i for i, l in enumerate(ctrl_lines) if "temperature=4500" in l),
        )

        self.clear_log()
        data = self.set("white_balance_k", "5200")
        self.assertEqual(data["state"]["white_balance_k"], 5200)
        self.assertTrue(any("white_balance_temperature=5200" in l for l in self.log_lines()))

        self.clear_log()
        data = self.set("white_balance_mode", "auto")
        self.assertEqual(data["state"]["white_balance_mode"], "auto")
        ctrl_lines = [l for l in self.log_lines() if "--set-ctrl" in l]
        self.assertTrue(any("white_balance_temperature_auto=1" in l for l in ctrl_lines))
        self.assertFalse(any("white_balance_temperature=" in l for l in ctrl_lines))

        self.clear_log()
        data = self.set("white-balance", "manual", "5000")
        self.assertEqual(data["state"]["white_balance_mode"], "manual")
        self.assertEqual(data["state"]["white_balance_k"], 5000)
        self.clear_log()
        data = self.set("white-balance", "auto")
        self.assertEqual(data["state"]["white_balance_mode"], "auto")

    def test_focus_auto_manual_rules(self):
        self.clear_log()
        data = self.set("focus_mode", "manual")
        self.assertEqual(data["state"]["focus_mode"], "manual")
        ctrl_lines = [l for l in self.log_lines() if "--set-ctrl" in l]
        self.assertTrue(any("focus_auto=0" in l for l in ctrl_lines))
        self.assertTrue(any("focus_absolute=300" in l for l in ctrl_lines))
        self.assertLess(
            next(i for i, l in enumerate(ctrl_lines) if "focus_auto=0" in l),
            next(i for i, l in enumerate(ctrl_lines) if "focus_absolute=300" in l),
        )

        self.clear_log()
        data = self.set("focus", "420")
        self.assertEqual(data["state"]["focus"], 420)
        self.assertTrue(any("focus_absolute=420" in l for l in self.log_lines()))

        self.clear_log()
        data = self.set("focus_mode", "auto")
        self.assertEqual(data["state"]["focus_mode"], "auto")
        ctrl_lines = [l for l in self.log_lines() if "--set-ctrl" in l]
        self.assertTrue(any("focus_auto=1" in l for l in ctrl_lines))
        self.assertFalse(any("focus_absolute=" in l for l in ctrl_lines))

        data = self.set("focus", "manual", "500")
        self.assertEqual(data["state"]["focus_mode"], "manual")
        self.assertEqual(data["state"]["focus"], 500)

    def test_vendor_controls_are_stored_only(self):
        self.clear_log()
        data = self.set("hdr", "on")
        self.assertTrue(data["state"]["hdr"])
        data = self.set("fov", "65")
        self.assertEqual(data["state"]["fov"], 65)
        data = self.set("pickup", "90")
        self.assertEqual(data["state"]["pickup_mode"], 90)
        self.assertEqual(data["notes"], [])
        self.assertFalse(any("--set-ctrl" in line or "--set-fmt" in line for line in self.log_lines()))
        self.clear_log()
        data = self.status()
        self.assertTrue(data["state"]["hdr"])
        self.assertEqual(data["state"]["fov"], 65)
        self.assertEqual(data["state"]["pickup_mode"], 90)

    def test_anti_flicker_mapping_and_hz_persistence(self):
        self.clear_log()
        data = self.set("anti-flicker", "50")
        self.assertEqual(data["state"]["anti_flicker"], 50)
        self.assertEqual(data["state"]["anti_flicker_hz"], 50)
        self.assertTrue(any("power_line_frequency=1" in l for l in self.log_lines()))
        self.clear_log()
        data = self.set("anti-flicker", "off")
        self.assertEqual(data["state"]["anti_flicker"], 0)
        self.assertEqual(data["state"]["anti_flicker_hz"], 50)
        self.assertTrue(any("power_line_frequency=0" in l for l in self.log_lines()))
        # Enabling again returns to the remembered 50 Hz.
        self.clear_log()
        data = self.set("anti-flicker", "50")
        self.assertEqual(data["state"]["anti_flicker_hz"], 50)
        data = self.set("anti-flicker", "60")
        self.assertEqual(data["state"]["anti_flicker"], 60)
        self.assertEqual(data["state"]["anti_flicker_hz"], 60)
        self.assertTrue(any("power_line_frequency=2" in l for l in self.log_lines()))

        # A device that reports 50 Hz on startup updates the remembered ref.
        self.set("anti-flicker", "off")
        state = self.read_device()
        state["controls"]["power_line_frequency"][4] = 1
        self.write_device(state)
        data = self.status()
        self.assertEqual(data["state"]["anti_flicker"], 50)
        self.assertEqual(data["state"]["anti_flicker_hz"], 50)
        with open(self.state_file, "r", encoding="utf-8") as fh:
            self.assertIn("anti_flicker_hz=50\n", fh.read())

    def test_resolution_sets_v4l2_format(self):
        self.clear_log()
        data = self.set("resolution", "2k")
        self.assertEqual(data["state"]["resolution"], "2K")
        self.assertTrue(any("--set-fmt-video=width=2560,height=1440,pixelformat=MJPG" in l for l in self.log_lines()))
        self.assertEqual(self.read_device()["format"], [2560, 1440])
        self.clear_log()
        state = self.read_device()
        state["format"] = [640, 360]
        self.write_device(state)
        data = self.status()
        self.assertEqual(data["state"]["resolution"], "360P")
        self.assertFalse(any("--set-" in line for line in self.log_lines()))

    def test_zoom_tilt_pan_and_dpad_steps(self):
        self.clear_log()
        data = self.set("zoom", "2x")
        self.assertEqual(data["state"]["zoom"], 200)
        self.assertTrue(any("zoom_absolute=200" in l for l in self.log_lines()))
        self.clear_log()
        data = self.set("tilt", "3600")
        data = self.set("pan", "-3600")
        self.assertEqual(data["state"]["tilt"], 3600)
        self.assertEqual(data["state"]["pan"], -3600)
        lines = self.log_lines()
        self.assertTrue(any("tilt_absolute=3600" in l for l in lines))
        self.assertTrue(any("pan_absolute=-3600" in l for l in lines))
        err = self.run_ctl("set", "tilt", "40000", expect=2)
        self.assertIn("tilt must be", err.stderr)

    def test_reset_frame_scope(self):
        self.set("zoom", "250")
        self.set("tilt", "7200")
        self.set("pan", "-3600")
        self.set("fov", "65")
        self.clear_log()
        out = self.run_ctl("reset", "frame").stdout
        data = json.loads(out)
        self.assertEqual(data["state"]["zoom"], 100)
        self.assertEqual(data["state"]["tilt"], 0)
        self.assertEqual(data["state"]["pan"], 0)
        self.assertEqual(data["state"]["fov"], 95)
        lines = self.log_lines()
        self.assertTrue(any("zoom_absolute=100" in l for l in lines))
        self.assertTrue(any("tilt_absolute=0" in l for l in lines))
        self.assertTrue(any("pan_absolute=0" in l for l in lines))

    def test_reset_image_scope_order_and_hdr_unchanged(self):
        self.set("brightness", "80")
        self.set("sharpness", "90")
        self.set("hdr", "on")
        self.set("white-balance", "manual", "5000")
        self.set("focus", "manual", "500")
        self.set("horizontal_flip", "on")
        self.clear_log()
        out = self.run_ctl("reset", "image").stdout
        data = json.loads(out)
        st = data["state"]
        self.assertEqual(st["brightness"], 50)
        self.assertEqual(st["sharpness"], 50)
        self.assertEqual(st["saturation"], 50)
        self.assertEqual(st["contrast"], 50)
        self.assertEqual(st["white_balance_mode"], "auto")
        self.assertEqual(st["white_balance_k"], 4500)
        self.assertEqual(st["focus_mode"], "auto")
        self.assertEqual(st["focus"], 300)
        self.assertFalse(st["horizontal_flip"])
        self.assertTrue(st["hdr"])
        ctrl_lines = [l for l in self.log_lines() if "--set-ctrl" in l]
        expected = [
            "brightness=50",
            "sharpness=50",
            "saturation=50",
            "contrast=50",
            "white_balance_temperature_auto=1",
            "focus_auto=1",
            "horizontal_flip=0",
        ]
        self.assertEqual(len(ctrl_lines), len(expected), ctrl_lines)
        for line, needle in zip(ctrl_lines, expected):
            self.assertIn("--set-ctrl=" + needle, line)

    def test_reset_all_scope(self):
        self.set("resolution", "2K")
        self.set("brightness", "80")
        self.set("hdr", "on")
        self.set("white-balance", "manual", "5000")
        self.set("focus", "manual", "500")
        self.set("horizontal_flip", "on")
        self.set("zoom", "300")
        self.set("tilt", "3600")
        self.set("anti-flicker", "50")
        self.set("fov", "65")
        self.set("pickup", "90")
        self.clear_log()
        out = self.run_ctl("reset").stdout
        data = json.loads(out)
        st = data["state"]
        self.assertEqual(st["resolution"], "1080P")
        self.assertEqual(st["brightness"], 50)
        self.assertFalse(st["hdr"])
        self.assertEqual(st["white_balance_mode"], "auto")
        self.assertEqual(st["focus_mode"], "auto")
        self.assertFalse(st["horizontal_flip"])
        self.assertEqual(st["zoom"], 100)
        self.assertEqual(st["tilt"], 0)
        self.assertEqual(st["pan"], 0)
        self.assertEqual(st["anti_flicker"], 0)
        self.assertEqual(st["fov"], 95)
        self.assertEqual(st["pickup_mode"], 0)
        self.assertEqual(st["anti_flicker_hz"], 60)
        lines = self.log_lines()
        self.assertTrue(any("--set-fmt-video=width=1920,height=1080" in l for l in lines))
        self.assertTrue(any("power_line_frequency=0" in l for l in lines))
        self.assertTrue(any("zoom_absolute=100" in l for l in lines))
        self.assertTrue(any("horizontal_flip=0" in l for l in lines))

    def test_disconnected_saves_only_and_reports(self):
        missing = os.path.join(self.dir, "missing-video")
        env = dict(self.env)
        env["CAMERA_CONTROLS_DEVICE"] = missing
        self.clear_log()
        proc = self.run_ctl("status", env=env)
        data = json.loads(proc.stdout)
        self.assertFalse(data["connected"])
        self.assertEqual(data["state"]["brightness"], 50)
        proc = self.run_ctl("set", "brightness", "70", env=env)
        data = json.loads(proc.stdout)
        self.assertFalse(data["connected"])
        self.assertEqual(data["state"]["brightness"], 70)
        self.assertEqual(self.log_lines(), [])

    def test_missing_v4l2_ctl_reports_error(self):
        env = dict(self.env)
        env["PATH"] = "/usr/bin:/bin"
        proc = self.run_ctl("status", env=env)
        data = json.loads(proc.stdout)
        self.assertFalse(data["connected"])
        self.assertIn("v4l2-ctl not found", data["error"])

    def test_invalid_values_exit_2(self):
        for args in (
            ("resolution", "8K"),
            ("fov", "80"),
            ("brightness", "101"),
            ("zoom", "5x"),
            ("white_balance_k", "2000"),
            ("focus", "100"),
            ("pickup", "180"),
        ):
            proc = self.run_ctl("set", *args, expect=2)
            self.assertTrue(proc.stderr.strip())

    def test_reset_image_restores_slider_defaults_while_auto(self):
        self.set("white-balance", "manual", "5000")
        self.set("focus", "manual", "500")
        self.assertTrue(self.status()["state"]["white_balance_mode"] == "manual")
        out = self.run_ctl("reset", "image").stdout
        st = json.loads(out)["state"]
        self.assertEqual(st["white_balance_mode"], "auto")
        self.assertEqual(st["white_balance_k"], 4500)
        self.assertEqual(st["focus_mode"], "auto")
        self.assertEqual(st["focus"], 300)
        # A later status must not pull the stale device manual values back.
        st = self.status()["state"]
        self.assertEqual(st["white_balance_k"], 4500)
        self.assertEqual(st["focus"], 300)
        # Switching to manual after the reset applies the default.
        self.clear_log()
        st = self.set("white_balance_mode", "manual")["state"]
        self.assertTrue(any("white_balance_temperature=4500" in l for l in self.log_lines()))
        self.assertEqual(st["white_balance_k"], 4500)

    def test_horizontal_flip_applies_when_control_present(self):
        self.clear_log()
        data = self.set("horizontal-flip", "on")
        self.assertTrue(data["state"]["horizontal_flip"])
        self.assertTrue(any("horizontal_flip=1" in l for l in self.log_lines()))
        self.assertNotIn("horizontal_flip", data["stored_only"])
        self.clear_log()
        data = self.set("horizontal_flip", "off")
        self.assertFalse(data["state"]["horizontal_flip"])
        self.assertTrue(any("horizontal_flip=0" in l for l in self.log_lines()))

    def test_missing_controls_are_reported_as_stored_only(self):
        state = self.read_device()
        del state["controls"]["horizontal_flip"]
        del state["controls"]["power_line_frequency"]
        del state["controls"]["brightness"]
        self.write_device(state)
        data = self.status()
        self.assertIn("horizontal_flip", data["stored_only"])
        self.assertIn("anti_flicker", data["stored_only"])
        self.assertIn("brightness", data["stored_only"])
        self.clear_log()
        data = self.set("horizontal_flip", "on")
        self.assertTrue(data["state"]["horizontal_flip"])
        self.assertIn("horizontal_flip", data["stored_only"])
        self.assertFalse(any("--set-ctrl" in l for l in self.log_lines()))

    def test_zoom_decimal_and_range(self):
        data = self.set("zoom", "2.5x")
        self.assertEqual(data["state"]["zoom"], 250)
        data = self.set("zoom", "100")
        self.assertEqual(data["state"]["zoom"], 100)
        self.run_ctl("set", "zoom", "4.1x", expect=2)

    def test_reset_frame_leaves_other_settings_alone(self):
        self.set("brightness", "77")
        self.set("hdr", "on")
        self.set("anti-flicker", "50")
        self.set("fov", "65")
        self.set("zoom", "250")
        self.set("tilt", "7200")
        out = self.run_ctl("reset", "frame").stdout
        st = json.loads(out)["state"]
        self.assertEqual(st["zoom"], 100)
        self.assertEqual(st["tilt"], 0)
        self.assertEqual(st["pan"], 0)
        self.assertEqual(st["fov"], 95)
        self.assertEqual(st["brightness"], 77)
        self.assertTrue(st["hdr"])
        self.assertEqual(st["anti_flicker"], 50)

    def test_cli_list_get_help_and_unknown(self):
        self.set("brightness", "70")
        listing = self.run_ctl("list").stdout
        self.assertIn("brightness: 70", listing)
        self.assertEqual(self.run_ctl("get", "brightness").stdout.strip(), "70")
        self.assertIn("Usage: camera-ctl", self.run_ctl("help").stdout)
        self.run_ctl("get", "nope", expect=2)
        self.run_ctl("bogus", expect=2)
        self.run_ctl("set", "bogus", "1", expect=2)

    def test_notes_report_v4l2_set_failure(self):
        env = dict(self.env)
        env["FAKE_V4L2_FAIL_CTRL"] = "brightness"
        out = self.run_ctl("set", "brightness", "70", env=env).stdout
        data = json.loads(out)
        self.assertTrue(data["notes"])
        self.assertIn("brightness", data["notes"][0])
        self.assertEqual(data["state"]["brightness"], 50)

    def test_disconnected_reset_saves_without_v4l2(self):
        env = dict(self.env)
        env["CAMERA_CONTROLS_DEVICE"] = os.path.join(self.dir, "missing-video")
        self.set("brightness", "70")
        self.clear_log()
        proc = self.run_ctl("reset", "image", env=env)
        data = json.loads(proc.stdout)
        self.assertFalse(data["connected"])
        self.assertEqual(data["state"]["brightness"], 50)
        self.assertEqual(self.log_lines(), [])

    def test_legacy_state_path_is_read_then_new_path_saved(self):
        home = os.path.join(self.dir, "home")
        os.makedirs(os.path.join(home, ".config", "ankerwork-toolbar"))
        with open(os.path.join(home, ".config", "ankerwork-toolbar", "state"), "w", encoding="utf-8") as fh:
            fh.write("brightness=66\nhdr=on\n")
        env = dict(self.env)
        env["HOME"] = home
        env.pop("CAMERA_CONTROLS_STATE", None)
        env["CAMERA_CONTROLS_DEVICE"] = os.path.join(self.dir, "missing-video")
        proc = self.run_ctl("status", env=env)
        data = json.loads(proc.stdout)
        self.assertEqual(data["state"]["brightness"], 66)
        self.assertTrue(data["state"]["hdr"])
        self.run_ctl("set", "brightness", "70", env=env)
        new_state = os.path.join(home, ".config", "omarchy-camera-controls", "state")
        self.assertTrue(os.path.isfile(new_state))
        with open(new_state, "r", encoding="utf-8") as fh:
            self.assertIn("brightness=70\n", fh.read())

    def test_white_balance_automatic_control_name(self):
        state = self.read_device()
        state["controls"]["white_balance_automatic"] = state["controls"].pop("white_balance_temperature_auto")
        self.write_device(state)
        self.clear_log()
        data = self.set("white_balance_mode", "manual")
        self.assertEqual(data["state"]["white_balance_mode"], "manual")
        lines = [l for l in self.log_lines() if "--set-ctrl" in l]
        self.assertTrue(any("white_balance_automatic=0" in l for l in lines))
        self.assertTrue(any("white_balance_temperature=4500" in l for l in lines))
        self.clear_log()
        data = self.set("white_balance_mode", "auto")
        self.assertEqual(data["state"]["white_balance_mode"], "auto")
        lines = [l for l in self.log_lines() if "--set-ctrl" in l]
        self.assertTrue(any("white_balance_automatic=1" in l for l in lines))
        self.assertFalse(any("white_balance_temperature=" in l for l in lines))
        self.assertNotIn("white_balance", data["stored_only"])

    def test_resolution_busy_keeps_old_value_and_explains(self):
        env = dict(self.env)
        env["FAKE_V4L2_FAIL_FMT"] = "1"
        out = self.run_ctl("set", "resolution", "2K", env=env).stdout
        data = json.loads(out)
        self.assertEqual(data["state"]["resolution"], "1080P")
        self.assertTrue(any("close the video viewer" in n for n in data["notes"]))
        self.assertEqual(self.read_device()["format"], [1920, 1080])
        with open(self.state_file, "r", encoding="utf-8") as fh:
            self.assertIn("resolution=1080P\n", fh.read())

    def test_save_is_atomic_and_replaces_state_symlink(self):
        victim = os.path.join(self.dir, "victim.txt")
        with open(victim, "w", encoding="utf-8") as fh:
            fh.write("do not touch\n")
        os.symlink(victim, self.state_file)
        data = self.set("brightness", "70")
        self.assertEqual(data["state"]["brightness"], 70)
        with open(victim, "r", encoding="utf-8") as fh:
            self.assertEqual(fh.read(), "do not touch\n")
        self.assertFalse(os.path.islink(self.state_file))
        with open(self.state_file, "r", encoding="utf-8") as fh:
            self.assertIn("brightness=70\n", fh.read())
        leftovers = [n for n in os.listdir(self.dir) if n.startswith(".state-")]
        self.assertEqual(leftovers, [])

    def test_existing_state_file_is_compatible(self):
        with open(self.state_file, "w", encoding="utf-8") as fh:
            fh.write("hdr=on\nfov=78\npickup_mode=90\nfocus_mode=manual\nfocus=500\n")
        self.assertEqual(self.run_ctl("get", "hdr").stdout.strip(), "on")
        data = self.status()
        self.assertTrue(data["state"]["hdr"])
        self.assertEqual(data["state"]["fov"], 78)
        self.assertEqual(data["state"]["pickup_mode"], 90)


if __name__ == "__main__":
    unittest.main()
