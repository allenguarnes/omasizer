#!/bin/bash
# bash test/omasizer.test.sh: runs bin/omasizer against a fake hyprctl and checks what it dispatches.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# A 1920x1200 logical monitor (3200x2000 at 5/3 scale) with a 26 px bar on top.
cat >"$tmp/hyprctl" <<'STUB'
#!/bin/bash
case "$1 $2" in
"activewindow -j") echo '{"address":"0xabc","stableId":"'"${SID:-18000012}"'","floating":true,"fullscreen":'"${FS:-0}"',"monitor":0,"workspace":{"id":1},"at":['"${AT:-300,200}"'],"size":['"${SIZE:-800,600}"'],"tags":["omarchy-floating-workspace","terminal*"]}' ;;
# A window sent to a workspace since the log was last emptied is there, unless STUCK is set.
# The window at FLOATS floats until it is tiled.
"clients -j") [[ -z ${FLOATS:-} ]] || grep -q "$FLOATS\", action = \"disable\"" "$LOG" || { jq -c --arg a "$FLOATS" 'map(if .address == $a then .floating = true else . end)' <<<"$CLIENTS"; exit; }; [[ -z ${FAILONCE:-} ]] || { echo >>"$FAILONCE"; [[ $(wc -l <"$FAILONCE") != 2 ]] || exit "${FAILAS:-1}"; }; [[ -z ${NOCLIENTS:-} ]] || ! grep -q "workspace = " "$LOG" || exit 1; { [[ -n ${CLIENTS:-} ]] && echo "$CLIENTS" || echo '[{"address":"0xdef","stableId":"18000020","floating":false,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[5,5],"size":[800,600],"tags":[]}]'; } | jq -c --arg closed "$([[ -s $LOG ]] && echo "${CLOSED:-}")" 'map(select(.address != $closed))' | jq -c --argjson monitors "$([[ -n ${MOVED:-} ]] && cat "$MOVED" || echo "${MONITORS:-[]}")" \
  --argjson workspaces "${WORKSPACES:-[]}" \
  --arg screens "$(sed -nE 's/^hl.dsp.workspace.move\(\{ workspace = "([0-9]+)", monitor = "([^"]+)".*/\1 \2/p' "$LOG" 2>/dev/null)" \
  --arg moves "$([[ -n ${STUCK:-} ]] || sed -nE 's/^hl.dsp.window.move\(\{ window = "address:(0x[0-9a-f]+)", workspace = "([0-9]+)".*/\1 \2/p' "$LOG" 2>/dev/null)" '
  # The screen of each workspace: as told, or as it was moved since.
  (($workspaces | map({ key: (.id | tostring), value: .monitor }) | from_entries)
    + ([$screens | splits("\n") | select(. != "") | split(" ") | { key: .[0], value: .[1] }] | from_entries)) as $on
  | reduce ($moves | splits("\n") | select(. != "") | split(" ")) as [$a, $ws] (.; map(if .address != $a then . else
    .workspace = { id: ($ws | tonumber), name: $ws } | .monitor = (first($monitors[] | select(.activeWorkspace.id == ($ws | tonumber) or .name == $on[$ws]) | .id) // .monitor) end))' ;;
"workspaces -j") [[ -z ${NOWS:-} ]] || exit 1; echo "${WORKSPACES:-[]}" ;;
"getoption scrolling:fullscreen_on_one_column") echo "${FILLS:-{\"bool\":true\}}" ;;
"getoption scrolling:direction") echo '{"str":"right"}' ;;
"monitors -j") [[ -z ${NOMONITORS:-} ]] || ! grep -q "workspace = " "$LOG" || exit 1; [[ -n ${MONITORS:-} ]] && echo "$MONITORS" || echo '[{"id":0,"x":0,"y":0,"width":3200,"height":2000,"scale":1.6666666,"transform":0,"reserved":[0,26,0,0]}]' ;;
"getoption general:gaps_out") echo '{"css":"10 10 10 10"}' ;;
"getoption general:gaps_in") echo '{"css":"5 5 5 5"}' ;;
"getoption general:border_size") echo '{"int":2}' ;;
"getoption plugin:hyprbars:bar_height") echo '{"int":30}' ;;
dispatch*) [[ $2 == hl.* ]] && echo "$2" >>"$LOG" ;;
# Lua run in one go: each line of it that dispatches. The lot, on one line, goes to $LOG.eval.
"eval "*) [[ -z ${NOEVAL:-} ]] || exit 7; sed -nE 's/^hl\.dispatch\((.*)\)$/\1/p' <<<"$2" >>"$LOG"; tr '\n' ' ' <<<"$2" >>"$LOG.eval"; echo >>"$LOG.eval" ;;
esac
STUB
chmod +x "$tmp/hyprctl"
export PATH="$tmp:$PATH" XDG_CONFIG_HOME="$tmp" XDG_RUNTIME_DIR="$tmp" LOG="$tmp/log"

run() {
  : >"$LOG"
  "$root/bin/omasizer" "$@"
  { grep -E 'resize|move|center|float|fullscreen' "$LOG" || true; } | sed -E 's/window = "address:0x[a-f]+"(, )?//'
}

expect() {
  local got
  got=$(run "${@:2}")
  [[ $got == "$1" ]] || { printf 'omasizer %s\nexpected:\n%s\ngot:\n%s\n' "${*:2}" "$1" "$got" >&2; exit 1; }
}

# Halves meet with gaps_in on each side, keep gaps_out at the edges, and leave room for border and titlebar.
expect $'hl.dsp.window.resize({ x = 941, y = 1120 })\nhl.dsp.window.move({ x = 12, y = 68 })' --zone 0 0 0.5 1
expect $'hl.dsp.window.resize({ x = 941, y = 1120 })\nhl.dsp.window.move({ x = 967, y = 68 })' --zone 0.5 0 0.5 1
# Bottom-right quadrant.
expect $'hl.dsp.window.resize({ x = 941, y = 538 })\nhl.dsp.window.move({ x = 967, y = 650 })' --zone .5 .5 .5 .5
# A tiled window is floated first. Without Omarchy's titlebar tag it gets no titlebar.
expect $'hl.dsp.window.float({ action = "enable" })\nhl.dsp.window.resize({ x = 1896, y = 1150 })\nhl.dsp.window.move({ x = 12, y = 38 })' --zone 0 0 1 1 0xdef
# With it, as Omarchy 4.6 tags every window, floating gives it a titlebar on a tiled workspace
# too, so the zone leaves room for it below the bar.
CLIENTS='[{"address":"0xdef","stableId":"18000020","floating":false,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[5,5],"size":[800,600],"tags":["omarchy-titlebar*"]}]' \
  expect $'hl.dsp.window.float({ action = "enable" })\nhl.dsp.window.resize({ x = 941, y = 1120 })\nhl.dsp.window.move({ x = 12, y = 68 })' --zone 0 0 0.5 1 0xdef

# Saved gaps replace Hyprland's: none at the edges, 20 between halves (10 on each side).
mkdir -p "$tmp/omarchy"; echo '{"plugins":[{"id":"omasizer","outerGap":0,"innerGap":20}]}' >"$tmp/omarchy/shell.json"
expect $'hl.dsp.window.resize({ x = 946, y = 1140 })\nhl.dsp.window.move({ x = 2, y = 58 })' --zone 0 0 0.5 1
expect $'hl.dsp.window.resize({ x = 946, y = 1140 })\nhl.dsp.window.move({ x = 972, y = 58 })' --zone 0.5 0 0.5 1
rm "$tmp/omarchy/shell.json"

# A maximized or fullscreen window leaves that state first, named, so no other window is toggled.
FS=1 expect $'hl.dsp.window.fullscreen({ mode = "maximized", action = "unset",  })\nhl.dsp.window.resize({ x = 800, y = 600 })\nhl.dsp.window.center({  })' 800 600
FS=2 expect $'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset",  })\nhl.dsp.window.resize({ x = 800, y = 600 })\nhl.dsp.window.center({  })' 800 600

# Sizes clamp to the usable area and center, or keep their place when centering is off.
expect $'hl.dsp.window.resize({ x = 800, y = 600 })\nhl.dsp.window.center({  })' 800 600
expect $'hl.dsp.window.resize({ x = 1920, y = 1174 })\nhl.dsp.window.center({  })' 5000 5000
# Centered over the windows already there, the window is raised last, even with the focus already on it.
[[ $(tail -n 1 "$LOG") == 'hl.dsp.window.alter_zorder({ mode = "top", window = "address:0xabc" })' ]] \
  || { printf 'preset not raised:\n%s\n' "$(cat "$LOG")" >&2; exit 1; }
mkdir -p "$tmp/omarchy"; echo '{"plugins":[{"id":"omasizer","center":false,"clamp":false}]}' >"$tmp/omarchy/shell.json"
expect $'hl.dsp.window.resize({ x = 5000, y = 5000 })\nhl.dsp.window.move({ x = 300, y = 200 })' 5000 5000

rm "$tmp/omarchy/shell.json"

