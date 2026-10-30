#!/usr/bin/env bash
# Mirrors the checks in omarchy-plugin-validate (Omarchy quattro) so the plugin
# can be checked without an Omarchy install.
cd "$(dirname "$0")" && source ./lib.sh
m="$ROOT/manifest.json"
assert_ok test -f "$m"
assert_eq 1 "$(jq '.schemaVersion' "$m")" "schemaVersion is the number 1"
for f in id name version kinds entryPoints; do assert_ok jq -e ".$f" "$m" >/dev/null; done
id=$(jq -r .id "$m")
assert_match '^[A-Za-z0-9][A-Za-z0-9._-]*$' "$id" "id charset"
assert_fail bash -c '[[ "$1" == omarchy.* ]]' _ "$id"
assert_fail bash -c '[[ "$1" == *..* ]]' _ "$id"
assert_ok test "$(jq '.kinds | length' "$m")" -gt 0
for k in $(jq -r '.kinds[]' "$m"); do
  key=$k; [[ $k == bar-widget ]] && key=barWidget
  ep=$(jq -r ".entryPoints[\"$key\"] // empty" "$m")
  assert_ok test -n "$ep"
  assert_fail bash -c '[[ "$1" == /* || "$1" == *..* ]]' _ "$ep"
  assert_ok test -f "$ROOT/$ep"
done
assert_eq "" "$(find "$ROOT" -path "$ROOT/.git" -prune -o -path "$ROOT/tests/.tmp" -prune -o -path "$ROOT/eval/runs" -prune -o -type l -print)" "no symlinks in the plugin folder"
report
