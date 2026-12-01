#!/usr/bin/env bash
# Phase 0 spike (runs INSIDE the container as uid 1000): run Omarchy 4.5's
# Hyprland Lua config and Quickshell shell on Ubuntu 26.04 packages, record what
# loads, what errors, and which binaries are missing. Output: /out/.
#
# Nesting (why mutter): aquamarine 0.16 binds wl_compositor and xdg_wm_base with
# hardcoded version 6, so the host compositor must advertise both. Ubuntu 26.04's
# weston 14 (wl_compositor 5) and sway 1.11 / wlroots 0.19.1 (xdg_wm_base 5) cannot;
# mutter 50.1 tracks the protocol XML and does. Aquamarine also needs a DRM render
# node for zwp_linux_dmabuf feedback, hence /dev/dri passthrough (no KMS is taken).
set -uo pipefail

export HOME=/home/spike
export OMARCHY_PATH="$HOME/.local/share/omarchy"
export PATH="$OMARCHY_PATH/bin:$HOME/.local/bin:$PATH"
export XDG_RUNTIME_DIR=/run/user/1000 LC_ALL=C.UTF-8
mkdir -p "$XDG_RUNTIME_DIR" "$HOME/.config/hypr" "$HOME/.local/state" "$HOME/.local/bin" /out
chmod 700 "$XDG_RUNTIME_DIR" 2>/dev/null || true
OUT=/out
R=$OUT/report.md

# mutter needs a session bus; re-exec under one if we are not already inside it.
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
  exec dbus-run-session -- "$0"
fi

echo "# Omarchy 4.5 on Ubuntu 26.04 — Phase 0 spike (go/no-go)" > "$R"
echo >> "$R"
echo "Generated $(date -u +%FT%TZ) in a rootless podman container (ubuntu:26.04): Hyprland nested on a mutter 50 headless host compositor, rendering on the host's DRM render node (device passthrough, no KMS). Host untouched." >> "$R"
echo >> "$R"
echo "| | Check | Detail |" >> "$R"
echo "|---|---|---|" >> "$R"
pass() { echo "| ✅ | $1 | ${2:-} |" >> "$R"; echo "PASS  $1  ${2:-}"; }
fail() { echo "| ❌ | $1 | ${2:-} |" >> "$R"; echo "FAIL  $1  ${2:-}"; }
info() { echo "| ℹ️ | $1 | ${2:-} |" >> "$R"; }

. /etc/os-release
info "OS" "$PRETTY_NAME"
info "Hyprland package" "$(dpkg-query -W -f='${Version}' hyprland 2>/dev/null)"
info "Qt (QML engine)" "$(dpkg-query -W -f='${Version}' libqt6qml6 2>/dev/null)"
info "Quickshell package" "$(dpkg-query -W -f='${Package}=${Version}\n' quickshell quickshell-git 2>/dev/null | grep -v '=$' | xargs)"
info "Host compositor (nesting only)" "mutter $(dpkg-query -W -f='${Version}' mutter 2>/dev/null)"
info "Omarchy" "v4.5.0 (97e664b), $(find "$OMARCHY_PATH/shell" -name '*.qml' | wc -l) QML files"

# 1. Does Omarchy's shell QML even parse under Ubuntu's Qt? Qt 6.10's JS lexer
#    still treats ES3 future-reserved words (native, byte, ...) as keywords inside
#    .qml files (Qt 6.11+ accepts them). qmllint is used as the parser: --bare skips the
#    default import paths (import resolution hangs on network/Panel.qml); timeout as a
#    backstop (--no-qmldir is NOT usable: it silences the syntax diagnostics).
#    "Expected token" lines are fatal (the engine rejects the file); other
#    [syntax] lines are non-fatal (e.g. `anchor { id: x }`, which the engine accepts).
# qmllint runs under `timeout`; a hang is reported as such and left to the runtime check below.
qml_syntax_errors() {
  (cd "$OMARCHY_PATH/shell" && find . -name '*.qml' | sort | xargs -P 8 -I{} bash -c \
    'out=$(timeout 30 /usr/lib/qt6/bin/qmllint --bare "$1" 2>&1); rc=$?; if [ "$rc" = 124 ]; then echo "timeout: $1"; else echo "$out" | grep -E "\[syntax\]" | head -1 | sed -E "s/^Warning: //; s# \[syntax\]##"; fi' _ {})
}
qml_fatal()   { grep -cE "Expected token|Unexpected token" "$1"; }
qml_timeouts() { grep -c '^timeout:' "$1"; }
strip_ansi() { sed -E 's/\x1b\[[0-9;]*[A-Za-z]//g'; }
n_before=$(qml_syntax_errors | tee "$OUT/qml-syntax-errors-before.txt" | grep -c .)
info "Shell QML syntax diagnostics under this Qt (before patch)" "$n_before lines: $(qml_fatal "$OUT/qml-syntax-errors-before.txt") fatal, $(qml_timeouts "$OUT/qml-syntax-errors-before.txt") qmllint hangs (unverified by linter), see qml-syntax-errors-before.txt"
sed -E 's#^\./##' "$OUT/qml-syntax-errors-before.txt" | head -8 | while IFS= read -r l; do [ -n "$l" ] && info "  ↳ $l" ""; done