# Moves: the starred layout (halves) until the window is placed from another one.
halves='[[0,0,0.5,1],[0.5,0,0.5,1]]' quads='[[0,0,0.5,0.5],[0.5,0,0.5,0.5],[0,0.5,0.5,0.5],[0.5,0.5,0.5,0.5]]'
spec='{"layouts":['"$halves,$quads"'],"starred":0}'
left=$'hl.dsp.window.resize({ x = 941, y = 1120 })\nhl.dsp.window.move({ x = 12, y = 68 })'
right=$'hl.dsp.window.resize({ x = 941, y = 1120 })\nhl.dsp.window.move({ x = 967, y = 68 })'
# A free window goes to the nearest zone that way; up and down have none in columns.
expect "$right" --move right "$spec"
expect "$left" --move left "$spec"
expect "" --move up "$spec"
# In a zone it steps to the next one, and stays put past the last.
AT=12,68 SIZE=941,1120 expect "$right" --move right "$spec"
AT=12,68 SIZE=941,1120 expect "" --move left "$spec"
# Placed from the quadrants, it moves around the quadrants.
expect $'hl.dsp.window.resize({ x = 941, y = 538 })\nhl.dsp.window.move({ x = 12, y = 68 })' --layout "$quads" --zone 0 0 0.5 0.5
AT=12,68 SIZE=941,538 expect $'hl.dsp.window.resize({ x = 941, y = 538 })\nhl.dsp.window.move({ x = 12, y = 650 })' --move down "$spec"
AT=12,650 SIZE=941,538 expect $'hl.dsp.window.resize({ x = 941, y = 538 })\nhl.dsp.window.move({ x = 967, y = 650 })' --move right "$spec"
AT=967,650 SIZE=941,538 expect "" --move down "$spec"
# A preset size forgets the layout, so the next move starts from the starred one.
expect $'hl.dsp.window.resize({ x = 800, y = 600 })\nhl.dsp.window.center({  })' 800 600
AT=12,68 SIZE=941,538 expect "$right" --move right "$spec"
expect $'hl.dsp.window.resize({ x = 941, y = 538 })\nhl.dsp.window.move({ x = 12, y = 68 })' --layout "$quads" --zone 0 0 0.5 0.5
# A layout that no longer exists falls back to the starred one.
AT=12,68 SIZE=941,538 expect "$right" --move right '{"layouts":['"$halves"'],"starred":0}'
# The memory keeps only windows that are still open.
[[ $(jq -c 'keys' "$tmp/omasizer-layouts.json") == '["0xabc"]' ]] || { echo "memory: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }

# A window on the same layout in the zone moved to takes the zone left behind; it moves first.
export CLIENTS='[{"address":"0xabc","stableId":"18000012","floating":true,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[0,0],"size":[1,1],"tags":[]},{"address":"0xdef","stableId":"18000020","floating":true,"fullscreen":0,"mapped":true,"hidden":false,"monitor":0,"workspace":{"id":1},"at":[967,68],"size":[941,538],"tags":["omarchy-floating-workspace"]}]'
quarter=$'hl.dsp.window.resize({ x = 941, y = 538 })\nhl.dsp.window.move({ x = '
run --layout "$quads" --zone 0.5 0 0.5 0.5 0xdef >/dev/null
run --layout "$quads" --zone 0 0 0.5 0.5 >/dev/null
AT=12,68 SIZE=941,538 expect "${quarter}12, y = 68 })"$'\n'"${quarter}967, y = 68 })" --move right "$spec"
# Not when it is on another layout, or when the moving window isn't in a zone.
run --layout "$halves" --zone 0.5 0 0.5 1 0xdef >/dev/null
AT=12,68 SIZE=941,538 expect "${quarter}967, y = 68 })" --move right "$spec"
run --layout "$quads" --zone 0.5 0 0.5 0.5 0xdef >/dev/null
AT=1000,100 SIZE=200,300 expect "${quarter}967, y = 68 })" --move right '{"layouts":['"$quads"'],"starred":0}'
# The same from the menu: placing it in the occupied zone swaps.
run --layout "$quads" --zone 0.5 0 0.5 0.5 0xdef >/dev/null
AT=12,68 SIZE=941,538 expect "${quarter}12, y = 68 })"$'\n'"${quarter}967, y = 68 })" --layout "$quads" --zone 0.5 0 0.5 0.5
# Not when swapping is turned off in settings.
run --layout "$quads" --zone 0.5 0 0.5 0.5 0xdef >/dev/null
echo '{"plugins":[{"id":"omasizer","swap":false}]}' >"$tmp/omarchy/shell.json"
AT=12,68 SIZE=941,538 expect "${quarter}967, y = 68 })" --layout "$quads" --zone 0.5 0 0.5 0.5
AT=12,68 SIZE=941,538 expect "${quarter}967, y = 68 })" --move right "$spec"
rm "$tmp/omarchy/shell.json"
# Not when this window isn't in a zone of that layout, or picks the zone it is already in.
AT=100,100 SIZE=500,300 expect "${quarter}967, y = 68 })" --layout "$quads" --zone 0.5 0 0.5 0.5
AT=967,68 SIZE=941,538 expect "${quarter}967, y = 68 })" --layout "$quads" --zone 0.5 0 0.5 0.5
# Dragged to the snap bar and let go at the top of the screen: --from names the place it left, so it still swaps.
run --layout "$quads" --zone 0.5 0 0.5 0.5 0xdef >/dev/null
AT=1000,20 SIZE=941,538 expect "${quarter}12, y = 68 })"$'\n'"${quarter}967, y = 68 })" --from 12,68,941,538 --assist crowded --layout "$quads" --span 1 1
run --layout "$quads" --zone 0.5 0 0.5 0.5 0xdef >/dev/null
AT=1000,20 SIZE=941,538 expect "${quarter}967, y = 68 })" --from 100,100,500,300 --layout "$quads" --span 1 1
# --from takes a box, and only before a layout.
"$root/bin/omasizer" --from 12,68,941 --layout "$quads" --span 1 1 >/dev/null 2>&1 && { echo "a short --from box was taken" >&2; exit 1; }
"$root/bin/omasizer" --from 12,68,941,538 800 600 >/dev/null 2>&1 && { echo "--from was taken without a layout" >&2; exit 1; }
# Both windows in their zones, as on a real desktop: the other window's move must not swap back.
export CLIENTS='[{"address":"0xabc","stableId":"18000012","floating":true,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[12,68],"size":[941,538],"tags":["omarchy-floating-workspace"]},{"address":"0xdef","stableId":"18000020","floating":true,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[967,68],"size":[941,538],"tags":["omarchy-floating-workspace"]}]'
run --layout "$quads" --zone 0.5 0 0.5 0.5 0xdef >/dev/null
run --layout "$quads" --zone 0 0 0.5 0.5 0xabc >/dev/null
: >"$LOG"
AT=12,68 SIZE=941,538 timeout 10 "$root/bin/omasizer" --layout "$quads" --zone 0.5 0 0.5 0.5 || { echo "the swap loops" >&2; exit 1; }
[[ $(grep -c 'window.move' "$LOG") == 2 ]] || { echo "swap moved $(grep -c 'window.move' "$LOG") windows" >&2; exit 1; }
[[ $(grep 'hl.dsp.focus' "$LOG") == 'hl.dsp.focus({ window = "address:0xabc" })' ]] || { echo "swap focused: $(grep 'hl.dsp.focus' "$LOG")" >&2; exit 1; }
unset CLIENTS

# Spans: the smallest box holding the first and last zone, in either order.
thirds='[[0,0,0.333333,1],[0.333333,0,0.333333,1],[0.666667,0,0.333333,1]]'
tspec='{"layouts":['"$thirds"'],"starred":0}'
third=$'hl.dsp.window.resize({ x = 624, y = 1120 })\nhl.dsp.window.move({ x = '
two_thirds=$'hl.dsp.window.resize({ x = 1258, y = 1120 })\nhl.dsp.window.move({ x = 12, y = 68 })'
middle=$'hl.dsp.window.resize({ x = 619, y = 1120 })\nhl.dsp.window.move({ x = 650, y = 68 })'
all_thirds=$'hl.dsp.window.resize({ x = 1896, y = 1120 })\nhl.dsp.window.move({ x = 12, y = 68 })'
rm -f "$tmp/omasizer-layouts.json"
expect "$two_thirds" --layout "$thirds" --span 0 1
expect "$all_thirds" --layout "$thirds" --span 2 0
[[ $(jq -c '."0xabc".span' "$tmp/omasizer-layouts.json") == '[2,0]' ]] || { echo "span memory: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }
# A grow keeps the first zone and moves the last one, growing and shrinking the span.
expect "${third}12, y = 68 })" --layout "$thirds" --span 0 0
AT=12,68 SIZE=624,1120 expect "$two_thirds" --grow right "$tspec"
AT=12,68 SIZE=1258,1120 expect "$all_thirds" --grow right "$tspec"
AT=12,68 SIZE=1896,1120 expect "" --grow right "$tspec"
AT=12,68 SIZE=1896,1120 expect "$two_thirds" --grow left "$tspec"
AT=12,68 SIZE=1258,1120 expect "${third}12, y = 68 })" --grow left "$tspec"
AT=12,68 SIZE=624,1120 expect "" --grow left "$tspec"
# A move takes a span to the next zone outside it; a free window grows into the nearest zone.
expect "$two_thirds" --layout "$thirds" --span 0 1
AT=12,68 SIZE=1258,1120 expect "${third}1284, y = 68 })" --move right "$tspec"
expect "$two_thirds" --layout "$thirds" --span 0 1
AT=12,68 SIZE=1258,1120 expect "" --move left "$tspec"
rm -f "$tmp/omasizer-layouts.json"
expect "${third}12, y = 68 })" --grow left "$tspec"
# A span resized by hand is no span any more: the arrows treat the window as free.
expect "$two_thirds" --layout "$thirds" --span 0 1
AT=12,68 SIZE=1000,1120 expect "$middle" --move right "$tspec"
# A layout remembered by OmaSizer 1.3, as bare zones, still counts.
echo '{"0xabc":'"$thirds"'}' >"$tmp/omasizer-layouts.json"
AT=12,68 SIZE=624,1120 expect "$middle" --move right '{"layouts":['"$halves,$thirds"'],"starred":0}'
# A span never swaps; the window in the zone keeps it.
export CLIENTS='[{"address":"0xabc","stableId":"18000012","floating":true,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[12,68],"size":[624,1120],"tags":["omarchy-floating-workspace"]},{"address":"0xdef","stableId":"18000020","floating":true,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[650,68],"size":[619,1120],"tags":["omarchy-floating-workspace"]}]'
run --layout "$thirds" --span 1 1 0xdef >/dev/null
AT=12,68 SIZE=624,1120 expect "$two_thirds" --grow right "$tspec"
unset CLIENTS
# Two zones stacked beside a tall one: grown across from the bottom one, the opposite arrow
# shrinks back to it, not out to the whole column, though the top one ties on distance.
stacked='[[0,0,0.5,0.5],[0,0.5,0.5,0.5],[0.5,0,0.5,1]]'
sspec='{"layouts":['"$stacked"'],"starred":0}'
expect "${quarter}12, y = 650 })" --layout "$stacked" --span 1 1
AT=12,650 SIZE=941,538 expect "$all_thirds" --grow right "$sspec"
AT=12,68 SIZE=1896,1120 expect "${quarter}12, y = 650 })" --grow left "$sspec"
[[ $(jq -c '."0xabc".span' "$tmp/omasizer-layouts.json") == '[1,1]' ]] || { echo "stacked span: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }
# Two zones side by side above a wide one, beside a tall one: grown across from the wide
# one, the opposite arrow takes it back there, not to the whole left half.
uneven='[[0,0,0.25,0.5],[0.25,0,0.25,0.5],[0,0.5,0.5,0.5],[0.5,0,0.5,1]]'
uspec='{"layouts":['"$uneven"'],"starred":0}'
expect "${quarter}12, y = 650 })" --layout "$uneven" --span 2 2
AT=12,650 SIZE=941,538 expect "$all_thirds" --grow right "$uspec"
[[ $(jq -c '."0xabc" | [.span, .trail]' "$tmp/omasizer-layouts.json") == '[[2,3],[2]]' ]] || { echo "uneven trail: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }
AT=12,68 SIZE=1896,1120 expect "${quarter}12, y = 650 })" --grow left "$uspec"
[[ $(jq -c '."0xabc" | [.span, .trail]' "$tmp/omasizer-layouts.json") == '[[2,2],null]' ]] || { echo "uneven span: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }
# Placed from the menu, a span has no trail, and a trail out of the layout is ignored.
expect "$all_thirds" --layout "$uneven" --span 2 3
[[ $(jq -c '."0xabc".trail' "$tmp/omasizer-layouts.json") == null ]] || { echo "menu span kept a trail" >&2; exit 1; }
echo '{"0xabc":{"zones":'"$uneven"',"span":[2,3],"stableId":"18000012","trail":[9]}}' >"$tmp/omasizer-layouts.json"
AT=12,68 SIZE=1896,1120 expect "$left" --grow left "$uspec"
# A move leaves no trail behind.
[[ $(jq -c '."0xabc" | [.span, .trail]' "$tmp/omasizer-layouts.json") == '[[2,1],[3]]' ]] || { echo "grow trail: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }
AT=12,68 SIZE=941,1120 expect "$right" --move right "$uspec"
[[ $(jq -c '."0xabc".trail' "$tmp/omasizer-layouts.json") == null ]] || { echo "move kept a trail" >&2; exit 1; }
# A single zone moves into a zone that covers part of it, as in 1.3: here, out of the full screen.
whole='[[0,0,1,1],[0.5,0,0.5,1]]'
expect "$all_thirds" --layout "$whole" --span 0 0
AT=12,68 SIZE=1896,1120 expect "$right" --move right '{"layouts":['"$whole"'],"starred":0}'

# Reflow: placed from another layout, the other windows in zones follow it into that layout.
# Each line is a window and what was dispatched for it, in order.
moved() {
  : >"$LOG"
  "$root/bin/omasizer" "$@"
  moved_log
}
moved_log() {
  sed -nE -e 's/^hl\.dsp\.window\.(resize|move)\(\{ window = "address:(0x[0-9a-f]+)", x = (-?[0-9]+), y = (-?[0-9]+) \}\)$/\2 \1 \3,\4/p' \
    -e 's/^hl\.dsp\.window\.alter_zorder\(\{ mode = "top", window = "address:(0x[0-9a-f]+)" \}\)$/\1 raise/p' \
    -e 's/^minimize (0x[0-9a-f]+)$/\1 minimize/p' "$LOG"
}
expect_moved() {
  local got
  got=$(moved "${@:2}")
  [[ $got == "$1" ]] || { printf 'omasizer %s\nexpected:\n%s\ngot:\n%s\n' "${*:2}" "$1" "$got" >&2; exit 1; }
}
# A floating window with a titlebar: address, x, y, width, height, its workspace (1 unless
# given), and "floated" for a window Omarchy's floating mode floated.
# The focused window, 0xabc, has the stableId activewindow gives it.
sid() { [[ $1 == 0xabc ]] && echo 18000012 || echo "sid$1"; }
win() {
  printf '{"address":"%s","stableId":"%s","floating":true,"fullscreen":0,"mapped":true,"hidden":false,"pinned":false,"monitor":0,"workspace":{"id":%s},"at":[%s,%s],"size":[%s,%s],"tags":["omarchy-floating-workspace"%s]}' \
    "$1" "$(sid "$1")" "${6:-1}" "$2" "$3" "$4" "$5" "$([[ ${7:-} == floated ]] && echo ',"omarchy-mode-floated"')"
}
# What OmaSizer remembers for a window: placed in zone $3 of layout $2.
note() { printf '"%s":{"zones":%s,"span":[%s,%s],"stableId":"%s"}' "$1" "$2" "$3" "$3" "$(sid "$1")"; }
reflow_on() { echo '{"plugins":[{"id":"omasizer","reflow":true}]}' >"$tmp/omarchy/shell.json"; }
rm -f "$tmp/omasizer-layouts.json" "$tmp/omasizer-restore.json"

# Halves to thirds: the window in the right half takes the free third nearest it, and moves
# first. One on another workspace stays.
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(win 0x789 967 68 941 1120 2)]"
echo "{$(note 0xdef "$halves" 1),$(note 0x789 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
reflow_on
AT=12,68 SIZE=941,1120 expect_moved $'0xdef resize 624,1120\n0xdef move 1284,68\n0xabc resize 624,1120\n0xabc move 12,68\n0xabc raise' --layout "$thirds" --span 0 0
[[ $(jq -c '."0xdef" | [.zones, .span]' "$tmp/omasizer-layouts.json") == "[$thirds,[2,2]]" ]] || { echo "reflow memory: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }
[[ $(grep -c 'hl.dsp.focus' "$LOG") == 1 ]] && grep -q 'hl.dsp.focus({ window = "address:0xabc" })' "$LOG" || { echo "reflow focused: $(grep 'hl.dsp.focus' "$LOG")" >&2; exit 1; }
# Off, the default, only the window itself moves.
echo "{$(note 0xdef "$halves" 1)}" >"$tmp/omasizer-layouts.json"
rm "$tmp/omarchy/shell.json"
AT=12,68 SIZE=941,1120 expect_moved $'0xabc resize 624,1120\n0xabc move 12,68\n0xabc raise' --layout "$thirds" --span 0 0

# Thirds to halves, more windows than free zones: the nearest takes the free half, and the
# one left over shares the nearest half the window didn't take.
export CLIENTS="[$(win 0xabc 12 68 624 1120),$(win 0xdef 650 68 619 1120),$(win 0x123 1284 68 624 1120)]"
echo "{$(note 0xdef "$thirds" 1),$(note 0x123 "$thirds" 2)}" >"$tmp/omasizer-layouts.json"
reflow_on
AT=12,68 SIZE=624,1120 expect_moved $'0x123 resize 941,1120\n0x123 move 967,68\n0xdef resize 941,1120\n0xdef move 967,68\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --layout "$halves" --span 0 0
# A window that covers the whole layout leaves the others where they are.
echo "{$(note 0xdef "$thirds" 1),$(note 0x123 "$thirds" 2)}" >"$tmp/omasizer-layouts.json"
AT=12,68 SIZE=624,1120 expect_moved $'0xabc resize 1896,1120\n0xabc move 12,68\n0xabc raise' --layout '[[0,0,1,1]]' --span 0 0

# A window already on the layout keeps its zone, which is not free; a window moved by hand
# since it was placed, and one never placed, stay where they are unless the floating mode
# floated them: dialogs and apps that float on their own are not pulled into zones.
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 1284 68 624 1120),$(win 0x123 967 68 941 1120),$(win 0x456 100 100 500 300),$(win 0x457 200 200 500 300)]"
echo "{$(note 0xdef "$thirds" 2),$(note 0x123 "$halves" 1),$(note 0x456 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
AT=12,68 SIZE=941,1120 expect_moved $'0x123 resize 619,1120\n0x123 move 650,68\n0xabc resize 624,1120\n0xabc move 12,68\n0xabc raise' --layout "$thirds" --span 0 0
# The arrow keys reflow too: a free window moves into the nearest zone of the starred layout.
# A window that fills a zone of it keeps that zone, placed by OmaSizer or not.
echo "{$(note 0x123 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
AT=100,100 SIZE=300,300 expect_moved $'0x123 resize 619,1120\n0x123 move 650,68\n0xabc resize 624,1120\n0xabc move 12,68\n0xabc raise' --move right "$tspec"
# A window the floating mode floated follows too, placed or not: here one stacked a few
# pixels off the left half takes the middle third, and the right half's window the right one.
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120 1 floated),$(win 0x999 9 69 941 1120 1 floated)]"
echo "{$(note 0xdef "$halves" 1)}" >"$tmp/omasizer-layouts.json"
AT=12,68 SIZE=941,1120 expect_moved $'0xdef resize 624,1120\n0xdef move 1284,68\n0x999 resize 619,1120\n0x999 move 650,68\n0xabc resize 624,1120\n0xabc move 12,68\n0xabc raise' --layout "$thirds" --span 0 0
# Picked again from the menu, the layout the window is already on is applied again: a
# window dragged out of its zone comes back into the free one.
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 400 300 900 700 1 floated)]"
echo '{"0xabc":{"zones":'"$halves"',"span":[0,0],"stableId":"18000012"},'"$(note 0xdef "$halves" 1)}" >"$tmp/omasizer-layouts.json"
AT=12,68 SIZE=941,1120 expect_moved $'0xdef resize 941,1120\n0xdef move 967,68\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --layout "$halves" --span 0 0
# An arrow key moving within the layout it is already on reflows nothing.
export CLIENTS="[$(win 0xabc 12 68 624 1120),$(win 0x999 300 300 500 400 1 floated)]"
echo '{"0xabc":{"zones":'"$thirds"',"span":[0,0],"stableId":"18000012"}}' >"$tmp/omasizer-layouts.json"
AT=12,68 SIZE=624,1120 expect_moved $'0xabc resize 619,1120\n0xabc move 650,68\n0xabc raise' --move right "$tspec"

