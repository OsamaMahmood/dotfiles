#!/bin/bash
# Highlights workspaces and fills each one with icons of the apps it holds.
#   focused workspace            strong highlight
#   visible on another monitor   soft highlight
#   laptop only (1 monitor)      empty workspaces are hidden, except the focused one
# Works with macOS /bin/bash 3.2 (no associative arrays).

source "$CONFIG_DIR/colors.sh"
source "$CONFIG_DIR/plugins/icon_map_fn.sh" > /dev/null 2>&1
# sketchybar-app-font v3 calls the function __icon_map; older maps call it icon_map.
type icon_map > /dev/null 2>&1 || icon_map() { __icon_map "$@"; }

WORKSPACES=(0 1 2 3 4 5 6 7 8 9 a b)

if [ -n "$FOCUSED_WORKSPACE" ]; then
  FOCUSED="$FOCUSED_WORKSPACE"
else
  FOCUSED=$(aerospace list-workspaces --focused)
fi
VISIBLE=" $(aerospace list-workspaces --monitor all --visible | tr '\n' ' ') "
MONITOR_COUNT=$(aerospace list-monitors --count)

for ws in "${WORKSPACES[@]}"; do eval "ICONS_$ws=' '"; done

# Single aerospace query for ALL windows
while IFS='|' read -r app ws; do
  [ -z "$app" ] && continue
  case " ${WORKSPACES[*]} " in
    *" $ws "*) ;;
    *) continue ;;
  esac
  icon_map "$app"
  eval "ICONS_$ws+=' $icon_result'"
done <<< "$(aerospace list-windows --all --format '%{app-name}|%{workspace}' 2>/dev/null)"

ARGS=()
for ws in "${WORKSPACES[@]}"; do
  eval "icon_strip=\"\${ICONS_$ws}\""

  # Hide empty workspaces when only the laptop screen is connected.
  drawing=on
  if [ "$icon_strip" = " " ]; then
    icon_strip=" —"
    [ "$MONITOR_COUNT" -le 1 ] && [ "$ws" != "$FOCUSED" ] && drawing=off
  fi

  if [ "$ws" = "$FOCUSED" ]; then
    ARGS+=(--set space.$ws drawing=$drawing label="$icon_strip"
                           background.drawing=on
                           background.color=0xff7c7f93
                           label.color=$WHITE
                           icon.color=$WHITE)
  elif [[ "$VISIBLE" == *" $ws "* ]]; then
    ARGS+=(--set space.$ws drawing=$drawing label="$icon_strip"
                           background.drawing=on
                           background.color=0x667c7f93
                           label.color=$WHITE
                           icon.color=$WHITE)
  else
    ARGS+=(--set space.$ws drawing=$drawing label="$icon_strip"
                           background.drawing=off
                           label.color=$ACCENT_COLOR
                           icon.color=$ACCENT_COLOR)
  fi
done
sketchybar "${ARGS[@]}" 2>/dev/null