# 2. Spike-only patch: rename ES3 reserved words used as local identifiers. A real
#    port carries this as install/patch-shell.py against hash-guarded upstream files.
patched=0
if grep -q 'var native = root.themeNativeSize' "$OMARCHY_PATH/shell/services/BackgroundIntro.qml"; then
  sed -i -E '307,308s/\bnative\b/nativeSz/g' "$OMARCHY_PATH/shell/services/BackgroundIntro.qml"; patched=$((patched+1))
fi
if grep -q 'var native = root.nativeSizes\[path\]' "$OMARCHY_PATH/shell/plugins/background/Background.qml"; then
  sed -i -E '393,396s/\bnative\b/nativeSz/g' "$OMARCHY_PATH/shell/plugins/background/Background.qml"; patched=$((patched+1))
fi
# (.js resources are parsed without QmlMode, so `var byte` in network/Model.js is fine: qmllint rc=0.)
info "Reserved-word identifiers patched (spike-only, in-container)" "$patched files (BackgroundIntro.qml:307-308, Background.qml:393-396: native -> nativeSz)"
qml_syntax_errors > "$OUT/qml-syntax-errors-after.txt"
n_fatal=$(qml_fatal "$OUT/qml-syntax-errors-after.txt"); n_after=$(grep -v '^timeout:' "$OUT/qml-syntax-errors-after.txt" | grep -c .); n_to=$(qml_timeouts "$OUT/qml-syntax-errors-after.txt")
[ "$n_fatal" -eq 0 ] && pass "Shell QML parses under Ubuntu's Qt after patch" "0 fatal; $n_after non-fatal qmllint syntax warnings; $n_to files qmllint hangs on (checked by the runtime below)" \
  || fail "Shell QML parses under Ubuntu's Qt after patch" "$n_fatal fatal diagnostics remain, see qml-syntax-errors-after.txt"