# Settle: a window back from the dock drops into the free zone of its workspace's layout
# nearest where it came back, the layout most windows there are in. It takes no focus.
export CLIENTS="[$(win 0xdef 12 68 624 1120),$(win 0x123 1284 68 624 1120),$(win 0x456 967 68 941 1120),$(win 0x999 300 300 500 400 1 floated)]"
echo "{$(note 0xdef "$thirds" 0),$(note 0x123 "$thirds" 2),$(note 0x456 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
expect_moved $'0x999 resize 619,1120\n0x999 move 650,68' --settle 999
[[ $(grep -c 'hl.dsp.focus' "$LOG") == 0 ]] || { echo "settle took focus" >&2; exit 1; }
[[ $(jq -c '."0x999" | [.zones, .span]' "$tmp/omasizer-layouts.json") == "[$thirds,[1,1]]" ]] || { echo "settle memory: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }
# Off, it stays where it came back.
rm "$tmp/omarchy/shell.json"
expect_moved "" --settle 0x999
reflow_on
# Two layouts with as many windows each: the one used most recently wins.
export CLIENTS="[$(win 0xdef 12 68 624 1120 | jq -c '.focusHistoryID = 3'),$(win 0x456 967 68 941 1120 | jq -c '.focusHistoryID = 1'),$(win 0x999 300 300 500 400 1 floated)]"
echo "{$(note 0xdef "$thirds" 0),$(note 0x456 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
expect_moved $'0x999 resize 941,1120\n0x999 move 12,68' --settle 0x999
# With no zone free, it shares the nearest one.
export CLIENTS="[$(win 0xdef 12 68 941 1120),$(win 0x456 967 68 941 1120),$(win 0x999 1500 300 400 400 1 floated)]"
echo "{$(note 0xdef "$halves" 0),$(note 0x456 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
expect_moved $'0x999 resize 941,1120\n0x999 move 967,68' --settle 0x999
# A dialog, or a window on a workspace where nothing is in a zone, stays put.
export CLIENTS="[$(win 0xdef 12 68 941 1120),$(win 0x999 300 300 500 400)]"
echo "{$(note 0xdef "$halves" 0)}" >"$tmp/omasizer-layouts.json"
expect_moved "" --settle 0x999
export CLIENTS="[$(win 0xdef 100 100 941 1120),$(win 0x999 300 300 500 400 1 floated)]"
expect_moved "" --settle 0x999

# Fill: a window that has just opened takes the free zone nearest it, and takes no focus.
export CLIENTS="[$(win 0xdef 12 68 624 1120),$(win 0x123 1284 68 624 1120),$(win 0x999 710 220 500 400 1 floated)]"
echo "{$(note 0xdef "$thirds" 0),$(note 0x123 "$thirds" 2)}" >"$tmp/omasizer-layouts.json"
expect_moved $'0x999 resize 619,1120\n0x999 move 650,68' --fill 999
[[ $(grep -c 'hl.dsp.focus' "$LOG") == 0 ]] || { echo "fill took focus" >&2; exit 1; }
# With every zone taken it stays where it opened, unlike a window back from the dock.
export CLIENTS="[$(win 0xdef 12 68 941 1120),$(win 0x456 967 68 941 1120),$(win 0x999 710 220 500 400 1 floated)]"
echo "{$(note 0xdef "$halves" 0),$(note 0x456 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
expect_moved "" --fill 0x999
# A dialog stays put, and nothing fills with reflow off.
export CLIENTS="[$(win 0xdef 12 68 941 1120),$(win 0x999 710 220 500 400)]"
echo "{$(note 0xdef "$halves" 0)}" >"$tmp/omasizer-layouts.json"
expect_moved "" --fill 0x999
export CLIENTS="[$(win 0xdef 12 68 941 1120),$(win 0x999 710 220 500 400 1 floated)]"
rm "$tmp/omarchy/shell.json"
expect_moved "" --fill 0x999
reflow_on
expect_moved $'0x999 resize 941,1120\n0x999 move 967,68' --fill 0x999

# When zones run out: the window left over stacks (above), cascades one titlebar and its
# borders (34 px) lower per window above it, raised, or goes to the dock. The dock's helper is
# stubbed: it notes the window it was given.
printf '#!/bin/bash\necho "minimize $1" >>"$LOG"\n' >"$tmp/omarchy-hyprland-window-minimize"
chmod +x "$tmp/omarchy-hyprland-window-minimize"
overflow() { echo '{"plugins":[{"id":"omasizer","reflow":true,"overflow":"'"$1"'"}]}' >"$tmp/omarchy/shell.json"; }
export CLIENTS="[$(win 0xabc 12 68 624 1120),$(win 0xdef 650 68 619 1120),$(win 0x123 1284 68 624 1120)]"
echo "{$(note 0xdef "$thirds" 1),$(note 0x123 "$thirds" 2)}" >"$tmp/omasizer-layouts.json"
overflow cascade
AT=12,68 SIZE=624,1120 expect_moved $'0x123 resize 941,1120\n0x123 move 967,68\n0xdef resize 941,1086\n0xdef move 967,102\n0xdef raise\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --layout "$halves" --span 0 0
echo "{$(note 0xdef "$thirds" 1),$(note 0x123 "$thirds" 2)}" >"$tmp/omasizer-layouts.json"
overflow minimize
AT=12,68 SIZE=624,1120 expect_moved $'0x123 resize 941,1120\n0x123 move 967,68\n0xdef minimize\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --layout "$halves" --span 0 0
# Back from the dock with no zone free: it cascades under the windows there, a cascaded one
# counting too, or takes the zone and sends its window to the dock, and takes focus back.
export CLIENTS="[$(win 0xdef 12 68 941 1120),$(win 0x456 967 68 941 1120),$(win 0x999 1500 300 400 400 1 floated)]"
echo "{$(note 0xdef "$halves" 0),$(note 0x456 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
overflow cascade
expect_moved $'0x999 resize 941,1086\n0x999 move 967,102\n0x999 raise' --settle 0x999
export CLIENTS="[$(win 0xdef 12 68 941 1120),$(win 0x456 967 68 941 1120),$(win 0x777 967 102 941 1086),$(win 0x999 1500 300 400 400 1 floated)]"
echo "{$(note 0xdef "$halves" 0),$(note 0x456 "$halves" 1),$(note 0x777 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
expect_moved $'0x999 resize 941,1052\n0x999 move 967,136\n0x999 raise' --settle 0x999
export CLIENTS="[$(win 0xdef 12 68 941 1120),$(win 0x456 967 68 941 1120),$(win 0x999 1500 300 400 400 1 floated)]"
echo "{$(note 0xdef "$halves" 0),$(note 0x456 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
overflow minimize
expect_moved $'0x456 minimize\n0x999 resize 941,1120\n0x999 move 967,68\n0x999 raise' --settle 0x999
grep -q 'hl.dsp.focus({ window = "address:0x999" })' "$LOG" || { echo "settle didn't take focus back" >&2; exit 1; }
# A new window still only fills a free zone, whatever the setting.
expect_moved "" --fill 0x999

# Choosing which windows go where (--assist): asked, the window goes alone into its zone, and
# the choice comes out as one line of JSON, the windows most recently focused first.
# Thirds to halves with three windows: two would follow and one half is free, so "crowded" asks.
plan() { : >"$LOG"; "$root/bin/omasizer" "$@"; }
export CLIENTS="$(jq -c '.[0].focusHistoryID = 0 | .[1].focusHistoryID = 2 | .[2].focusHistoryID = 1' <<<"[$(win 0xabc 12 68 624 1120),$(win 0xdef 650 68 619 1120),$(win 0x123 1284 68 624 1120)]")"
echo "{$(note 0xdef "$thirds" 1),$(note 0x123 "$thirds" 2)}" >"$tmp/omasizer-layouts.json"
overflow minimize
got=$(AT=12,68 SIZE=624,1120 plan --assist crowded --layout "$halves" --span 0 0)
[[ $(jq -c '[.monitor, .window, .free, .zones, [.windows[].address]]' <<<"$got") == '["","0xabc",[1],[[10,36,945,1154],[965,36,945,1154]],["0x123","0xdef"]]' ]] \
  || { echo "assist plan: $got" >&2; exit 1; }
[[ $(jq -c '[.windows[] | [.width, .height]]' <<<"$got") == '[[624,1120],[619,1120]]' ]] || { echo "assist sizes: $got" >&2; exit 1; }
[[ $(moved_log) == $'0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' ]] || { echo "assist moved: $(moved_log)" >&2; exit 1; }
# Two windows into thirds leave room for both: crowded doesn't ask, and reflow does what it
# always does (here off, so nothing else moves); "always" asks.
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120)]"
echo "{$(note 0xdef "$halves" 1)}" >"$tmp/omasizer-layouts.json"
rm "$tmp/omarchy/shell.json"
[[ -z $(AT=12,68 SIZE=941,1120 plan --assist crowded --layout "$thirds" --span 0 0) ]] || { echo "crowded asked with room to spare" >&2; exit 1; }
[[ $(moved_log) == $'0xabc resize 624,1120\n0xabc move 12,68\n0xabc raise' ]] || { echo "crowded moved: $(moved_log)" >&2; exit 1; }
reflow_on
[[ -z $(AT=12,68 SIZE=941,1120 plan --assist crowded --layout "$thirds" --span 0 0) ]] || { echo "crowded asked with room to spare" >&2; exit 1; }
[[ $(moved_log) == $'0xdef resize 624,1120\n0xdef move 1284,68\n0xabc resize 624,1120\n0xabc move 12,68\n0xabc raise' ]] || { echo "crowded reflow: $(moved_log)" >&2; exit 1; }
echo "{$(note 0xdef "$halves" 1)}" >"$tmp/omasizer-layouts.json"
got=$(AT=12,68 SIZE=941,1120 plan --assist always --layout "$thirds" --span 0 0)
[[ $(jq -c '[.free, [.windows[].address]]' <<<"$got") == '[[1,2],["0xdef"]]' ]] || { echo "always plan: $got" >&2; exit 1; }
# A window already in a zone of the layout is offered too, with that zone, and counts: halves
# with one window in the other half and one floating is crowded.
export CLIENTS="$(jq -c '.[1].focusHistoryID = 2 | .[2].focusHistoryID = 1' <<<"[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(win 0x123 300 300 500 400 1 floated)]")"
echo "{$(note 0xdef "$halves" 1)}" >"$tmp/omasizer-layouts.json"
got=$(AT=12,68 SIZE=941,1120 plan --assist crowded --layout "$halves" --span 0 0)
[[ $(jq -c '[.free, [.windows[] | [.address, .zone]]]' <<<"$got") == '[[1],[["0x123",null],["0xdef",1]]]' ]] || { echo "kept window plan: $got" >&2; exit 1; }
[[ $(moved_log) == $'0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' ]] || { echo "kept window moved: $(moved_log)" >&2; exit 1; }
# A window kept across two quadrants takes both: two more windows for the one quadrant left
# is crowded, though three windows don't outnumber the three quadrants to fill.
export CLIENTS="[$(win 0xabc 12 68 941 538),$(win 0xdef 967 68 941 1120),$(win 0x123 300 300 500 400 1 floated),$(win 0x456 400 400 500 400 1 floated)]"
echo '{"0xdef":{"zones":'"$quads"',"span":[1,3],"stableId":"sid0xdef"}}' >"$tmp/omasizer-layouts.json"
got=$(AT=12,68 SIZE=941,538 plan --assist crowded --layout "$quads" --span 0 0)
[[ $(jq -c '[.free, [.windows[] | [.address, .zone]]]' <<<"$got") == '[[1,2,3],[["0xdef",1],["0x123",null],["0x456",null]]]' ]] || { echo "span crowded plan: $got" >&2; exit 1; }
# A window that closes while the choice is made ready isn't offered; with none left, nothing is asked.
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(win 0x123 300 300 500 400 1 floated)]"
got=$(AT=12,68 SIZE=941,1120 CLOSED=0x123 plan --assist always --layout "$halves" --span 0 0)
[[ $(jq -c '[.windows[].address]' <<<"$got") == '["0xdef"]' ]] || { echo "a closed window offered: $got" >&2; exit 1; }
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0x123 300 300 500 400 1 floated)]"
[[ -z $(AT=12,68 SIZE=941,1120 CLOSED=0x123 plan --assist always --layout "$halves" --span 0 0) ]] || { echo "asked with every window closed" >&2; exit 1; }
# Nor when the window placed has closed, and its address gone to another.
export CLIENTS="$(jq -c '.[0].stableId = "18000099"' <<<"[$(win 0xabc 12 68 941 1120),$(win 0x123 300 300 500 400 1 floated)]")"
[[ -z $(AT=12,68 SIZE=941,1120 plan --assist always --layout "$halves" --span 0 0) ]] || { echo "asked around a closed window" >&2; exit 1; }
# Once chosen (--chosen), only the chosen window keeps the zone: the one that was there and
# wasn't chosen goes where the overflow setting says, like any other left over.
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(win 0x123 967 68 941 1120 1 floated)]"
echo '{"0xabc":{"zones":'"$halves"',"span":[0,0],"stableId":"18000012"},'"$(note 0xdef "$halves" 1),$(note 0x123 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
echo '{"plugins":[{"id":"omasizer","overflow":"minimize"}]}' >"$tmp/omarchy/shell.json"
AT=12,68 SIZE=941,1120 expect_moved $'0xdef minimize\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --reflow --chosen '["0x123"]' --layout "$halves" --span 0 0
rm "$tmp/omarchy/shell.json"
# A chosen window too big for its zone keeps it all the same.
echo '{"0xabc":{"zones":'"$halves"',"span":[0,0],"stableId":"18000012"},'"$(note 0xdef "$halves" 1),$(note 0x123 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
echo '{"plugins":[{"id":"omasizer","overflow":"minimize"}]}' >"$tmp/omarchy/shell.json"
CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(win 0x123 967 68 980 1120 1 floated)]" AT=12,68 SIZE=941,1120 \
  expect_moved $'0xdef minimize\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --reflow --chosen '["0x123"]' --layout "$halves" --span 0 0
