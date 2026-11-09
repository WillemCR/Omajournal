#!/usr/bin/env bash
# Load the real panel against installed Omarchy components in an isolated profile.
# It renders offscreen with no Wayland or X connection, so nothing shows on the
# desktop or takes the keyboard. That means Ui.KeyboardPanel, a layer surface, is
# replaced by tests/KeyboardPanelStub.qml. No real agent/editor.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
command -v qs >/dev/null
mkdir -p "$ROOT/tests/.tmp"
fresh_home
"$J" new note >/dev/null
"$J" review checkin --now >/dev/null 2>&1
panel_dir=$(mktemp -d "$ROOT/tests/.tmp/panel.XXXXXX")
for part in Commons services; do ln -s "/usr/share/omarchy/shell/$part" "$panel_dir/$part"; done
cp -r /usr/share/omarchy/shell/Ui "$panel_dir/Ui"
cp "$ROOT/tests/KeyboardPanelStub.qml" "$panel_dir/Ui/KeyboardPanel.qml"
cp "$ROOT/tests/panel.qml" "$panel_dir/shell.qml"
export OMAJOURNAL_PANEL_SOURCE="$ROOT/Panel.qml"
export OMAJOURNAL_PANEL_CAPTURE="$panel_dir/today.png"
env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
  QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=generic QSG_RHI_BACKEND=software \
  timeout 65 qs -p "$panel_dir/shell.qml" >"$panel_dir/output.log" 2>&1
if ! rg -q 'PANEL_CHECK_PASSED' "$panel_dir/output.log"; then
  cat "$panel_dir/output.log"
  exit 1
fi
if rg 'Panel.qml.*(Error|unavailable)|ReferenceError|TypeError|Binding loop|Unable to assign' "$panel_dir/output.log"; then exit 1; fi
echo "panel.sh: passed (capture: $OMAJOURNAL_PANEL_CAPTURE)"
