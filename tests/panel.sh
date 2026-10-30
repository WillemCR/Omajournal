#!/usr/bin/env bash
# Load the real panel against installed Omarchy components in an isolated profile.
# Requires an active Wayland session; briefly shows a test panel. No real agent/editor.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
command -v qs >/dev/null
[[ -n "${WAYLAND_DISPLAY:-}" ]] || { echo "panel check needs a Wayland session" >&2; exit 1; }
mkdir -p "$ROOT/tests/.tmp"
fresh_home
"$J" new note >/dev/null
"$J" review checkin --now >/dev/null 2>&1
panel_dir=$(mktemp -d "$ROOT/tests/.tmp/panel.XXXXXX")
for part in Commons Ui services; do ln -s "/usr/share/omarchy/shell/$part" "$panel_dir/$part"; done
cp "$ROOT/tests/panel.qml" "$panel_dir/shell.qml"
export OMAJOURNAL_PANEL_SOURCE="$ROOT/Panel.qml"
export OMAJOURNAL_PANEL_CAPTURE="$panel_dir/today.png"
timeout 65 qs -p "$panel_dir/shell.qml" >"$panel_dir/output.log" 2>&1
if ! rg -q 'PANEL_CHECK_PASSED' "$panel_dir/output.log"; then
  cat "$panel_dir/output.log"
  exit 1
fi
if rg 'Panel.qml.*(Error|unavailable)|ReferenceError|TypeError|Binding loop' "$panel_dir/output.log"; then exit 1; fi
echo "panel.sh: passed (capture: $OMAJOURNAL_PANEL_CAPTURE)"