# 3. User Hyprland config = upstream defaults (what omarchy-refresh-hyprland does).
cp -f "$OMARCHY_PATH"/config/hypr/*.lua "$HOME/.config/hypr/"
cp -f "$OMARCHY_PATH"/config/hypr/xdph.conf "$HOME/.config/hypr/" 2>/dev/null || true
ls "$HOME/.config/hypr" > "$OUT/hypr-user-config.txt"
# Spike-only logging override (appended after the upstream config; no behaviour
# change) so aquamarine/backend errors reach stdout even if the process aborts.
cat >> "$HOME/.config/hypr/hyprland.lua" <<'LUA'

-- spike.sh: logging only, no behaviour change
hl.config({ debug = { enable_stdout_logs = true } })
LUA

# 4. Host compositor for nesting: mutter headless (virtual monitor, GL on the
#    render node). Its socket is the first wayland-N in the runtime dir.
mutter --headless --wayland --virtual-monitor 1920x1080 --no-x11 > "$OUT/mutter.log" 2>&1 &
MPID=$!
HOST_WL=""
for _ in $(seq 1 80); do
  for _s in "$XDG_RUNTIME_DIR"/wayland-[0-9]*; do [ -S "$_s" ] && { HOST_WL=$(basename "$_s"); break; }; done
  [ -n "$HOST_WL" ] && break
  kill -0 "$MPID" 2>/dev/null || break
  sleep 0.25
done
if [ -n "$HOST_WL" ] && kill -0 "$MPID" 2>/dev/null; then
  pass "Host compositor for nesting (mutter headless)" "socket $HOST_WL"
else
  fail "Host compositor for nesting (mutter headless)" "no socket; see mutter.log"
fi

# 5. Hyprland with Omarchy's Lua config, nested on the host compositor.
export HYPRLAND_NO_RT=1 HYPRLAND_NO_SD_VARS=1
WAYLAND_DISPLAY="$HOST_WL" Hyprland --config "$HOME/.config/hypr/hyprland.lua" > "$OUT/hyprland.log" 2>&1 &
HPID=$!
sig=""
for _ in $(seq 1 80); do
  sig=$(ls "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)
  if [ -n "$sig" ] && [ -S "$XDG_RUNTIME_DIR/hypr/$sig/.socket.sock" ]; then break; fi
  kill -0 "$HPID" 2>/dev/null || break
  sleep 0.5
done
export HYPRLAND_INSTANCE_SIGNATURE="$sig"
sleep 3
if kill -0 "$HPID" 2>/dev/null && [ -n "$sig" ] && [ -S "$XDG_RUNTIME_DIR/hypr/$sig/.socket.sock" ]; then
  pass "Hyprland starts (nested) with Omarchy's \`hyprland.lua\`" "sig ${sig:0:12}"
else
  fail "Hyprland starts (nested) with Omarchy's \`hyprland.lua\`" "$(grep -ihE 'error|fail|what\(\)|critical' "$OUT/hyprland.log" 2>/dev/null | grep -v DEBUG | head -3 | cut -c1-200 | tr '\n' ' ')"
fi

hyprctl -j version > "$OUT/hyprctl-version.json" 2>&1 \
  && pass "hyprctl version" "$(jq -r '.tag // .commit // empty' "$OUT/hyprctl-version.json" 2>/dev/null | head -1)" \
  || fail "hyprctl version" "no IPC"

hyprctl configerrors > "$OUT/hyprctl-configerrors.txt" 2>&1
if [ -s "$OUT/hyprctl-configerrors.txt" ] && grep -qi "error" "$OUT/hyprctl-configerrors.txt"; then
  fail "hyprctl configerrors" "$(head -c 600 "$OUT/hyprctl-configerrors.txt" | tr '\n' ' ')"
else
  pass "hyprctl configerrors" "none"
fi

nb=$(hyprctl -j binds 2>/dev/null | jq 'length' 2>/dev/null)
[ "${nb:-0}" -gt 20 ] && pass "Bindings from \`default/hypr/bindings.lua\` loaded" "$nb binds" || fail "Bindings loaded" "$nb binds"
info "Monitors" "$(hyprctl -j monitors 2>/dev/null | jq -r '.[] | "\(.name) \(.width)x\(.height)"' 2>/dev/null | tr '\n' ' ')"

lua_err=$(grep -v "lspci" "$OUT/hyprland.log" 2>/dev/null | grep -iE "lua.*(error|fail)|\bLUA\b.*(error|fail)|attempt to|nil value|cannot open|could not load" | head -10)
if [ -z "$lua_err" ]; then pass "No Lua/config errors in compositor log"; else
  fail "Lua/config errors in compositor log" "$(echo "$lua_err" | wc -l) lines, see hyprland.log"
  echo "$lua_err" > "$OUT/hyprland-lua-errors.txt"
fi
# Omarchy binds Caps/Compose through its own XKB option, installed from etc/xkb to /etc/xkb.
if grep -qs "shift_caps_compose" /etc/xkb/rules/evdev /usr/share/X11/xkb/rules/evdev 2>/dev/null; then
  info "XKB option \`omarchy:shift_caps_compose\`" "rules installed"
else
  info "XKB option \`omarchy:shift_caps_compose\`" "NOT installed in this container (port must copy etc/xkb → /etc/xkb; xkbcommon logs 'Unrecognized RMLVO option')"
fi

# 6. Shell on Hyprland. autostart.lua runs omarchy-launch-shell through systemd-cat,
#    which a plain container lacks, so start it ourselves if it is not up.
#    Clients must connect to Hyprland's own Wayland socket: the newest wayland-N
#    that is not the host compositor's.
sleep 3
QPID=""
if [ -z "$sig" ] || ! kill -0 "$HPID" 2>/dev/null; then
  fail "Quickshell shell stays up" "skipped: no compositor (see above)"
else
  HYPR_WL=""
  _newest=0
  for _s in "$XDG_RUNTIME_DIR"/wayland-[0-9]*; do
    [ -S "$_s" ] || continue
    _n=$(basename "$_s"); [ "$_n" = "$HOST_WL" ] && continue
    _m=$(stat -c %Y "$_s" 2>/dev/null || echo 0)
    [ "$_m" -ge "$_newest" ] && { _newest=$_m; HYPR_WL=$_n; }
  done
  info "Hyprland Wayland socket for clients" "${HYPR_WL:-not found}"
  export WAYLAND_DISPLAY="$HYPR_WL" QT_QPA_PLATFORM=wayland
  if ! pgrep -x quickshell >/dev/null; then
    info "omarchy-launch-shell (autostart)" "did not leave a quickshell process (systemd-cat absent); starting quickshell directly"
    QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1 quickshell -n -p "$OMARCHY_PATH/shell" > "$OUT/shell.log" 2>&1 &
    QPID=$!
  else
    QPID=$(pgrep -x quickshell | head -1)
    pass "omarchy-launch-shell (autostart)" "quickshell pid $QPID"
    : > "$OUT/shell.log"
  fi
  sleep 15
  if kill -0 "${QPID:-0}" 2>/dev/null; then
    pass "Quickshell shell stays up (15s)" "pid $QPID"
  else
    fail "Quickshell shell stays up" "exited; see shell.log"
  fi
  if grep -q "Configuration Loaded" "$OUT/shell.log"; then
    pass "Shell reports \`Configuration Loaded\`" ""
  else
    fail "Shell reports \`Configuration Loaded\`" "$(grep -E 'ERROR|FATAL' "$OUT/shell.log" | head -3 | cut -c1-160 | tr '\n' ' ')"
  fi
  strip_ansi < "$OUT/shell.log" > "$OUT/shell.clean.log"   # Quickshell colourises its log; count on the plain copy
  qml_err=$(grep -E "Failed to load configuration|Type .* unavailable|\[syntax\]|is not a type|Cannot assign" "$OUT/shell.clean.log" | head -5)
  if [ -z "$qml_err" ]; then pass "No QML load/type errors in shell log"; else
    fail "No QML load/type errors in shell log" "$(echo "$qml_err" | grep -c .) lines, see shell.log"; echo "$qml_err" > "$OUT/shell-errors.txt"
  fi
  env_err=$(grep -E "^\s*(ERROR|FATAL)\b" "$OUT/shell.clean.log" | grep -viE "upower|powerprofiles|bluetooth|networkmanager|pipewire|Network will not work" | head -10)
  n_err=$(grep -cE "^\s*(ERROR|FATAL)\b" "$OUT/shell.clean.log")
  [ -n "$env_err" ] && echo "$env_err" > "$OUT/shell-errors-non-env.txt"
  if [ -z "$env_err" ]; then pass "No unexplained ERROR/FATAL lines in shell log" "$n_err total, all caused by missing container services (PipeWire, NetworkManager); $(grep -cE '^\s*WARN\b' "$OUT/shell.clean.log") WARN lines"; else
    fail "No unexplained ERROR/FATAL lines in shell log" "$n_err total, $(echo -n "$env_err" | grep -c .) NOT explained by missing container services (UPower/NM/PipeWire/BT D-Bus); see shell-errors-non-env.txt"
  fi
  info "Shell WARN summary" "$(grep -E '^\s*WARN\b' "$OUT/shell.clean.log" | sed -E 's/^\s*WARN\s*//' | cut -c1-70 | sort | uniq -c | sort -rn | head -5 | awk '{$1=$1};1' | tr '\n' ';')"
  if timeout 10 omarchy menu ping >/dev/null 2>&1; then pass "\`omarchy menu ping\` over shell IPC" "ok"; else fail "\`omarchy menu ping\`" "exit $?"; fi
  hyprctl -j clients > "$OUT/hyprctl-clients.json" 2>/dev/null
  info "Surfaces Hyprland sees" "layer surfaces (bar/background/launcher/notifications): $(hyprctl layers 2>/dev/null | grep -oE 'namespace: [a-zA-Z0-9_.-]+' | awk '{print $2}' | sort | uniq -c | awk '{$1=$1};1' | tr '\n' ' ') | toplevels: $(jq -r '[.[] | .class] | join(", ")' "$OUT/hyprctl-clients.json" 2>/dev/null)"
  sleep 5
  hyprctl -j monitors > "$OUT/hyprctl-monitors.json" 2>/dev/null
  if WAYLAND_DISPLAY="$HYPR_WL" grim "$OUT/screenshot.png" 2> "$OUT/grim.err"; then
    pass "Screenshot of the nested session (bar + background render)" "screenshot.png $(file -b "$OUT/screenshot.png" | cut -c1-60)"
  else
    fail "Screenshot of the nested session" "$(head -1 "$OUT/grim.err" 2>/dev/null | cut -c1-120)"
  fi
  info "Glyphs in the screenshot" "icon glyphs render as tofu boxes here: Omarchy's icon fonts (ttf-jetbrains-mono-nerd-basic, ttf-ia-writer) are Omarchy-packaged and not installed in this container — port item"