# Also one the floating mode didn't float.
echo '{"0xabc":{"zones":'"$halves"',"span":[0,0],"stableId":"18000012"},'"$(note 0xdef "$halves" 1),$(note 0x123 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(win 0x123 967 68 980 1120)]" AT=12,68 SIZE=941,1120 \
  expect_moved $'0xdef minimize\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --reflow --chosen '["0x123"]' --layout "$halves" --span 0 0
# Also one that was offered for sitting in a zone, though OmaSizer never placed it.
echo '{"0xabc":{"zones":'"$halves"',"span":[0,0],"stableId":"18000012"},'"$(note 0x123 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
echo '{"plugins":[{"id":"omasizer","overflow":"minimize"}]}' >"$tmp/omarchy/shell.json"
AT=12,68 SIZE=941,1120 expect_moved $'0xdef minimize\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --reflow --chosen '["0x123"]' --layout "$halves" --span 0 0
rm "$tmp/omarchy/shell.json"
# One that opened while the user chose wasn't offered, and is left be.
echo '{"0xabc":{"zones":'"$halves"',"span":[0,0],"stableId":"18000012"},'"$(note 0xdef "$halves" 1),$(note 0x123 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
echo '{"plugins":[{"id":"omasizer","overflow":"minimize"}]}' >"$tmp/omarchy/shell.json"
CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(win 0x123 967 68 941 1120),$(win 0x777 300 300 500 400 1 floated)]" AT=12,68 SIZE=941,1120 \
  expect_moved $'0xdef minimize\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --reflow --chosen '["0x123"]' --offered '[["0x123","sid0x123"],["0xdef","sid0xdef"]]' --layout "$halves" --span 0 0
# Nor one that got the address of a window that closed meanwhile.
CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(win 0x123 967 68 941 1120)]" AT=12,68 SIZE=941,1120 \
  expect_moved $'0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --reflow --chosen '["0x123"]' --offered '[["0x123","sid0x123"],["0xdef","1800beef"]]' --layout "$halves" --span 0 0
rm "$tmp/omarchy/shell.json"
# On a named workspace, which the dock takes no window from, one left over is stacked instead.
echo '{"0xabc":{"zones":'"$halves"',"span":[0,0],"stableId":"18000012"},'"$(note 0xdef "$halves" 1),$(note 0x123 "$halves" 1)}" >"$tmp/omasizer-layouts.json"
echo '{"plugins":[{"id":"omasizer","overflow":"minimize"}]}' >"$tmp/omarchy/shell.json"
named=$(jq -c 'map(.workspace = { id: -1337, name: "mail" })' <<<"[$(win 0xabc 12 68 941 1120),$(win 0xdef 300 300 500 400 1 floated),$(win 0x123 967 68 941 1120)]")
got=$(CLIENTS=$named moved --reflow --chosen '["0x123"]' --offered '[["0x123","sid0x123"],["0xdef","sid0xdef"]]' --layout "$halves" --span 0 0 0xabc)
[[ $got != *minimize* && $got == *'0xdef resize 941,1120'* ]] || { echo "left over on a named workspace: $got" >&2; exit 1; }
rm "$tmp/omarchy/shell.json"
# Nor does the placed window, moved to another zone meanwhile, swap with one that wasn't offered.
echo '{"0xabc":{"zones":'"$halves"',"span":[0,0],"stableId":"18000012"},'"$(note 0x777 "$halves" 0)}" >"$tmp/omasizer-layouts.json"
CLIENTS="[$(win 0xabc 967 68 941 1120),$(win 0x777 12 68 941 1120)]" AT=967,68 SIZE=941,1120 \
  expect_moved $'0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --reflow --chosen '["0x123"]' --offered '[["0x123","sid0x123"]]' --layout "$halves" --span 0 0
