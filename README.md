# Camera Controls — Omarchy / Nixarchy camera settings plugin

An unofficial Omarchy/Nixarchy Quickshell bar-widget plugin for controlling
supported UVC cameras from the top bar. It started as a rebuild of the
AnkerWork PowerConf C200 (A3369) settings panel and is structured to add other
camera profiles later.

It is not affiliated with or endorsed by Anker.

The bar icon opens a three-tab panel:

- **Video** — Resolution (360P / 720P / 1080P / 2K), Field of view (65° / 78° /
  95°), Frame & Zoom (directional pad, Zoom 1x–4x, Tilt, Pan, reset), and
  Anti-Flicker (off / 50 Hz / 60 Hz).
- **Image** — Brightness, Sharpness, Saturation, Contrast Ratio, Optimize
  Brightness (HDR), Auto White Balance + 2300–6500 K slider, Auto Focus +
  manual focus slider, Horizontal Flip, and Reset image settings (leaves HDR
  unchanged).
- **Sound** — Pick-Up Mode 360° / 90°.
- **Reset all settings** in the footer / hero button.

Keyboard controls: `j`/`k` move the cursor, `h`/`l` adjust, `Enter`/`Space`
toggle, `r` refreshes, `v`/`i`/`s` (or `1`/`2`/`3`) switch tabs, `Esc` closes.

## Files

| File | Purpose |
|---|---|
| `manifest.json` | Omarchy plugin manifest (`kind: bar-widget`, id `io.github.thedave94.camera-controls`) |
| `Panel.qml` | Bar icon, panel UI, tabs, keyboard cursor |
| `Store.js` | Shared state across monitors and serialised command queue |
| `bin/camera-ctl` | Device controller (Python 3, stdlib only) |
| `bin/verify.sh` | Local test + manifest verification entrypoint |
| `tests/` | Controller, Store.js and static QML/manifest tests |

## Requirements

- Omarchy or Nixarchy desktop (Quickshell shell plugin API).
- `python3` on the session `PATH` (provided by both Omarchy and Nixarchy).
- `v4l2-ctl` from **v4l-utils** on the session `PATH`:
  - Omarchy / Arch: `sudo pacman -S v4l-utils`
  - Nixarchy / NixOS: add `pkgs.v4l-utils` to `environment.systemPackages`, or
    install per-user without a rebuild with `nix profile add nixpkgs#v4l-utils`.
- Node.js is only needed for the optional Store.js test in `bin/verify.sh`.

The plugin runs no daemon; it invokes `bin/camera-ctl` at shell startup, when
the panel opens, and when a control changes.

## Install

### Omarchy / Nixarchy plugin system

Copy this repository folder into
`~/.config/omarchy/plugins/io.github.thedave94.camera-controls`, or install it
from GitHub:

```bash
omarchy plugin add https://github.com/TheDave94/omarchy-camera-controls.git --enable
```

If it is already in the plugins directory:

```bash
omarchy plugin enable io.github.thedave94.camera-controls
omarchy-restart-shell
```

Validate an edited checkout:

```bash
omarchy plugin validate .
```

### Nixarchy (declarative pin)

```nix
programs.nixarchy.plugins.camera-controls.src = ./omarchy-camera-controls;
```

For a pinned checkout, point `src` at a flake input or a `pkgs.fetchgit`
pinned to a commit of `https://github.com/TheDave94/omarchy-camera-controls.git`.

Then enable it once in **Setup → Plugins** or:

```bash
omarchy plugin enable io.github.thedave94.camera-controls
```

Add `pkgs.v4l-utils` to `environment.systemPackages` if `v4l2-ctl` is absent.

## How Linux device control maps

`bin/camera-ctl` uses standard V4L2 controls through `v4l2-ctl` and stores
state in `~/.config/omarchy-camera-controls/state`. If that file does not exist
yet, a legacy `~/.config/ankerwork-toolbar/state` from the original Rust tool
is read so settings carry over.

| Panel control | Backend on Linux |
|---|---|
| Brightness / Sharpness / Saturation / Contrast Ratio | `brightness`, `sharpness`, `saturation`, `contrast` |
| Auto White Balance + temperature | `white_balance_automatic` (or `white_balance_temperature_auto`), `white_balance_temperature` |
| Auto Focus + focus | `focus_auto`, `focus_absolute` |
| Anti-Flicker off / 50 / 60 Hz | `power_line_frequency` 0 / 1 / 2 (off keeps the last frequency, default 60) |
| Resolution | `--set-fmt-video=width=…,height=…` and `--get-fmt-video`; the video viewer must be closed while changing format (V4L2 returns EBUSY while streaming) |
| Zoom / Tilt / Pan | `zoom_absolute`, `tilt_absolute`, `pan_absolute` |
| Horizontal Flip | standard `horizontal_flip` if exposed, else UVC extension unit 6 selector `0x11` |
| Optimize Brightness (HDR), Field of view, Pick-Up Mode | UVC extension unit 6 selectors `0x13` / `0x10` via `UVCIOC_CTRL_QUERY` on the video node; stored in state when unavailable |

Source of truth: Forgejo (`git.flamingistan.com/David/omarchy-camera-controls`); public mirror on GitHub.

The device is auto-detected from `/sys/class/video4linux/*/name` (Anker /
PowerConf / C200 / A3369). Set `CAMERA_CONTROLS_DEVICE=/dev/videoN` to choose
one explicitly, or `CAMERA_CONTROLS_STATE=/path/state` for another state file.
Legacy `ANKERWORK_DEVICE` / `ANKERWORK_STATE` names are also read.

Reset rules follow the original AnkerWork settings panel:

- Image reset: brightness → sharpness → saturation → contrast to defaults,
  auto WB and auto focus on, horizontal flip off, HDR untouched.
- Angle & Frame reset: tilt 0°, pan 0°, zoom 1x, field of view 95°.
- Reset all: defaults (1080P, 95°, anti-flicker off with 60 Hz remembered, HDR
  off, 360° pickup, 50/50/50/50 picture, auto WB/focus, flip off, 1x zoom, 0°
  tilt/pan).

When no camera is attached the panel shows saved settings read-only and
explains how to reconnect.

## CLI

```bash
bin/camera-ctl status          # JSON snapshot
bin/camera-ctl set brightness 70
bin/camera-ctl set white-balance auto
bin/camera-ctl set white-balance manual 5000
bin/camera-ctl set focus manual 420
bin/camera-ctl set resolution 2K
bin/camera-ctl set zoom 2x
bin/camera-ctl set fov 78
bin/camera-ctl set anti-flicker 50
bin/camera-ctl reset image
bin/camera-ctl reset frame
bin/camera-ctl reset
```

## Removal

```bash
omarchy plugin disable io.github.thedave94.camera-controls
omarchy plugin remove io.github.thedave94.camera-controls
```

## License

MIT — see [LICENSE](LICENSE). This is an unofficial community plugin and is
not affiliated with or endorsed by Anker.

## Tests

```bash
sh bin/verify.sh
omarchy plugin validate .
```