fi

# 7. Inventory: binaries the compositor config and the shell try to exec that are absent.
{
  grep -hoE 'exec_cmd\(\s*"[^"]+"' "$OMARCHY_PATH"/default/hypr/*.lua "$OMARCHY_PATH"/default/hypr/toggles/* "$HOME"/.config/hypr/*.lua 2>/dev/null \
    | sed -E 's/exec_cmd\(\s*"//' | awk '{print $1}'
  grep -hoE '"omarchy-[a-z0-9-]+"' "$OMARCHY_PATH"/default/hypr/*.lua "$OMARCHY_PATH"/shell/shell.qml 2>/dev/null | tr -d '"'
  grep -rhoE 'Quickshell\.process\.[a-zA-Z]+\([^)]*"[a-z0-9_-]+"' "$OMARCHY_PATH"/shell 2>/dev/null | grep -oE '"[a-z0-9_-]+"$' | tr -d '"'
  for b in owe signed usage herdr gliff hype omacalc omacut omawrite omasnap aether asdcontrol cliamp ttfx monologue disktree superwhisper voxtype fuzzel foot alacritty nautilus hyprpicker hyprsunset wlsunset wf-recorder grim slurp gpu-screen-recorder satty tesseract playerctl pamixer brightnessctl swaybg hyprlock hypridle inotifywait; do echo "$b"; done
} | sed 's/"//g; s/;.*//' | awk '$1 ~ /^[a-z0-9][a-z0-9_.-]*$/ && $1 !~ /-$/ && $1 !~ /^omarchy-(mode-|floating-workspace|startup$)/ {print $1}' | sort -u > "$OUT/binaries-referenced.txt"
: > "$OUT/binaries-missing.txt"
while read -r b; do
  case "$b" in
    # omarchy-* scripts ship with the checkout; prefixes used for string composition
    # (omarchy-launch-, omarchy-toggle-, …) and workspace tags are not binaries.
    omarchy-*) [ -x "$OMARCHY_PATH/bin/$b" ] || echo "$b" >> "$OUT/binaries-missing.txt" ;;
    *)         command -v "$b" >/dev/null 2>&1 || echo "$b" >> "$OUT/binaries-missing.txt" ;;
  esac