# Nothing could follow, or no zone is free: nothing to ask.
export CLIENTS="[$(win 0xabc 12 68 941 1120)]"
[[ -z $(AT=12,68 SIZE=941,1120 plan --assist always --layout "$thirds" --span 0 0) ]] || { echo "asked with no window to choose" >&2; exit 1; }
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120)]"
echo "{$(note 0xdef "$halves" 1)}" >"$tmp/omasizer-layouts.json"
[[ -z $(AT=12,68 SIZE=941,1120 plan --assist always --layout '[[0,0,1,1]]' --span 0 0) ]] || { echo "asked with no free zone" >&2; exit 1; }
# A chosen window (--alone) goes into its zone, raised, swapping, reflowing and focusing nothing.
export CLIENTS="[$(win 0xabc 12 68 624 1120),$(win 0xdef 650 68 619 1120),$(win 0x123 300 300 500 400 1 floated)]"
echo '{"0xabc":{"zones":'"$thirds"',"span":[0,0],"stableId":"18000012"},'"$(note 0xdef "$thirds" 1)}" >"$tmp/omasizer-layouts.json"
expect_moved $'0x123 resize 619,1120\n0x123 move 650,68\n0x123 raise' --alone --layout "$thirds" --span 1 1 0x123
[[ $(grep -c 'hl.dsp.focus' "$LOG") == 0 ]] || { echo "a chosen window took focus" >&2; exit 1; }
# After the choosing, --reflow sends the windows left over where the overflow setting says,
# reflow on or off; the chosen ones keep their zones.
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(win 0x123 300 300 500 400 1 floated)]"
echo '{"0xabc":{"zones":'"$halves"',"span":[0,0],"stableId":"18000012"},'"$(note 0xdef "$halves" 1)}" >"$tmp/omasizer-layouts.json"
echo '{"plugins":[{"id":"omasizer","overflow":"minimize"}]}' >"$tmp/omarchy/shell.json"
AT=12,68 SIZE=941,1120 expect_moved $'0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --layout "$halves" --span 0 0
[[ $(grep -c minimize "$LOG") == 0 ]] || { echo "reflow off sent a window to the dock" >&2; exit 1; }
AT=12,68 SIZE=941,1120 expect_moved $'0x123 minimize\n0xabc resize 941,1120\n0xabc move 12,68\n0xabc raise' --reflow --layout "$halves" --span 0 0
# With --minimized, the windows minimized from this workspace are offered too, after the others,
# and count as windows that could follow; one minimized from another workspace is not.
parked() { jq -c --arg from "$2" '.workspace = { id: -98, name: "special:minimized" } | .tags += ["omarchy-minimized-from-" + $from]' <<<"$(win "$1" 300 300 500 400)"; }
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(parked 0x555 1),$(parked 0x666 2)]"
rm -f "$tmp/omasizer-layouts.json" "$tmp/omarchy/shell.json"
[[ -z $(AT=12,68 SIZE=941,1120 plan --assist always --layout "$halves" --span 0 0) ]] || { echo "offered a minimized window unasked" >&2; exit 1; }
got=$(AT=12,68 SIZE=941,1120 plan --assist always --minimized --layout "$halves" --span 0 0)
[[ $(jq -c '[.free, [.windows[] | [.address, .minimized]]]' <<<"$got") == '[[1],[["0x555",true]]]' ]] || { echo "minimized plan: $got" >&2; exit 1; }
# Halves to thirds: one window and two minimized ones for two free thirds is crowded.
export CLIENTS="[$(win 0xabc 12 68 941 1120),$(win 0xdef 967 68 941 1120),$(parked 0x555 1),$(parked 0x557 1),$(parked 0x666 2)]"
echo "{$(note 0xdef "$halves" 1)}" >"$tmp/omasizer-layouts.json"
[[ -z $(AT=12,68 SIZE=941,1120 plan --assist crowded --layout "$thirds" --span 0 0) ]] || { echo "crowded counted a minimized window unasked" >&2; exit 1; }
got=$(AT=12,68 SIZE=941,1120 plan --assist crowded --minimized --layout "$thirds" --span 0 0)
[[ $(jq -c '[.free, [.windows[] | [.address, .minimized]]]' <<<"$got") == '[[1,2],[["0xdef",false],["0x555",true],["0x557",true]]]' ]] || { echo "crowded minimized plan: $got" >&2; exit 1; }
# A minimized window chosen for a zone comes back to the workspace it was minimized from first.
expect_moved $'0x555 resize 941,1120\n0x555 move 967,68\n0x555 raise' --alone --layout "$halves" --span 1 1 0x555
[[ $(head -1 "$LOG") == 'hl.dsp.window.move({ window = "address:0x555", workspace = "1", follow = false })' ]] || { echo "not brought back: $(head -1 "$LOG")" >&2; exit 1; }
# Its note holds where it was, for Restore, and its layout is remembered; also over a note made before.
minimized_notes() { jq -c '."0x555" | [.box, .placed]' "$tmp/omasizer-restore.json"; jq -c '."0x555".span' "$tmp/omasizer-layouts.json"; }
rm -f "$tmp/omasizer-restore.json" "$tmp/omasizer-layouts.json"
run --alone --layout "$halves" --span 1 1 0x555 >/dev/null
[[ $(minimized_notes) == $'[[300,300,500,400],[300,300,500,400]]\n[1,1]' ]] || { echo "minimized notes: $(minimized_notes)" >&2; exit 1; }
rm -f "$tmp/omasizer-layouts.json"
run --alone --layout "$halves" --span 1 1 0x555 >/dev/null
[[ $(minimized_notes) == $'[[300,300,500,400],[300,300,500,400]]\n[1,1]' ]] || { echo "minimized notes, noted before: $(minimized_notes)" >&2; exit 1; }
# --monitor: dropped on another screen's snap bar, the window goes to the workspace shown there first;
# on its own screen, it stays.
export MONITORS='[{"id":0,"name":"DP-1","x":0,"y":0,"width":3200,"height":2000,"scale":1.6666666,"transform":0,"reserved":[0,26,0,0],"activeWorkspace":{"id":1}},{"id":1,"name":"DP-2","x":1920,"y":0,"width":1920,"height":1080,"scale":1,"transform":0,"reserved":[0,26,0,0],"activeWorkspace":{"id":4}}]'
sent() { "$root/bin/omasizer" "$@" >/dev/null; grep -c 'workspace = "4"' "$LOG" || true; }
: >"$LOG"; [[ $(sent --from 12,68,941,538 --monitor DP-2 --layout "$halves" --span 0 0 0xdef) == 1 ]] || { echo "not sent to the other screen" >&2; exit 1; }
[[ $(jq -c '."0xdef".box' "$tmp/omasizer-restore.json") == '[12,68,941,538]' ]] || { echo "sent to the other screen, noted $(jq -c '."0xdef".box' "$tmp/omasizer-restore.json")" >&2; exit 1; }
: >"$LOG"; [[ $(sent --monitor DP-1 --layout "$halves" --span 0 0 0xdef) == 0 ]] || { echo "sent off its own screen" >&2; exit 1; }
# A screen that isn't there, or shows a named workspace, changes nothing: it is not placed on its own instead.
: >"$LOG"; "$root/bin/omasizer" --monitor DP-9 --layout "$halves" --span 0 0 0xdef >/dev/null 2>&1 && { echo "a missing screen was a success" >&2; exit 1; }
MONITORS="$(jq -c '.[1].activeWorkspace.id = -1337' <<<"$MONITORS")" "$root/bin/omasizer" --monitor DP-2 --layout "$halves" --span 0 0 0xdef >/dev/null 2>&1 && { echo "a named workspace was a success" >&2; exit 1; }
[[ ! -s $LOG ]] || { echo "placed off the screen asked for: $(cat "$LOG")" >&2; exit 1; }
# Restored, a window goes back to the screen its old place is on; on that screen already, it stays on its workspace.
restored() { "$root/bin/omasizer" --restore 0xdef; grep -c 'workspace = "'"$1"'"' "$LOG" || true; }
saved_clients=$CLIENTS
export CLIENTS="[$(win 0xdef 2000 300 500 400 | jq -c '.monitor = 1 | .workspace.id = 4')]"
back() { echo '{"0xdef":{"box":['"$1"',500,400],"floating":true,"fullscreen":0,"stableId":"'"$(jq -r '.[0].stableId' <<<"$CLIENTS")"'","placed":[2000,300,500,400]}}' >"$tmp/omasizer-restore.json"; }
back 100,100; : >"$LOG"; [[ $(restored 1) == 1 ]] || { echo "not restored to its old screen" >&2; exit 1; }
back 2500,100; : >"$LOG"; [[ $(restored '[0-9]*') == 0 ]] || { echo "restored off its own screen" >&2; exit 1; }
# With its workspace noted, it goes back to that one, though the screen shows another now; one Hyprland
# dropped meanwhile comes back on the window's screen, so it is sent to its own. One that is on another
# screen by now is not followed there.
back_ws() { back 100,100; jq -c '."0xdef".workspace = 7' "$tmp/omasizer-restore.json" >"$tmp/n" && mv "$tmp/n" "$tmp/omasizer-restore.json"; : >"$LOG"; "$root/bin/omasizer" --restore 0xdef; sed -nE 's/.*workspace = ("[0-9]+").*(follow|monitor) = ("?[A-Za-z0-9-]+"?).*/\1 \3/p' "$LOG"; }
got=$(WORKSPACES='[{"id":7,"monitor":"DP-1"}]' back_ws); [[ $got == '"7" false' ]] || { echo "not restored to its workspace: $got" >&2; exit 1; }
got=$(back_ws); [[ $got == $'"7" false\n"7" "DP-1"' ]] || { echo "a dropped workspace not remade on its screen: $got" >&2; exit 1; }
got=$(WORKSPACES='[{"id":7,"monitor":"DP-2"}]' back_ws); [[ $got == '"1" false' ]] || { echo "restored to a workspace on another screen: $got" >&2; exit 1; }
# A window that doesn't arrive is left alone, and keeps its note.
got=$(STUCK=1 back_ws 2>/dev/null) || true
[[ $(grep -c 'resize\|x = ' "$LOG") == 0 && $(jq -c '."0xdef".box' "$tmp/omasizer-restore.json") == '[100,100,500,400]' ]] || { echo "restored on the wrong screen: $(cat "$LOG")" >&2; exit 1; }
: >"$LOG"; STUCK=1 "$root/bin/omasizer" --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null 2>&1 && { echo "a window that never arrived was a success" >&2; exit 1; }
[[ $(grep -c 'resize\|x = ' "$LOG") == 0 ]] || { echo "placed on the wrong screen: $(cat "$LOG")" >&2; exit 1; }
# Arrived, it takes the zone of that screen, and its note has the workspace it left, or the one --from gives.
rm -f "$tmp/omasizer-restore.json"; : >"$LOG"; "$root/bin/omasizer" --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null
grep -q 'x = 12, y = 68' "$LOG" || { echo "not placed on the other screen: $(cat "$LOG")" >&2; exit 1; }
[[ $(jq -c '."0xdef" | [.box, .workspace]' "$tmp/omasizer-restore.json") == '[[2000,300,500,400],4]' ]] || { echo "origin: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
rm -f "$tmp/omasizer-restore.json"; : >"$LOG"; "$root/bin/omasizer" --from 2100,300,500,400,9 --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null
[[ $(jq -c '."0xdef" | [.box, .workspace]' "$tmp/omasizer-restore.json") == '[[2100,300,500,400],9]' ]] || { echo "dragged origin: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
"$root/bin/omasizer" --from 2100,300,500,400,-1337 --layout "$halves" --span 0 0 0xdef >/dev/null || { echo "a named workspace refused" >&2; exit 1; }
# A tiled one is noted where it sat in the tiling it left, not in the one it arrives in.
saved=$CLIENTS; export CLIENTS="$(jq -c '.[0].floating = false' <<<"$CLIENTS")"
rm -f "$tmp/omasizer-restore.json"; : >"$LOG"; WORKSPACES='[{"id":4,"tiledLayout":"dwindle"},{"id":1,"tiledLayout":"dwindle"}]' "$root/bin/omasizer" --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null
[[ $(jq -c '."0xdef".tiled | [.workspace, .box]' "$tmp/omasizer-restore.json") == '[4,[2000,300,500,400]]' ]] || { echo "tiled origin: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
# If that can't be read there, its screen and workspace are still the ones it left.
for as in 1 0; do
  rm -f "$tmp/omasizer-restore.json" "$tmp/asked"; : >"$LOG"; FAILAS=$as FAILONCE="$tmp/asked" "$root/bin/omasizer" --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null
  [[ $(jq -c '."0xdef" | [.workspace, .tiled.workspace, .tiled.monitor]' "$tmp/omasizer-restore.json") == '[4,4,"DP-2"]' ]] || { echo "tiled origin unread ($as): $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
done
# --expect: only the same window on the same workspace is moved.
export CLIENTS="$(jq -c '.[0].stableId = "18000020"' <<<"$saved")"
kept() { : >"$LOG"; "$root/bin/omasizer" --expect "$1" --alone --layout "$halves" --span 1 1 0xdef >/dev/null 2>&1 || true; grep -c . "$LOG" || true; }
[[ $(kept 18000020,4) != 0 ]] || { echo "the expected window was left alone" >&2; exit 1; }
[[ $(kept 18000021,4) == 0 && $(kept 18000020,1) == 0 ]] || { echo "another window was moved: $(cat "$LOG")" >&2; exit 1; }
export CLIENTS="[$(parked 0xdef 4 | jq -c '.stableId = "18000020"')]"
[[ $(kept 18000020,4) != 0 && $(kept 18000020,1) == 0 ]] || { echo "a minimized window's workspace was misread" >&2; exit 1; }
# Minimized while the user chose, the placed window is not where it was: the last reflow leaves all be.
: >"$LOG"; "$root/bin/omasizer" --expect 18000020,4 --reflow --layout "$halves" --span 0 0 0xdef >/dev/null 2>&1 && { echo "reflowed around a minimized window" >&2; exit 1; }
[[ ! -s $LOG ]] || { echo "reflowed the dock: $(cat "$LOG")" >&2; exit 1; }
# Named workspaces have negative ids: a choice offered on one can be made.
export CLIENTS="$(jq -c '.[0].stableId = "18000020" | .[0].workspace = { id: -1337, name: "mail" }' <<<"$saved")"
[[ $(kept 18000020,-1337) != 0 && $(kept 18000020,-1338) == 0 ]] || { echo "a named workspace was misread" >&2; exit 1; }
# A scrolling column can lie past its screen's edge, over the next one: placed on its own screen, it
# is restored there, not sent to the one its box is over.
export CLIENTS="$(jq -c '.[0] |= (.floating = false | .monitor = 0 | .workspace.id = 1)' <<<"$saved")"
rm -f "$tmp/omasizer-restore.json"; : >"$LOG"
WORKSPACES='[{"id":1,"monitor":"DP-1","tiledLayout":"scrolling"},{"id":4,"monitor":"DP-2","tiledLayout":"scrolling"}]' "$root/bin/omasizer" --layout "$halves" --span 0 0 0xdef >/dev/null
export CLIENTS="$(jq -c '.[0].floating = true' <<<"$CLIENTS")"
WORKSPACES='[{"id":1,"monitor":"DP-1","tiledLayout":"scrolling"},{"id":4,"monitor":"DP-2","tiledLayout":"scrolling"}]' "$root/bin/omasizer" --restore 0xdef >/dev/null
grep -q 'float.*disable' "$LOG" && ! grep -q 'workspace = ' "$LOG" || { echo "a scrolling window left its screen: $(cat "$LOG")" >&2; exit 1; }
# Also on a named workspace.
export CLIENTS="$(jq -c '.[0] |= (.floating = false | .monitor = 0 | .workspace = { id: -1337, name: "mail" })' <<<"$saved")"
rm -f "$tmp/omasizer-restore.json"; "$root/bin/omasizer" --layout "$halves" --span 0 0 0xdef >/dev/null
export CLIENTS="$(jq -c '.[0].floating = true' <<<"$CLIENTS")"
: >"$LOG"; "$root/bin/omasizer" --restore 0xdef >/dev/null
grep -q 'float.*disable' "$LOG" && ! grep -q 'workspace = ' "$LOG" || { echo "a named workspace's window left its screen: $(cat "$LOG")" >&2; exit 1; }
# From another screen, with its own still showing the named workspace, it can't go back: it stays, with its note.
export CLIENTS="$(jq -c '.[0] |= (.monitor = 1 | .workspace = { id: 4, name: "4" })' <<<"$CLIENTS")"
echo '{"0xdef":{"box":[2050,50,900,1100],"workspace":-1337,"floating":false,"fullscreen":0,"stableId":"sid0xdef","placed":[1,1,1,1],"tiled":{"layout":null,"workspace":-1337,"monitor":"DP-1"}}}' >"$tmp/omasizer-restore.json"
: >"$LOG"; MONITORS="$(jq -c '.[0].activeWorkspace.id = -1337' <<<"$MONITORS")" "$root/bin/omasizer" --restore 0xdef >/dev/null 2>&1 && { echo "restored to a named workspace" >&2; exit 1; }
[[ ! -s $LOG && $(jq -c '."0xdef".tiled.monitor' "$tmp/omasizer-restore.json") == '"DP-1"' ]] || { echo "restored on the wrong screen: $(cat "$LOG" "$tmp/omasizer-restore.json")" >&2; exit 1; }
# Its screen gone and another in its place, it is tiled where it is.
gone() { echo '{"0xdef":{"box":[100,50,900,1100],"workspace":7,"floating":false,"fullscreen":0,"stableId":"sid0xdef","placed":[1,1,1,1],"tiled":{"layout":"scrolling","workspace":7,"monitor":"'"$1"'"}}}' >"$tmp/omasizer-restore.json"; }
gone DP-9; : >"$LOG"; "$root/bin/omasizer" --restore 0xdef >/dev/null
grep -q 'float.*disable' "$LOG" && ! grep -q 'workspace = ' "$LOG" || { echo "restored to a screen in the place of its own: $(cat "$LOG")" >&2; exit 1; }
# Hyprland not saying which workspaces there are, it stays as it is, with its note.
gone DP-1; : >"$LOG"; NOWS=1 "$root/bin/omasizer" --restore 0xdef >/dev/null 2>&1 && { echo "restored without an answer" >&2; exit 1; }
[[ ! -s $LOG && $(jq -c 'keys' "$tmp/omasizer-restore.json") == '["0xdef"]' ]] || { echo "restored blind: $(cat "$LOG")" >&2; exit 1; }
# Its workspace moved to another screen on the way, it isn't tiled there, and keeps its note.
gone DP-1; : >"$LOG"; echo "$MONITORS" | jq -c '.[0].activeWorkspace.id = 5' >"$tmp/moved"
MOVED="$tmp/moved" WORKSPACES='[{"id":7,"monitor":"DP-3"}]' "$root/bin/omasizer" --restore 0xdef >/dev/null 2>&1 && { echo "a restore on another screen was a success" >&2; exit 1; }
! grep -q 'float' "$LOG" && [[ $(jq -c 'keys' "$tmp/omasizer-restore.json") == '["0xdef"]' ]] || { echo "restored on another screen: $(cat "$LOG")" >&2; exit 1; }
# Maximized, it leaves that before it changes screens, and its note says it was maximized.
export CLIENTS="$(jq -c '.[0].fullscreen = 1' <<<"$saved")"
rm -f "$tmp/omasizer-restore.json"; : >"$LOG"; "$root/bin/omasizer" --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null
[[ $(head -2 "$LOG" | grep -oE 'unset|workspace = "1"' | xargs) == 'unset workspace = 1' && $(jq -c '."0xdef" | [.fullscreen, .box, .workspace]' "$tmp/omasizer-restore.json") == '[1,[2000,300,500,400],4]' ]] \
  || { echo "maximized origin: $(cat "$LOG" "$tmp/omasizer-restore.json")" >&2; exit 1; }
# When it doesn't get there, it is maximized again where it is.
: >"$LOG"; STUCK=1 "$root/bin/omasizer" --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null 2>&1 && { echo "a stuck maximized window was a success" >&2; exit 1; }
[[ $(tail -1 "$LOG") == *'mode = "maximized", action = "set"'* ]] || { echo "not maximized again: $(cat "$LOG")" >&2; exit 1; }
# Nor when Hyprland doesn't say where it is.
: >"$LOG"; NOCLIENTS=1 "$root/bin/omasizer" --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null 2>&1 && { echo "a lost window was a success" >&2; exit 1; }
[[ $(tail -1 "$LOG") == *'mode = "maximized", action = "set"'* ]] || { echo "not maximized again unseen: $(cat "$LOG")" >&2; exit 1; }
# Nor when it doesn't say which screens there are, once the window is there.
: >"$LOG"; NOMONITORS=1 "$root/bin/omasizer" --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null 2>&1 && { echo "an unknown screen was a success" >&2; exit 1; }
[[ $(tail -1 "$LOG") == *'mode = "maximized", action = "set"'* ]] || { echo "not maximized again without screens: $(cat "$LOG")" >&2; exit 1; }
# Nor when the workspace has moved to another screen meanwhile.
cat >"$tmp/moved" <<<"$(jq -c '.[0] |= (.activeWorkspace.id = 5)' <<<"$MONITORS")"
: >"$LOG"; MOVED="$tmp/moved" "$root/bin/omasizer" --monitor DP-1 --layout "$halves" --span 0 0 0xdef >/dev/null 2>&1 && { echo "a workspace on another screen was a success" >&2; exit 1; }
[[ $(tail -1 "$LOG") == *'mode = "maximized", action = "set"'* ]] || { echo "not maximized again off its screen: $(cat "$LOG")" >&2; exit 1; }
CLIENTS=$saved_clients
"$root/bin/omasizer" --monitor 'DP 1' --layout "$halves" --span 0 0 >/dev/null 2>&1 && { echo "a bad screen name was taken" >&2; exit 1; }
"$root/bin/omasizer" --monitor DP-1 800 600 >/dev/null 2>&1 && { echo "--monitor was taken without a layout" >&2; exit 1; }
unset MONITORS
# Only one of them, and only with a layout and a span; --minimized only right after --assist's choice.
for args in "--assist sometimes --layout $halves --span 0 0" "--alone --zone 0 0 0.5 1" "--reflow 800 600" "--alone --assist always --layout $halves --span 0 0" \
  "--minimized --layout $halves --span 0 0" "--alone --minimized --layout $halves --span 0 0" "--assist --minimized always --layout $halves --span 0 0" \
  "--reflow --chosen 0x123 --layout $halves --span 0 0" "--reflow --chosen [1] --layout $halves --span 0 0" "--reflow --offered [] --layout $halves --span 0 0" "--reflow --chosen [] --offered [1] --layout $halves --span 0 0" "--reflow --chosen [] --offered [\"0x123\"] --layout $halves --span 0 0" "--chosen [] --layout $halves --span 0 0"; do
  if "$root/bin/omasizer" $args 2>/dev/null; then echo "accepted: $args" >&2; exit 1; fi
done

# Cycling a zone: its windows in a fixed order, the next or previous to the front. Cascading,
# the zone restacks with the new front window lowest; otherwise it is focused and raised.
export CLIENTS="[$(win 0xabc 967 68 941 1120 | jq -c '.stableId = "18000012"'),$(win 0x123 967 102 941 1086),$(win 0xdef 967 136 941 1052),$(win 0x456 12 68 941 1120)]"
echo '{"0xabc":{"zones":'"$halves"',"span":[1,1],"stableId":"18000012"},'"$(note 0x123 "$halves" 1),$(note 0xdef "$halves" 1),$(note 0x456 "$halves" 0)}" >"$tmp/omasizer-layouts.json"
overflow stack
AT=967,68 SIZE=941,1120 expect_moved '0x123 raise' --cycle next
grep -q 'hl.dsp.focus({ window = "address:0x123" })' "$LOG" || { echo "cycle didn't focus the next window" >&2; exit 1; }
AT=967,68 SIZE=941,1120 expect_moved '0xdef raise' --cycle prev
overflow cascade
AT=967,68 SIZE=941,1120 expect_moved $'0xdef resize 941,1120\n0xdef move 967,68\n0xabc resize 941,1086\n0xabc move 967,102\n0xabc raise\n0x123 resize 941,1052\n0x123 move 967,136\n0x123 raise\n0x123 raise' --cycle next
# A window alone in its zone, or in no zone, has nothing to cycle.
AT=12,68 SIZE=941,1120 expect_moved "" --cycle next 0x456
CLIENTS="[$(win 0xabc 300 300 500 400 | jq -c '.stableId = "18000012"'),$(win 0x123 967 102 941 1086)]" AT=300,300 SIZE=500,400 expect_moved "" --cycle next
rm "$tmp/omarchy/shell.json" "$tmp/omasizer-layouts.json" "$tmp/omasizer-restore.json"
unset CLIENTS

# Restore: back to where the window was before OmaSizer first moved it, however many moves since.
rm -f "$tmp/omasizer-restore.json"
export CLIENTS='[{"address":"0xabc","stableId":"18000012","floating":true,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[12,68],"size":[941,1120],"tags":["omarchy-floating-workspace"]}]'
before=$'hl.dsp.window.resize({ x = 800, y = 600 })\nhl.dsp.window.move({ x = 300, y = 200 })'
expect "$left" --zone 0 0 0.5 1
AT=12,68 SIZE=941,1120 expect "$right" --zone 0.5 0 0.5 1
AT=12,68 SIZE=941,1120 expect "$before" --restore
# Then there is nothing left to restore, and the window has left its layout.
AT=300,200 SIZE=800,600 expect "" --restore
[[ $(jq -c 'has("0xabc")' "$tmp/omasizer-layouts.json") == false ]] || { echo "restore kept the layout" >&2; exit 1; }
# Moved by hand since OmaSizer placed it, it restores to where it was moved.
expect "$left" --zone 0 0 0.5 1
AT=500,400 SIZE=941,1120 expect "$left" --zone 0 0 0.5 1
AT=12,68 SIZE=941,1120 expect $'hl.dsp.window.resize({ x = 941, y = 1120 })\nhl.dsp.window.move({ x = 500, y = 400 })' --restore
# A maximized window is maximized again, at the size it had before: its place is read
# back once maximizing is unset, not the screen it filled.
unmaximized='[{"address":"0xabc","stableId":"18000012","floating":true,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[100,150],"size":[640,480],"tags":["omarchy-floating-workspace"]}]'
own=$'hl.dsp.window.resize({ x = 640, y = 480 })\nhl.dsp.window.move({ x = 100, y = 150 })'
CLIENTS=$unmaximized FS=1 AT=0,26 SIZE=1920,1174 expect $'hl.dsp.window.fullscreen({ mode = "maximized", action = "unset",  })\n'"$left" --zone 0 0 0.5 1
AT=12,68 SIZE=941,1120 expect "$own"$'\nhl.dsp.window.fullscreen({ mode = "maximized", action = "set",  })' --restore
# Maximized and fullscreen at once (3): both are unset first, and restore makes it fullscreen again.
CLIENTS=$unmaximized FS=3 AT=0,0 SIZE=1920,1200 expect $'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset",  })\nhl.dsp.window.fullscreen({ mode = "maximized", action = "unset",  })\n'"$left" --zone 0 0 0.5 1
[[ $(jq -c '."0xabc" | [.box, .fullscreen]' "$tmp/omasizer-restore.json") == '[[100,150,640,480],3]' ]] || { echo "fullscreen 3 noted: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
AT=12,68 SIZE=941,1120 expect "$own"$'\nhl.dsp.window.fullscreen({ mode = "fullscreen", action = "set",  })' --restore
# A note made for a window that closed is not restored to a new one Hyprland gives its address,
# and the new one notes its own place, not the old one's.
expect "$left" --zone 0 0 0.5 1
SID=18000099 AT=12,68 SIZE=941,1120 expect "" --restore
SID=18000099 AT=12,68 SIZE=941,1120 expect "$right" --zone 0.5 0 0.5 1
SID=18000099 AT=967,68 SIZE=941,1120 expect "$left" --restore
# Nor is a note from before notes kept the stableId.
expect "$left" --zone 0 0 0.5 1
jq -c '."0xabc" |= del(.stableId)' "$tmp/omasizer-restore.json" >"$tmp/old.json" && mv "$tmp/old.json" "$tmp/omasizer-restore.json"
AT=12,68 SIZE=941,1120 expect "" --restore
unset CLIENTS
# A layout remembered for another window that had the address is ignored too.
echo '{"0xabc":{"zones":'"$quads"',"span":[0,0],"stableId":"18000077"}}' >"$tmp/omasizer-layouts.json"
AT=12,68 SIZE=941,538 expect "$right" --move right "$spec"
echo '{"0xabc":{"zones":'"$quads"',"span":[0,0],"stableId":"18000012"}}' >"$tmp/omasizer-layouts.json"
AT=12,68 SIZE=941,538 expect "${quarter}967, y = 68 })" --move right "$spec"
[[ $(jq -r '."0xabc".stableId' "$tmp/omasizer-layouts.json") == 18000012 ]] || { echo "layout memory: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }
# A tiled window goes back into the tiling.
expect $'hl.dsp.window.float({ action = "enable" })\nhl.dsp.window.resize({ x = 941, y = 1150 })\nhl.dsp.window.move({ x = 12, y = 38 })' --zone 0 0 0.5 1 0xdef
expect $'hl.dsp.window.float({ action = "disable" })' --restore 0xdef

# On the scrolling layout, a tiled window's note keeps the columns, its column, its place in it
# and the column's width as colresize takes it: (600 + 2 * 5 + 2 * 2) / (1920 - 2 * 10).
tiled() { echo '{"address":"'"$1"'","stableId":"'"$2"'","floating":false,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":['"$3"'],"size":['"$4"'],"tags":[]}'; }
export WORKSPACES='[{"id":1,"tiledLayout":"scrolling"}]'
columns="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x111 18000021 631,38 600,560),$(tiled 0x222 18000022 631,608 600,560)]"
rm -f "$tmp/omasizer-restore.json"
CLIENTS=$columns run --zone 0 0 0.5 1 0xdef >/dev/null
CLIENTS=$columns run --zone 0.5 0 0.5 1 0x222 >/dev/null
[[ $(jq -c '."0xdef".tiled' "$tmp/omasizer-restore.json") == '{"layout":"scrolling","workspace":1,"monitor":"","columns":[[{"address":"0xdef","stableId":"18000020","width":0.323}],[{"address":"0x111","stableId":"18000021","width":0.323},{"address":"0x222","stableId":"18000022","width":0.323}]],"column":0,"row":0,"width":0.323}' ]] \
  || { echo "scrolling note: $(jq -c '."0xdef"' "$tmp/omasizer-restore.json")" >&2; exit 1; }
[[ $(jq -c '."0x222".tiled | [.column, .row]' "$tmp/omasizer-restore.json") == '[1,1]' ]] || { echo "shared column note: $(jq -c '."0x222"' "$tmp/omasizer-restore.json")" >&2; exit 1; }
# The last column fills the screen once the others have left: its width is the one noted as they did.
rm -f "$tmp/omasizer-restore.json"
CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x111 18000021 631,38 850,1150)]" run --zone 0 0 0.5 1 0xdef >/dev/null
CLIENTS="[$(win 0xdef 12 38 941 1150 | jq -c '.stableId = "18000020"'),$(tiled 0x111 18000021 17,38 1886,1150)]" run --zone 0.5 0 0.5 1 0x111 >/dev/null
[[ $(jq -c '[."0xdef".tiled.width, ."0x111".tiled.width]' "$tmp/omasizer-restore.json") == '[0.323,0.455]' ]] || { echo "last column's width: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
# Another window at that address has none.
rm -f "$tmp/omasizer-restore.json"
CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x111 18000021 631,38 850,1150)]" run --zone 0 0 0.5 1 0xdef >/dev/null
CLIENTS="[$(win 0xdef 12 38 941 1150 | jq -c '.stableId = "18000020"'),$(tiled 0x111 18000099 17,38 1886,1150)]" run --zone 0.5 0 0.5 1 0x111 >/dev/null
[[ $(jq -c '."0x111".tiled.width' "$tmp/omasizer-restore.json") == null ]] || { echo "another window's width: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
# Where Hyprland leaves a column alone at its width, a full one was made that wide since.
rm -f "$tmp/omasizer-restore.json"
CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x111 18000021 631,38 850,1150)]" run --zone 0 0 0.5 1 0xdef >/dev/null
FILLS='{"bool":false}' CLIENTS="[$(win 0xdef 12 38 941 1150 | jq -c '.stableId = "18000020"'),$(tiled 0x111 18000021 17,38 1886,1150)]" run --zone 0.5 0 0.5 1 0x111 >/dev/null
[[ $(jq -c '."0x111".tiled.width' "$tmp/omasizer-restore.json") == 1 ]] || { echo "widened column's width: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
# Unless Hyprland leaves a column alone at its width: then that is it.
for option in '1886 {"bool":false} 1' '600 {"bool":true} 0.323'; do
  read -r wide FILLS want <<<"$option"; export FILLS
  rm -f "$tmp/omasizer-restore.json"
  CLIENTS="[$(tiled 0x111 18000021 17,38 "$wide,1150")]" run --zone 0.5 0 0.5 1 0x111 >/dev/null
  [[ $(jq -c '."0x111".tiled.width' "$tmp/omasizer-restore.json") == "$want" ]] || { echo "lone column's width: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
done
unset FILLS
# Windows that left before are kept in the columns, each where it was, in a shared one too: whichever
# is restored first, the others still find their place.
rm -f "$tmp/omasizer-restore.json"
out() { win "$1" 12 38 941 1150 | jq -c '.stableId = "'"$2"'"'; }
CLIENTS=$columns run --zone 0 0 0.5 1 0x111 >/dev/null
CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(out 0x111 18000021),$(tiled 0x222 18000022 631,38 600,1150)]" run --zone 0.5 0 0.5 1 0xdef >/dev/null
CLIENTS="[$(out 0xdef 18000020),$(out 0x111 18000021),$(tiled 0x222 18000022 17,38 1886,1150)]" run --zone 0.5 0 0.5 1 0x222 >/dev/null
[[ $(jq -c '."0x222".tiled | [[.columns[] | map(.address)], .column, .row]' "$tmp/omasizer-restore.json") == '[[["0xdef"],["0x111","0x222"]],1,1]' ]] || { echo "columns that left: $(jq -c '."0x222"' "$tmp/omasizer-restore.json")" >&2; exit 1; }
rm -f "$tmp/omasizer-restore.json"
CLIENTS=$columns run --zone 0 0 0.5 1 0xdef >/dev/null
CLIENTS=$columns run --zone 0.5 0 0.5 1 0x222 >/dev/null
layout_log() { : >"$LOG"; FLOATS=${TILED-${*: -1}} "$root/bin/omasizer" "$@"; { grep -E 'float|layout|swap' "$LOG" || true; } | sed -E 's/window = "address:0x[a-f0-9]+"(, )?//'; }
# Back in the tiling it lands after the focused column; here last. It goes left of the column that
# was on its right, and takes its width back.
got=$(CLIENTS="[$(tiled 0x111 18000021 17,38 600,560),$(tiled 0x222 18000022 17,608 600,560),$(tiled 0xdef 18000020 631,38 600,1150)]" layout_log --restore 0xdef)
[[ $got == $'hl.dsp.window.float({ action = "disable" })\nhl.dsp.layout("swapcol l")\nhl.dsp.layout("colresize 0.323")' ]] || { echo "scrolling restore: $got" >&2; exit 1; }
# A window that shared a column goes beside it, into it at the bottom, and keeps the column's width.
got=$(CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x111 18000021 631,38 600,1150),$(tiled 0x222 18000022 1245,38 600,1150)]" layout_log --restore 0x222)
[[ $got == $'hl.dsp.window.float({ action = "disable" })\nhl.dsp.layout("swapcol l")\nhl.dsp.layout("consume_or_expel next")' ]] || { echo "shared column restore: $got" >&2; exit 1; }
# Above a window that stayed in the column, it moves up past it.
echo '{"0x111":{"box":[631,38,600,560],"floating":false,"fullscreen":0,"stableId":"18000021","seq":1,"tiled":{"layout":"scrolling","workspace":1,"columns":[[{"address":"0xdef","stableId":"18000020"}],[{"address":"0x111","stableId":"18000021"},{"address":"0x222","stableId":"18000022"}]],"column":1,"row":0,"width":0.323}}}' >"$tmp/omasizer-restore.json"
got=$(CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x222 18000022 631,38 600,1150),$(tiled 0x111 18000021 1245,38 600,1150)]" layout_log --restore 0x111)
[[ $got == $'hl.dsp.window.float({ action = "disable" })\nhl.dsp.layout("swapcol l")\nhl.dsp.layout("consume_or_expel next")\nhl.dsp.window.swap({ direction = "u" })' ]] || { echo "row restore: $got" >&2; exit 1; }
# Whatever acts on the focused window runs in one go with focusing the right one, so a pointer that
# moves meanwhile can't turn it on another window.
in_one_go() { ! grep -qE 'hl.dsp.layout|direction = ' <(grep -v "$1" "$LOG.eval") && [[ $(grep -cE 'hl.dsp.layout|direction = ' "$LOG.eval") == "$(grep -cE 'hl.dsp.layout|direction = ' "$LOG")" ]]; }
echo '{"0x111":{"box":[631,38,600,560],"floating":false,"fullscreen":0,"stableId":"18000021","seq":1,"tiled":{"layout":"scrolling","workspace":1,"columns":[[{"address":"0xdef","stableId":"18000020"}],[{"address":"0x111","stableId":"18000021"},{"address":"0x222","stableId":"18000022"}]],"column":1,"row":0,"width":0.323}}}' >"$tmp/note"
row="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x222 18000022 631,38 600,1150),$(tiled 0x111 18000021 1245,38 600,1150)]"
cp "$tmp/note" "$tmp/omasizer-restore.json"; : >"$LOG.eval"; CLIENTS=$row layout_log --restore 0x111 >/dev/null
in_one_go 'w.address == "0x111".*focus({ window = "address:0x111" })' || { echo "scrolling restore, loose focus: $(cat "$LOG.eval")" >&2; exit 1; }
# Where Hyprland can't run it so, each is sent as before.
cp "$tmp/note" "$tmp/omasizer-restore.json"
[[ $(NOEVAL=1 CLIENTS=$row layout_log --restore 0x111) == "$got" ]] || { echo "row restore without eval: $(cat "$LOG")" >&2; exit 1; }
cp "$tmp/note" "$tmp/omasizer-restore.json"
# A maximized or fullscreen window is a column like any other there, noted and counted: its width is
# the screen's meanwhile, so none is noted.
cp "$tmp/omasizer-restore.json" "$tmp/kept"; rm "$tmp/omasizer-restore.json"
wide=$(tiled 0x222 18000022 1245,38 1886,1150 | jq -c '.fullscreen = 1')
CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x111 18000021 631,38 600,1150),$wide]" run --zone 0 0 0.5 1 0xdef >/dev/null
[[ $(jq -c '."0xdef".tiled.columns | map(map([.address, .width]))' "$tmp/omasizer-restore.json") == '[[["0xdef",0.323]],[["0x111",0.323]],[["0x222",null]]]' ]] || { echo "maximized column's note: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
got=$(CLIENTS="[$(tiled 0x111 18000021 17,38 600,1150),$(jq -c '.at[0] = 631' <<<"$wide"),$(tiled 0xdef 18000020 2531,38 600,1150)]" layout_log --restore 0xdef)
[[ $(grep -c 'swapcol l' <<<"$got") == 2 ]] || { echo "restore past a maximized column: $got" >&2; exit 1; }
mv "$tmp/kept" "$tmp/omasizer-restore.json"
# On another layout now, it is only tiled.
got=$(WORKSPACES='[{"id":1,"tiledLayout":"dwindle"}]' CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x222 18000022 631,38 600,1150),$(tiled 0x111 18000021 1245,38 600,1150)]" layout_log --restore 0x111)
[[ $got == 'hl.dsp.window.float({ action = "disable" })' ]] || { echo "layout changed restore: $got" >&2; exit 1; }
# Dwindle: the window that grew into its place is split again on that side, with its old share.
echo '{"0x111":{"box":[631,38,400,1150],"floating":false,"fullscreen":0,"stableId":"18000021","seq":1,"tiled":{"layout":"dwindle","workspace":1,"box":[631,38,400,1150],"others":[{"address":"0xdef","stableId":"18000020","box":[17,38,600,1150]},{"address":"0x222","stableId":"18000022","box":[1045,38,860,1150]}]}}}' >"$tmp/omasizer-restore.json"
: >"$LOG.eval"
got=$(WORKSPACES='[{"id":1,"tiledLayout":"dwindle"}]' CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x222 18000022 631,38 1274,1150),$(tiled 0x111 18000021 631,38 400,1150)]" layout_log --restore 0x111)
[[ $got == $'hl.dsp.layout("preselect l")\nhl.dsp.window.float({ action = "disable" })\nhl.dsp.layout("splitratio 0.639 exact")' ]] || { echo "dwindle restore: $got" >&2; exit 1; }
grep -q 'w.address == "0x222".*preselect l.*float({ window = "address:0x111"' "$LOG.eval" && in_one_go 'preselect\|w.address == "0x111".*splitratio' || { echo "dwindle restore, loose focus: $(cat "$LOG.eval")" >&2; exit 1; }
# The window to act on gone, so that another keeps the focus, nothing is done to that one; what names
# its window still is.
if command -v lua >/dev/null; then
  got=$(lua - "$LOG.eval" <<'LUA'
local function named(kind) return function(what) return kind .. (type(what) == "table" and ":" .. tostring(what.window) or "") end end
hl = { get_active_window = function() return { address = "0xc" } end, dispatch = print,
  dsp = { focus = named("focus"), layout = named("layout"), window = { float = named("float"), swap = named("swap") } } }
for line in io.lines(arg[1]) do if line ~= "" then assert(load(line))() end end
LUA
  )
  [[ $got == $'focus:address:0x222\nfloat:address:0x111\nfocus:address:0x111' ]] || { echo "acted on another window: $got" >&2; exit 1; }
