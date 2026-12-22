#!/bin/bash
# Split the AeroSpace workspaces evenly across the connected monitors and
# rebuild the SketchyBar workspace items so each bar shows only its own
# monitor's workspaces.
#
# Order: built-in screen first, then external screens from left to right.
#   1 monitor : 0 1 2 3 4 5 6 7 8 9 a b
#   2 monitors: 0-5 | 6-b
#   3 monitors: 0-3 | 4-7 | 8-b
#
# Runs:
#   rebalance.sh --now     at SketchyBar startup (end of sketchybarrc)
#   rebalance.sh           on display_change / system_woke (debounced 0.5 s)
#
# When the same screens only change size (resolution or scaling changed in
# System Settings > Displays), it restarts AeroSpace, which otherwise keeps
# tiling for the old size, and puts every window back on its workspace.
#
# Rewrites only the block between the BEGIN/END markers in aerospace.toml,
# and only when the split changed. A config AeroSpace rejects is rolled back.
# Works with macOS /bin/bash 3.2 (no associative arrays).

WORKSPACES=(0 1 2 3 4 5 6 7 8 9 a b)
RIGHT_BUILTIN_ONLY=(lock battery cpu memory clipboard caffeinate disk)

CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
PLUGIN_DIR="$CONFIG_DIR/plugins"
AEROSPACE_TOML="$HOME/.config/aerospace/aerospace.toml"
STATE_DIR="/tmp/sketchybar-$USER"
BEGIN_MARK='# BEGIN generated monitor assignments'
END_MARK='# END generated monitor assignments'

mkdir -p "$STATE_DIR"
source "$CONFIG_DIR/colors.sh"

log() { echo "$(date '+%F %T') $*" >> "$STATE_DIR/rebalance.log"; }

# Which displays are connected and where they sit. Changes only when a display
# is plugged in, removed or rearranged.
display_fingerprint() { sketchybar --query displays 2>/dev/null | tr -d ' \t\n'; }
FINGERPRINT_FILE="$STATE_DIR/displays.fingerprint"

# ── Debounce: macOS sends several display_change events per plug ──────────────
if [ "$1" != "--now" ]; then
  # The `sketchybar --update` at the end of sketchybarrc runs every script once;
  # startup already rebalanced, so skip that run.
  [ "$SENDER" = "forced" ] && exit 0
  # display_change also fires whenever focus moves to another screen. Only
  # rebuild when the set of displays actually changed.
  [ "$(display_fingerprint)" = "$(cat "$FINGERPRINT_FILE" 2>/dev/null)" ] && exit 0
  token="$$.$RANDOM"
  echo "$token" > "$STATE_DIR/rebalance.token"
  sleep 0.5
  [ "$(cat "$STATE_DIR/rebalance.token" 2>/dev/null)" = "$token" ] || exit 0
fi

# ── Wait for AeroSpace ────────────────────────────────────────────────────────
# At login SketchyBar can start before AeroSpace is ready. Retry in the
# background for up to two minutes instead of leaving the bar without
# workspaces.
if ! aerospace list-monitors >/dev/null 2>&1; then
  if [ "$1" = "--now" ] && [ -z "$REBALANCE_RETRY" ]; then
    (
      for _ in $(seq 1 60); do
        sleep 2
        if aerospace list-monitors >/dev/null 2>&1; then
          REBALANCE_RETRY=1 "$0" --now
          break
        fi
      done
    ) >/dev/null 2>&1 &
  fi
  log "AeroSpace not reachable yet; skipped"
  exit 0
fi

# ── Run one at a time ─────────────────────────────────────────────────────────
LOCK="$STATE_DIR/rebalance.lock"
for _ in $(seq 1 40); do
  mkdir "$LOCK" 2>/dev/null && break
  sleep 0.25
done
[ -d "$LOCK" ] || mkdir "$LOCK" 2>/dev/null
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

# ── Screen size changed: restart AeroSpace ────────────────────────────────────
# AeroSpace does not notice when a screen only changes resolution or scaling:
# it keeps tiling for the old size, so windows stay too small and slide under
# the bar. Reloading its config does not help; only a restart does. Plugging
# screens in or out is handled by AeroSpace itself, so this only acts when the
# same screens are connected but one of them changed size.

