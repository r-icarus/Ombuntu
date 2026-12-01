# Porting Ombuntu to Omarchy 4.x ("Quattro")

Status: **Phase 0 (spike) done — GO**; Phase 1 not started. Branch `omarchy-4`. `main` stays on Omarchy
3.8.4 and remains the rollback target. Nothing here changes what `main` installs.

Decisions taken (Ricardo, 2026-12-01):

| Question | Decision |
|---|---|
| Where | Fork `r-icarus/Ombuntu`, branch `omarchy-4`; upstream remote `Ombuntu/Ombuntu` |
| Hyprland ≥ 0.55 on Ubuntu 26.04 | `ppa:cppiber/hyprland`, signing key fingerprint-pinned; amd64 only |
| Quickshell 0.3.x | sha256-pinned DankLinux pool `.deb`s, no apt repository added (pins shared with `r-icarus/omarchy-debian`) |
| First release scope | Minimal viable: compositor + shell + themes + terminal; everything else iterates |

## Why this is a re-port, not a pin bump

Measured on the two upstream trees (`v3.8.4` = `8fcc9d6`, `v4.5.0` = `97e664b`, 2026-11-04):

- Omarchy 4.0 replaced Waybar, Walker, Mako, SwayOSD, hyprlock, hypridle, swaybg and polkit-gnome
  with one Quickshell process (138 QML files, ~48k lines). Hyprland's config is now Lua
  (3,566 lines in `default/hypr/*.lua` + `config/hypr/*.lua`) and needs **Hyprland ≥ 0.55**;
  Ubuntu 26.04 ships 0.53.3.
- `install/patch-menu.py` fails against 4.5: `bin/omarchy-menu` is a thin wrapper over the
  `omarchy.menu` shell plugin. The menu is now JSONC (`shell/plugins/menu/`) merged with the user's
  `~/.config/omarchy/extensions/omarchy-menu.jsonc`; reusing an id overrides that row, and a
  `when:` guard hides it.
- `overlay/`: 107 files — 43 are Ombuntu's own, 18 target files no longer exist upstream, 42 changed,
  4 unchanged.
- 26 upstream `bin/` scripts are Arch-only (pacman/yay) and not overridden; 218 migration scripts;
  20 Omarchy-specific Arch packages that Ubuntu does not have (`owe`, `signed`, `usage`, `herdr`,
  `gliff`, `hype`, `omacalc/omacut/omawrite/omasnap`, `aether`, `asdcontrol`, `cliamp`, `ttfx`,
  `monologue`, `omarchy-nvim`, `omarchy-hyprland-titlebars`, `omarchy-power-profiles-daemon`,
  `tobi-try`, `disktree-bin`).

## Dependencies

| Component | Source | Pin |
|---|---|---|
| Hyprland 0.57.2 + aquamarine 0.16 + portal 1.5.0 + uwsm 0.26.4 | `ppa:cppiber/hyprland` for `resolute` | key fingerprint `A54D23B62FF3FCC76EFF71E8FDBAAA1CF0CCF48E`; apt version-pins at install time |
| Quickshell 0.3.2ppa1 + libcpptrace 1.0.4ppa8 | `ppa.launchpadcontent.net/avengemedia/danklinux/ubuntu/pool/main/` | sha256 `7d2d7ba6…78394` / `bfff5e0f…5086b` (amd64); arm64 pins exist but Hyprland has no arm64 build in the PPA |
| Qt 6.10 runtime + QML modules | Ubuntu archive (`qt6-wayland`, `qml6-module-qtquick-*`) | distro. **Caveat:** Qt 6.10's QML lexer still treats ES3 future-reserved words (`native`, `byte`, `int`, …) as keywords inside `.qml` files; Qt 6.11 restructured the grammar (`QmlIdentifier` accepts them — Arch runs 6.12). Omarchy 4.5 uses `var native` in two QML files, so the port needs a small hash-guarded rename patch (`install/patch-shell.py`) until Ubuntu ships Qt ≥ 6.11 |
| Omarchy | `omacom/omarchy` (was `basecamp/omarchy`) | tag `v4.5.0`, commit `97e664b…` (installer pins both, as today) |

The spike uses the GitHub tag tarball (sha256 `ec52106a…67fd76`) because a container build has no
git checkout; the installer keeps the clone-at-commit model.

## Phase 0 — spike (go/no-go): **GO** (2026-12-01)

`spike/omarchy-4/run.sh` builds a rootless-podman `ubuntu:26.04` image (Hyprland 0.57.2 from the
pinned PPA, Quickshell 0.3.2ppa1 from pinned `.deb`s, Omarchy v4.5.0 tarball) and runs, as uid 1000,
Hyprland nested on a **mutter 50 headless host** with the host's DRM render node passed through
(`--device /dev/dri`, no KMS), then the Quickshell shell against it. The host is not modified.
Re-run: `./run.sh` (about 3 minutes). Evidence: `spike/omarchy-4/out/report.md` + `screenshot.png`.

| Check | Result |
|---|---|
| Hyprland 0.57.2 with Omarchy's `hyprland.lua` | starts nested; 246 binds; `hyprctl configerrors` empty; no Lua errors |
| Quickshell 0.3.2 with Omarchy's shell | `Configuration Loaded`; layer surfaces `omarchy-bar`, `omarchy-background`, `omarchy-dock`, `omarchy-notifications` mapped; `omarchy menu ping` → `ok`; no ERROR lines beyond missing container services |
| Screenshot | bar (workspaces 1–5, clock) and onboarding cards render; icon glyphs are tofu boxes (fonts not installed, see 3) |

Findings that shape Phase 1:

1. **Qt 6.10 vs the shell's QML.** `shell/services/BackgroundIntro.qml:307-308` and
   `shell/plugins/background/Background.qml:393-396` use `var native`. Qt 6.10's lexer treats ES3
   future-reserved words as keywords inside `.qml` files (`Expected token 'identifier'` is fatal);
   Qt 6.11+ accepts them, which is why upstream works on Arch. The port ships a hash-guarded rename
   patch (`install/patch-shell.py`, `native` → `nativeSz`). Regression check: `qmllint --bare`
   (`--no-qmldir` hides syntax diagnostics; plain mode hangs on `plugins/panels/network/Panel.qml`;
   `id:` inside a grouped property such as `anchor { id: … }` is a non-fatal warning the engine accepts).
2. **XKB rules.** `default/hypr/input.lua` sets `kb_options = "omarchy:shift_caps_compose"`. The option
   lives in `etc/xkb/rules/evdev` (`! include %S/evdev` plus one line) and `etc/xkb/symbols/omarchy`,
   installed to `/etc/xkb`, which libxkbcommon searches before the system rules — distro-independent.
   Without it xkbcommon logs `Unrecognized RMLVO option` and Caps/Compose is lost.
3. **Fonts.** Bar and status icons are Nerd Font glyphs; `ttf-jetbrains-mono-nerd-basic` and
   `ttf-ia-writer` are Omarchy-built Arch packages. Ubuntu has no equivalent, so the port ships pinned
   font files or maps them to archive packages.
4. **Autostart.** `default/hypr/autostart.lua` launches the shell through `systemd-cat`, which a plain
   container lacks; the spike starts Quickshell itself. Not an issue in a real session.
5. **Inventory.** 32 package-provided binaries referenced by the config and shell are absent in the
   minimal container (`out/binaries-missing.txt`): the input for the Phase 2 package map.
6. `shell/shell.qml` opens with `//@ pragma OmarchyLoadPatch`. Nothing else in the tree references it
   and stock Quickshell only warns; purpose unknown, harmless so far.

Nesting-host note for future tests: aquamarine 0.16 binds `wl_compositor` and `xdg_wm_base` with a
hardcoded version 6, so on Ubuntu 26.04 only mutter 50 can host a nested Hyprland 0.57 (weston 14
advertises `wl_compositor` 5; sway 1.11 / wlroots 0.19 advertises `xdg_wm_base` 5). KWin 6.6 is
protocol-compatible but needs real-time thread priority (`RTPRIO`), so it cannot run rootless.

## Testing outside the spike

This machine has no graphical session, so interactive and end-to-end tests run in a VM: Xubuntu
26.04.1 ISO (sha256 verified against the signed `SHA256SUMS`; key `8439 38DF 228D 22F7 B374 2BC0
D94A A3F0 EFE2 1092`), driven by `~/vm/ombuntu/vm.sh` (QEMU/KVM, virtio-gpu with venus, VNC on
loopback, qcow2 snapshots before the install for rollback evidence). One-time host setup:
`sudo apt install qemu-system-x86 qemu-utils && sudo usermod -aG kvm rice`.

## Phase 1 — minimal viable port

1. `install/packages.list`: drop waybar/hyprlock/hypridle/mako/swayosd/swaybg; add the Qt6/QML set
   and shell services the shell talks to (PipeWire/WirePlumber, UPower, BlueZ, NetworkManager,
   polkit). Hyprland and friends come from the pinned PPA, not this list.
2. `install/30-omarchy.sh`: same clone-at-commit + overlay; remove the Walker `.desktop` rewrite;
   keep the `omarchy-*` → `ombuntu-*` alias loop (the `bin/omarchy-*` naming and `# omarchy:`
   metadata are unchanged upstream).
3. `install/patch-menu.py` → retired. Menu trimming becomes an Ombuntu-shipped
   `~/.config/omarchy/extensions/omarchy-menu.jsonc` that sets `when: "false"` on Arch-only ids, so
   the checkout stays byte-identical to its pin (verify `when` is honoured on user rows).
4. `install/40-config.sh`: every `hyprland.conf` edit becomes `~/.config/hypr/*.lua` (monitors,
   input, bindings, looknfeel, autostart are separate user files upstream now); delete the waybar,
   walker, elephant, swayosd and mako blocks; keep the uwsm, keyring, autostart, systemd masking and
   fastfetch parts that still apply.
5. Overlays: delete the 18 dead targets; re-derive the 42 changed ones from the 4.5 originals.
6. Session: LightDM session entry → `uwsm start --Hyprland` as today; `omarchy-launch-shell` needs
   `systemd-cat` (present on a real desktop).

## Phase 2 — packages and Arch-only scripts

- 26 scripts: `omarchy-pkg-*` (apt), update/migrate/provision (Ubuntu paths or stubs that refuse
  clearly), `omarchy-upgrade-to-quattro` (not applicable on a fresh install).
- 20 packages: build from source where Ombuntu already does (Walker/Elephant precedent), Ubuntu
  stand-in, or disable the feature in menu/bindings. `owe` (backgrounds + lock-screen frames) is
  structural and decides first.

## Phase 3 — hardening and release

Migrations audit (218 scripts for pacman assumptions), `ombuntu-doctor`, `ombuntu update`,
uninstall manifest, privacy page updates (PPA key, pool pins), E2E on a real GPU session, rollback
evidence, signed tag. arm64 is out of scope until Hyprland ≥ 0.55 has an arm64 source.

## Rollback

`main` = Ombuntu 0.1.6 on Omarchy 3.8.4. Moving a machine from 3.8.4 to 4.x is a fresh install
into a separate `OMARCHY_PATH`, not an in-place `ombuntu update`; `uninstall.sh` only removes what
the installer recorded.