fi
# Tiled again by hand meanwhile, it is floated first: it can only be put back in its place coming in.
echo '{"0x111":{"box":[631,38,400,1150],"floating":false,"fullscreen":0,"stableId":"18000021","seq":1,"tiled":{"layout":"dwindle","workspace":1,"box":[631,38,400,1150],"others":[{"address":"0xdef","stableId":"18000020","box":[17,38,600,1150]},{"address":"0x222","stableId":"18000022","box":[1045,38,860,1150]}]}}}' >"$tmp/omasizer-restore.json"
got=$(TILED="" WORKSPACES='[{"id":1,"tiledLayout":"dwindle"}]' CLIENTS="[$(tiled 0xdef 18000020 17,38 600,1150),$(tiled 0x222 18000022 631,38 1274,1150),$(tiled 0x111 18000021 631,38 400,1150)]" layout_log --restore 0x111)
[[ $got == $'hl.dsp.window.float({ action = "enable" })\nhl.dsp.layout("preselect l")\nhl.dsp.window.float({ action = "disable" })\nhl.dsp.layout("splitratio 0.639 exact")' ]] || { echo "retiled dwindle restore: $got" >&2; exit 1; }
# The same with its screen moved on the desktop since, by 1920 px, the windows on it along.
echo '{"0x111":{"box":[631,38,400,1150],"floating":false,"fullscreen":0,"stableId":"18000021","seq":1,"tiled":{"layout":"dwindle","workspace":1,"monitor":"DP-1","area":[0,26,1920,1174],"box":[631,38,400,1150],"others":[{"address":"0xdef","stableId":"18000020","box":[17,38,600,1150]},{"address":"0x222","stableId":"18000022","box":[1045,38,860,1150]}]}}}' >"$tmp/omasizer-restore.json"
got=$(MONITORS='[{"id":0,"name":"DP-1","x":1920,"y":0,"width":3200,"height":2000,"scale":1.6666666,"transform":0,"reserved":[0,26,0,0],"activeWorkspace":{"id":1}}]' WORKSPACES='[{"id":1,"monitor":"DP-1","tiledLayout":"dwindle"}]' \
  CLIENTS="[$(tiled 0xdef 18000020 1937,38 600,1150),$(tiled 0x222 18000022 2551,38 1274,1150),$(tiled 0x111 18000021 2551,38 400,1150)]" layout_log --restore 0x111)