# Prints "<display UUID> <width>x<height>" per screen, sorted.
screen_sizes() {
  tr -d ' \t\n' | grep -o '"UUID":"[^"]*","frame":{[^}]*}' |
    sed 's/"UUID":"\([^"]*\)".*"w":\([0-9.]*\),"h":\([0-9.]*\).*/\1 \2x\3/' | sort
}

restart_aerospace() {
  local map focus
  map=$(aerospace list-windows --all --format '%{window-id} %{workspace}' 2>/dev/null)
  focus=$(aerospace list-workspaces --focused 2>/dev/null)
  killall AeroSpace 2>/dev/null
  for _ in $(seq 1 20); do pgrep -x AeroSpace >/dev/null || break; sleep 0.25; done
  open -a AeroSpace
  for _ in $(seq 1 40); do aerospace list-monitors >/dev/null 2>&1 && break; sleep 0.5; done
  sleep 1   # give AeroSpace a moment to pick up the open windows
  # A restarted AeroSpace forgets which workspace each window was on.
  while read -r id ws; do
    [ -n "$id" ] && aerospace move-node-to-workspace --window-id "$id" "$ws" 2>/dev/null
  done <<< "$map"
  [ -n "$focus" ] && aerospace workspace "$focus" 2>/dev/null
}

if [ "$1" != "--now" ] && [ -s "$FINGERPRINT_FILE" ]; then
  OLD_SIZES=$(screen_sizes < "$FINGERPRINT_FILE")
  NEW_SIZES=$(display_fingerprint | screen_sizes)
  if [ -n "$OLD_SIZES" ] && [ -n "$NEW_SIZES" ] && [ "$OLD_SIZES" != "$NEW_SIZES" ] &&
     [ "$(printf '%s\n' "$OLD_SIZES" | cut -d' ' -f1)" = "$(printf '%s\n' "$NEW_SIZES" | cut -d' ' -f1)" ]; then
    log "screen size changed ($(echo $OLD_SIZES | tr '\n' ' ')-> $(echo $NEW_SIZES)); restarting AeroSpace"
    restart_aerospace
  fi
fi

# ── Read monitors (AeroSpace ids are sorted left to right) ────────────────────
# AeroSpace can lag behind macOS for a moment, so wait until both agree.
for _ in 1 2 3 4 5 6; do
  MONITORS=$(aerospace list-monitors --format '%{monitor-id}|%{monitor-name}|%{monitor-appkit-nsscreen-screens-id}')
  aero_count=$(printf '%s\n' "$MONITORS" | grep -c '|')
  sb_count=$(sketchybar --query displays 2>/dev/null | grep -c '"arrangement-id"')
  [ "$aero_count" -gt 0 ] && { [ "$sb_count" -eq 0 ] || [ "$aero_count" -eq "$sb_count" ]; } && break
  sleep 0.5
done