done < "$OUT/binaries-referenced.txt"
n_pkg_missing=$(grep -vc '^omarchy-' "$OUT/binaries-missing.txt"); n_omarchy_missing=$(grep -c '^omarchy-' "$OUT/binaries-missing.txt")
info "Binaries referenced by compositor config/shell" "$(wc -l < "$OUT/binaries-referenced.txt") referenced; $n_pkg_missing package-provided binaries absent in this container + $n_omarchy_missing omarchy-* scripts not shipped upstream (binaries-missing.txt)"
missing_execs=$(grep -hoiE "(which: no|[a-z0-9_-]+): (command )?not found|No such file or directory" "$OUT/hyprland.log" "$OUT/shell.log" 2>/dev/null | sort -u | head -20)
[ -n "$missing_execs" ] && { echo "$missing_execs" > "$OUT/exec-not-found.txt"; info "exec failures in logs" "$(echo "$missing_execs" | grep -c .) distinct, see exec-not-found.txt"; }

dpkg -l | awk '/^ii/{print $2, $3}' > "$OUT/dpkg-installed.txt"
echo >> "$R"; echo "## Verdict" >> "$R"
npass=$(grep -c '^| ✅' "$R"); nfail=$(grep -c '^| ❌' "$R")
echo "$npass passed, $nfail failed. Raw logs: hyprland.log, hyprland-runtime.log, mutter.log, shell.log, hyprctl-*, qml-syntax-errors-*.txt, binaries-missing.txt, exec-not-found.txt." >> "$R"
echo "---- report ----"; cat "$R"

# 8. Teardown (grab the instance log once more: spdlog flushes on clean exit).
kill "${QPID:-0}" 2>/dev/null || true
sleep 1
kill "$HPID" 2>/dev/null || true
sleep 2
cp -f "$XDG_RUNTIME_DIR/hypr/$sig/hyprland.log" "$OUT/hyprland-runtime.log" 2>/dev/null || true
mkdir -p "$OUT/hyprland-crash-reports"; cp -f "$HOME"/.cache/hyprland/hyprlandCrashReport*.txt "$OUT/hyprland-crash-reports/" 2>/dev/null || true
kill "$MPID" 2>/dev/null || true
