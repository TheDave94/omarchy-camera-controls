#!/usr/bin/env python3
"""Static checks for the Omarchy plugin files (no Quickshell required)."""

import json
import os
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PANEL = os.path.join(ROOT, "Panel.qml")
STORE = os.path.join(ROOT, "Store.js")
MANIFEST = os.path.join(ROOT, "manifest.json")
CTL = os.path.join(ROOT, "bin", "camera-ctl")


def strip_qml_literals(text):
    """Remove comments and string literals so bracket balance can be checked."""
    out = []
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if c == "/" and i + 1 < n and text[i + 1] == "/":
            j = text.find("\n", i)
            i = n if j < 0 else j
            continue
        if c == "/" and i + 1 < n and text[i + 1] == "*":
            j = text.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        if c in ("'", '"', "`"):
            quote = c
            i += 1
            while i < n:
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == quote:
                    i += 1
                    break
                i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


class StaticTest(unittest.TestCase):
    def test_manifest_contract(self):
        with open(MANIFEST, "r", encoding="utf-8") as fh:
            manifest = json.load(fh)
        self.assertEqual(manifest["schemaVersion"], 1)
        self.assertEqual(manifest["id"], "io.github.thedave94.camera-controls")
        self.assertIn("bar-widget", manifest["kinds"])
        self.assertEqual(manifest["entryPoints"]["barWidget"], "Panel.qml")
        self.assertTrue(os.path.isfile(os.path.join(ROOT, manifest["entryPoints"]["barWidget"])))
        self.assertEqual(manifest["barWidget"]["defaultSection"], "right")

    def test_qml_braces_balanced(self):
        for path in (PANEL, STORE):
            with open(path, "r", encoding="utf-8") as fh:
                code = strip_qml_literals(fh.read())
            stack = []
            pairs = {")": "(", "]": "[", "}": "{"}
            for c in code:
                if c in "([{":
                    stack.append(c)
                elif c in ")]}":
                    self.assertTrue(stack, "%s has unmatched %s" % (path, c))
                    self.assertEqual(stack.pop(), pairs[c], "%s mismatched %s" % (path, c))
            self.assertEqual(stack, [], "%s has unclosed brackets: %r" % (path, stack))

    def test_panel_has_required_controls(self):
        with open(PANEL, "r", encoding="utf-8") as fh:
            panel = fh.read()
        for needle in (
            'moduleName: "io.github.thedave94.camera-controls"',
            'ipcTarget: "io.github.thedave94.camera-controls"',
            "KeyboardPanel {",
            "PanelKeyCatcher {",
            "BarIconButton {",
            'rowKey: "resolution"',
            'rowKey: "fov"',
            'rowKey: "zoom"',
            'rowKey: "tilt"',
            'rowKey: "pan"',
            'rowKey: "antiflicker"',
            'rowKey: "brightness"',
            'rowKey: "sharpness"',
            'rowKey: "saturation"',
            'rowKey: "contrast"',
            'rowKey: "hdr"',
            'rowKey: "wb_auto"',
            'rowKey: "wb_k"',
            'rowKey: "focus_auto"',
            'rowKey: "focus"',
            'rowKey: "horizontal_flip"',
            'rowKey: "pickup"',
            '"Field of view"',
            '"Frame & Zoom"',
            '"Reset image settings"',
            '"Reset all settings"',
            "bin/camera-ctl",
        ):
            self.assertIn(needle, panel, "Panel.qml missing %r" % needle)

    def test_ctl_is_executable(self):
        self.assertTrue(os.access(CTL, os.X_OK), "bin/camera-ctl must be executable")
        with open(CTL, "r", encoding="utf-8") as fh:
            self.assertTrue(fh.readline().startswith("#!/usr/bin/env python3"))


if __name__ == "__main__":
    unittest.main()