# ── Map AeroSpace monitors to SketchyBar displays ─────────────────────────────
# AeroSpace reports each monitor's position in NSScreen.screens, which is NOT
# SketchyBar's display number (they only agree by chance; with 3 screens they
# swap). Both sides do know the macOS display ID, so go through that:
#   NSScreen position -> CGDirectDisplayID -> SketchyBar arrangement-id
# See https://github.com/FelixKratz/SketchyBar/discussions/624
NSSCREEN_IDS=$(osascript -l JavaScript -e '
  ObjC.import("AppKit");
  var s = $.NSScreen.screens, o = [];
  for (var i = 0; i < s.count; i++)
    o.push((i + 1) + "=" + s.objectAtIndex(i).deviceDescription.objectForKey("NSScreenNumber").js);
  o.join(" ")' 2>/dev/null)
SB_IDS=$(sketchybar --query displays 2>/dev/null | tr -d ' \t\n' |
         grep -o '"arrangement-id":[0-9]*,"DirectDisplayID":[0-9]*' |
         sed 's/"arrangement-id":\([0-9]*\),"DirectDisplayID":\([0-9]*\)/\2=\1/' | tr '\n' ' ')

# Prints the SketchyBar display for an NSScreen position. Falls back to the
# position itself if either lookup failed.
sb_display() {
  local did sb
  did=$(printf '%s\n' $NSSCREEN_IDS | awk -F= -v k="$1" '$1 == k { print $2 }')
  sb=$(printf '%s\n' $SB_IDS | awk -F= -v k="$did" 'k != "" && $1 == k { print $2 }')
  echo "${sb:-$1}"
}

# Ordered list: built-in first, then the rest in left-to-right order.
ORDERED=$( { printf '%s\n' "$MONITORS" | grep    '|Built-in';
             printf '%s\n' "$MONITORS" | grep -v '|Built-in'; } | grep '|')
COUNT=$(printf '%s\n' "$ORDERED" | grep -c '|')
[ "$COUNT" -gt 0 ] || { log "no monitors reported; nothing to do"; exit 0; }

TOTAL=${#WORKSPACES[@]}
BASE=$((TOTAL / COUNT))
EXTRA=$((TOTAL % COUNT))   # with 12 this is 0 for 1-4 monitors

# For each workspace, remember its monitor:
#   WS_AERO_<ws>  AeroSpace monitor id   WS_SB_<ws>  SketchyBar display id
BLOCK="$BEGIN_MARK
[workspace-to-monitor-force-assignment]"
BUILTIN_SB=""
idx=0
pos=0
while IFS='|' read -r mid mname nsid; do
  [ -z "$mid" ] && continue
  sbid=$(sb_display "$nsid")
  MON_WS=""
  n=$BASE
  [ "$pos" -lt "$EXTRA" ] && n=$((n + 1))
  case "$mname" in
    Built-in*) pattern="'^Built-in.*\$'"; BUILTIN_SB="$sbid" ;;
    *)         pattern="$mid" ;;   # monitor sequence number, left to right
  esac
  for ((k = 0; k < n; k++)); do
    ws=${WORKSPACES[$idx]}
    eval "WS_AERO_$ws=$mid; WS_SB_$ws=$sbid"
    MON_WS="$MON_WS $ws"
    BLOCK="$BLOCK
$ws = [$pattern, 'main']"
    idx=$((idx + 1))
  done
  eval "MON_WS_$mid=\"$MON_WS\""
  pos=$((pos + 1))
done <<< "$ORDERED"
BLOCK="$BLOCK
$END_MARK"

# ── Update AeroSpace only when the split changed ──────────────────────────────
CURRENT=$(awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
  $0 == b { on = 1 } on { print } $0 == e { on = 0 }' "$AEROSPACE_TOML")

if [ "$CURRENT" != "$BLOCK" ]; then
  if [ -z "$CURRENT" ]; then
    log "markers not found in $AEROSPACE_TOML; leaving AeroSpace config alone"
  else
    cp "$AEROSPACE_TOML" "$STATE_DIR/aerospace.toml.prev"
    printf '%s\n' "$BLOCK" > "$STATE_DIR/block.txt"
    awk -v b="$BEGIN_MARK" -v e="$END_MARK" -v f="$STATE_DIR/block.txt" '
      $0 == b { while ((getline l < f) > 0) print l; skip = 1; next }
      $0 == e { skip = 0; next }
      !skip   { print }' "$STATE_DIR/aerospace.toml.prev" > "$STATE_DIR/aerospace.toml.new"
    # Write in place (keeps the file's inode, permissions and any symlink).
    cat "$STATE_DIR/aerospace.toml.new" > "$AEROSPACE_TOML"
    if aerospace reload-config --no-gui --dry-run >> "$STATE_DIR/rebalance.log" 2>&1; then
      aerospace reload-config --no-gui >> "$STATE_DIR/rebalance.log" 2>&1
      log "rebalanced for $COUNT monitor(s)"
    else
      cat "$STATE_DIR/aerospace.toml.prev" > "$AEROSPACE_TOML"
      log "AeroSpace rejected the generated config; restored the previous one"
    fi
  fi
fi

# ── Make every monitor show one of its own workspaces ─────────────────────────
# A newly connected screen can be left on a leftover workspace (like "11")
# that is not part of the split. Switch such screens to their first workspace,
# then put focus back where it was.
FOCUSED_BEFORE=$(aerospace list-workspaces --focused 2>/dev/null)
SWITCHED=0
while IFS='|' read -r mid _ _; do
  [ -z "$mid" ] && continue
  eval "own=\"\$MON_WS_$mid\""
  [ -z "$own" ] && continue
  visible=$(aerospace list-workspaces --monitor "$mid" --visible 2>/dev/null)
  first=${own# }; first=${first%% *}
  case " $own " in
    *" ${visible:-none} "*) ;;
    *) aerospace workspace "$first" && SWITCHED=1
       log "monitor $mid showed '$visible'; switched it to $first" ;;
  esac
