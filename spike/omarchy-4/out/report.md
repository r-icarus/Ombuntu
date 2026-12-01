# Omarchy 4.5 on Ubuntu 26.04 — Phase 0 spike (go/no-go)

Generated 2026-12-01T22:14:38Z in a rootless podman container (ubuntu:26.04): Hyprland nested on a mutter 50 headless host compositor, rendering on the host's DRM render node (device passthrough, no KMS). Host untouched.

| | Check | Detail |
|---|---|---|
| ℹ️ | OS | Ubuntu 26.04.1 LTS |
| ℹ️ | Hyprland package | 0.57.2-1ppa2~1resolute1 |
| ℹ️ | Qt (QML engine) | 6.10.2+dfsg-3 |
| ℹ️ | Quickshell package | quickshell=0.3.2ppa1 |
| ℹ️ | Host compositor (nesting only) | mutter 50.1-0ubuntu2.5 |
| ℹ️ | Omarchy | v4.5.0 (97e664b), 138 QML files |
| ℹ️ | Shell QML syntax diagnostics under this Qt (before patch) | 5 lines: 2 fatal, 1 qmllint hangs (unverified by linter), see qml-syntax-errors-before.txt |
| ℹ️ |   ↳ Ui/PopupCard.qml:97:9: id declarations are only allowed in objects |  |
| ℹ️ |   ↳ plugins/background/Background.qml:393:13: Expected token `identifier' |  |
| ℹ️ |   ↳ plugins/bar/Bar.qml:1878:13: id declarations are only allowed in objects |  |
| ℹ️ |   ↳ services/BackgroundIntro.qml:307:15: Expected token `identifier' |  |
| ℹ️ |   ↳ timeout: ./plugins/panels/network/Panel.qml |  |
| ℹ️ | Reserved-word identifiers patched (spike-only, in-container) | 2 files (BackgroundIntro.qml:307-308, Background.qml:393-396: native -> nativeSz) |
| ✅ | Shell QML parses under Ubuntu's Qt after patch | 0 fatal; 2 non-fatal qmllint syntax warnings; 1 files qmllint hangs on (checked by the runtime below) |
| ✅ | Host compositor for nesting (mutter headless) | socket wayland-0 |
| ✅ | Hyprland starts (nested) with Omarchy's `hyprland.lua` | sig 11cbc6c577b8 |
| ✅ | hyprctl version | v0.57.2 |
| ✅ | hyprctl configerrors | none |
| ✅ | Bindings from `default/hypr/bindings.lua` loaded | 246 binds |
| ℹ️ | Monitors | WAYLAND-1 1280x720  |
| ✅ | No Lua/config errors in compositor log |  |
| ℹ️ | XKB option `omarchy:shift_caps_compose` | NOT installed in this container (port must copy etc/xkb → /etc/xkb; xkbcommon logs 'Unrecognized RMLVO option') |
| ℹ️ | Hyprland Wayland socket for clients | wayland-1 |
| ℹ️ | omarchy-launch-shell (autostart) | did not leave a quickshell process (systemd-cat absent); starting quickshell directly |
| ✅ | Quickshell shell stays up (15s) | pid 2964 |
| ✅ | Shell reports `Configuration Loaded` |  |
| ✅ | No QML load/type errors in shell log |  |
| ✅ | No unexplained ERROR/FATAL lines in shell log | 2 total, all caused by missing container services (PipeWire, NetworkManager); 10 WARN lines |
| ℹ️ | Shell WARN summary | 2 scene: QML QQuickImage* at file:///home/spike/.local/share/omarchy/she;1 scene: QML FileView at file:///home/spike/.local/share/omarchy/shell/p;1 quickshell.service.upower: Could not connect to DBus. UPower service w;1 quickshell.service.powerprofiles: Could not connect to DBus. PowerProf;1 quickshell.service.polkit: failed to register listener on path "/org/o; |
| ✅ | `omarchy menu ping` over shell IPC | ok |
| ℹ️ | Surfaces Hyprland sees | layer surfaces (bar/background/launcher/notifications): 1 omarchy-background 1 omarchy-bar 1 omarchy-dock 1 omarchy-notifications  | toplevels:  |
| ✅ | Screenshot of the nested session (bar + background render) | screenshot.png  |
| ℹ️ | Glyphs in the screenshot | icon glyphs render as tofu boxes here: Omarchy's icon fonts (ttf-jetbrains-mono-nerd-basic, ttf-ia-writer) are Omarchy-packaged and not installed in this container — port item |
| ℹ️ | Binaries referenced by compositor config/shell | 51 referenced; 32 package-provided binaries absent in this container + 0 omarchy-* scripts not shipped upstream (binaries-missing.txt) |
| ℹ️ | exec failures in logs | 1 distinct, see exec-not-found.txt |

## Verdict
13 passed, 0 failed. Raw logs: hyprland.log, hyprland-runtime.log, mutter.log, shell.log, hyprctl-*, qml-syntax-errors-*.txt, binaries-missing.txt, exec-not-found.txt.