[[ $got == $'hl.dsp.layout("preselect l")\nhl.dsp.window.float({ action = "disable" })\nhl.dsp.layout("splitratio 0.639 exact")' ]] || { echo "dwindle restore, screen moved: $got" >&2; exit 1; }
# A whole workspace goes back the last window first, each as its own restore.
echo '{"0xdef":{"box":[1,2,300,200],"floating":true,"fullscreen":0,"stableId":"18000020","seq":100},"0x222":{"box":[5,6,300,200],"floating":true,"fullscreen":0,"stableId":"18000022","seq":200},"0x111":{"box":[9,9,300,200],"floating":true,"fullscreen":0,"stableId":"18000099","seq":300}}' >"$tmp/omasizer-restore.json"
: >"$LOG"; CLIENTS=$columns "$root/bin/omasizer" --restore-workspace 0xdef
got=$(grep -oE 'resize\(\{ window = "address:0x[0-9a-f]+"' "$LOG" | grep -oE '0x[0-9a-f]+' | tr '\n' ' ')
[[ $got == '0x222 0xdef ' ]] || { echo "workspace restore order: $got" >&2; exit 1; }
unset WORKSPACES
rm -f "$tmp/omasizer-restore.json"

# A closed window's notes go from both files. The address comes as Hyprland's event gives it,
# without 0x, or with it.
mkdir -p "$tmp/gone"
printf '#!/bin/bash\necho "[]"\n' >"$tmp/gone/hyprctl"; chmod +x "$tmp/gone/hyprctl"
echo '{"0xabc":{"box":[1,2,3,4],"floating":true,"fullscreen":0,"stableId":"18000012"},"0xdef":{"box":[1,2,3,4],"floating":true,"fullscreen":0,"stableId":"18000020"}}' >"$tmp/omasizer-restore.json"
echo '{"0xabc":{"zones":'"$quads"',"span":[0,0],"stableId":"18000012"},"0xdef":'"$quads"'}' >"$tmp/omasizer-layouts.json"
PATH="$tmp/gone:$PATH" "$root/bin/omasizer" --forget abc
for file in restore layouts; do
  [[ $(jq -c 'keys' "$tmp/omasizer-$file.json") == '["0xdef"]' ]] || { echo "forget left $file: $(cat "$tmp/omasizer-$file.json")" >&2; exit 1; }