done <<< "$ORDERED"
if [ "$SWITCHED" = 1 ] && [ -n "$FOCUSED_BEFORE" ]; then
  case " ${WORKSPACES[*]} " in
    *" $FOCUSED_BEFORE "*) aerospace workspace "$FOCUSED_BEFORE" ;;
  esac
fi

# ── Put SketchyBar workspace items on the right bars ──────────────────────────
# Usually the items already exist (only the screens moved, e.g. while displays
# come back after sleep): just point each one at its bar, no delete/re-add, so
# the bar does not blink. A full rebuild happens only at startup.
if sketchybar --query space.${WORKSPACES[0]} >/dev/null 2>&1 &&
   sketchybar --query left_pill_bg >/dev/null 2>&1; then
  ARGS=()
  for ws in "${WORKSPACES[@]}"; do
    eval "sb=\$WS_SB_$ws"
    [ -z "$sb" ] && continue
    ARGS+=(--set space.$ws display="$sb")
  done
  for item in "${RIGHT_BUILTIN_ONLY[@]}"; do
    ARGS+=(--set "$item" display="${BUILTIN_SB:-all}")
  done
  sketchybar "${ARGS[@]}"
  "$PLUGIN_DIR/space_windows.sh"
  display_fingerprint > "$FINGERPRINT_FILE"
  exit 0
fi

sketchybar --remove '/space\..*/' --remove left_pill_bg >/dev/null 2>&1

ARGS=()
ORDER=(apple_logo)
for ws in "${WORKSPACES[@]}"; do
  eval "sb=\$WS_SB_$ws"
  [ -z "$sb" ] && continue
  ARGS+=(--add item space.$ws left
         --set space.$ws display="$sb"
                         icon="$ws"
                         icon.padding_left=5
                         icon.padding_right=0
                         label.font="sketchybar-app-font:Regular:17.0"
                         label.padding_left=5
                         label.padding_right=18
                         label.y_offset=-1
                         background.corner_radius=15
                         background.height=28
                         background.border_width=0
                         background.padding_left=0
                         background.padding_right=0
                         padding_left=3
                         padding_right=3
                         label.color=$ACCENT_COLOR
                         icon.color=$ACCENT_COLOR
                         script="$PLUGIN_DIR/space.sh"
         --subscribe space.$ws mouse.clicked mouse.entered mouse.exited)
  ORDER+=(space.$ws)
done
ORDER+=(space_separator front_app)

sketchybar "${ARGS[@]}" \
           --reorder "${ORDER[@]}" \
           --add bracket left_pill_bg "${ORDER[@]}" \
           --set left_pill_bg background.color=0xcc1e1e2e \
                              background.corner_radius=20 \
                              background.height=36 \
                              background.padding_left=3 \
                              background.padding_right=3 \
                              background.blur_radius=20

# Status items (all but the clock) live on the built-in screen only. With the
# lid closed there is no built-in screen, so show them everywhere instead.
RIGHT_ARGS=()
for item in "${RIGHT_BUILTIN_ONLY[@]}"; do
  RIGHT_ARGS+=(--set "$item" display="${BUILTIN_SB:-all}")
done
sketchybar "${RIGHT_ARGS[@]}"

# Fill in highlights and app icons right away.
"$PLUGIN_DIR/space_windows.sh"

display_fingerprint > "$FINGERPRINT_FILE"