done
PATH="$tmp/gone:$PATH" "$root/bin/omasizer" --forget 0xdef
for file in restore layouts; do
  [[ $(jq -c . "$tmp/omasizer-$file.json") == '{}' ]] || { echo "forget left $file: $(cat "$tmp/omasizer-$file.json")" >&2; exit 1; }
done
# With nothing noted, it does nothing and makes no files.
rm -f "$tmp/omasizer-restore.json" "$tmp/omasizer-layouts.json"
PATH="$tmp/gone:$PATH" "$root/bin/omasizer" --forget abc || { echo "forget failed with no files" >&2; exit 1; }
[[ ! -e $tmp/omasizer-restore.json && ! -e $tmp/omasizer-layouts.json ]] || { echo "forget made a file" >&2; exit 1; }
[[ -z $(find "$tmp" -maxdepth 1 -name 'omasizer-*.json.*') ]] || { echo "forget left a temporary file" >&2; exit 1; }
# A close event late enough that Hyprland gave the address to a new window, already placed:
# the new window's notes stay, and only the closed one's go.
echo '{"0xabc":{"box":[1,2,3,4],"floating":true,"fullscreen":0,"stableId":"18000099"}}' >"$tmp/omasizer-restore.json"
echo '{"0xabc":{"zones":'"$quads"',"span":[0,0],"stableId":"18000012"}}' >"$tmp/omasizer-layouts.json"
CLIENTS='[{"address":"0xabc","stableId":"18000099","floating":true,"fullscreen":0,"monitor":0,"workspace":{"id":1},"at":[12,68],"size":[941,538],"tags":[]}]' \
  "$root/bin/omasizer" --forget abc
[[ $(jq -c 'keys' "$tmp/omasizer-restore.json") == '["0xabc"]' ]] || { echo "forget dropped the new window's place" >&2; exit 1; }
[[ $(jq -c . "$tmp/omasizer-layouts.json") == '{}' ]] || { echo "forget kept the old window's layout: $(cat "$tmp/omasizer-layouts.json")" >&2; exit 1; }
# A Hyprland that stalls doesn't keep a forget from finishing in time. Not knowing whether
# a new window has the address, it leaves the notes: the next run drops them if it is gone.
mkdir -p "$tmp/stall"
printf '#!/bin/bash\nsleep 30\n' >"$tmp/stall/hyprctl"; chmod +x "$tmp/stall/hyprctl"
noted=$(cat "$tmp/omasizer-restore.json")
start=$SECONDS
PATH="$tmp/stall:$PATH" "$root/bin/omasizer" --forget abc
(( SECONDS - start <= 2 )) || { echo "a stalled hyprctl held a forget for $((SECONDS - start)) s" >&2; exit 1; }
[[ $(cat "$tmp/omasizer-restore.json") == "$noted" ]] || { echo "a stalled hyprctl let the forget drop: $(cat "$tmp/omasizer-restore.json")" >&2; exit 1; }
# Nor does one that fails or answers with something else.
for reply in 'exit 1' 'echo "{}"' 'echo "[{"'; do
  printf '#!/bin/bash\n%s\n' "$reply" >"$tmp/stall/hyprctl"
  PATH="$tmp/stall:$PATH" "$root/bin/omasizer" --forget abc
  [[ $(cat "$tmp/omasizer-restore.json") == "$noted" ]] || { echo "forget dropped on a hyprctl that does $reply" >&2; exit 1; }
done
rm -f "$tmp/omasizer-restore.json" "$tmp/omasizer-layouts.json"

# Bad arguments are refused before anything is dispatched.
for args in "0 600" "--zone 0 0 1.5 1" "--zone 0 0 x 1" "--zone 0 0 1" "--move left" "--move sideways $spec" \
  '--move left {"layouts":[],"starred":0}' "--move left {\"layouts\":[$halves],\"starred\":1}" "--layout [[0,0,2,1]] --zone 0 0 1 1" "--layout $halves 800 600" \
  "--layout $halves --span 0 2" "--layout $halves --span x 1" "--layout $halves --span 0" "--span 0 1" "--grow left" \
  "--grow sideways $spec" "--restore 0xabc extra" "--restore window" "800 600 window" "--settle" "--settle window" "--settle abc extra" "--fill" "--fill window" "--fill abc extra" "--cycle" "--cycle sideways" "--cycle next 0xabc extra" "--forget" "--forget window" "--forget 0x" "--forget abc extra"; do
  if "$root/bin/omasizer" $args 2>/dev/null; then echo "accepted: $args" >&2; exit 1; fi
done

# A stalled compositor can't pile helpers up: one runs at a time and is killed with everything
# it started after 5 s, and the rest wait at most a second, then drop their request.
mkdir -p "$tmp/stall"
printf '#!/bin/bash\nsleep 30\n' >"$tmp/stall/hyprctl"; chmod +x "$tmp/stall/hyprctl"
start=$SECONDS
for _ in 1 2 3 4 5; do PATH="$tmp/stall:$PATH" "$root/bin/omasizer" 800 600 >/dev/null 2>&1 & done
wait
(( SECONDS - start <= 7 )) || { echo "stalled helpers piled up for $((SECONDS - start)) s" >&2; exit 1; }
! pgrep -f "$tmp/stall/hyprctl" >/dev/null || { echo "a stalled hyprctl outlived its helper" >&2; exit 1; }

# A compositor that answers but stalls on the dispatch: the run, swap child included, is
# killed at its deadline, and leaves the lock free and no process behind.
sed 's/^dispatch\*).*/dispatch*) sleep 30 ;;/' "$tmp/hyprctl" >"$tmp/stall/hyprctl"
start=$SECONDS
memory_before=$(cat "$tmp/omasizer-layouts.json" 2>/dev/null || true)
PATH="$tmp/stall:$PATH" AT=12,68 SIZE=941,538 "$root/bin/omasizer" --layout "$quads" --zone 0.5 0 0.5 0.5 >/dev/null 2>&1 && { echo "a stalled dispatch reported success" >&2; exit 1; }
(( SECONDS - start <= 7 )) || { echo "a stalled dispatch held a run for $((SECONDS - start)) s" >&2; exit 1; }
flock -n "$tmp/omasizer.lock" true || { echo "the lock outlived a killed run" >&2; exit 1; }
! pgrep -f "$tmp/stall/hyprctl" >/dev/null || { echo "a stalled hyprctl outlived its helper" >&2; exit 1; }
[[ $(cat "$tmp/omasizer-layouts.json" 2>/dev/null || true) == "$memory_before" ]] || { echo "a killed run changed the layout memory" >&2; exit 1; }

# Nothing outside a sane size or the screen gets through.
for args in "99999999999999999999 1" "16385 600" "--zone 0.6 0 0.5 1"; do
  ! "$root/bin/omasizer" $args 2>/dev/null || { echo "accepted: $args" >&2; exit 1; }
done

echo ok
