#!/bin/bash

set -e
umask 077

STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/sketchybar"
PID_FILE="$STATE_DIR/caffeinate.pid"
NAME="${NAME:-caffeinate}"
# BSD pgrep excludes ancestors by default. The bar is an ancestor when it
# launches this script for a click, so include ancestors explicitly.
BAR_PID="$(/usr/bin/pgrep -a -u "$UID" -x sketchybar 2>/dev/null | head -n 1)"
mkdir -p "$STATE_DIR"

# A PID alone may be stale or reused. Only control our exact command, which
# watches this bar process so that quitting SketchyBar also releases sleep.
is_active() {
  [[ -f "$PID_FILE" ]] || return 1
  read -r PID < "$PID_FILE" || return 1
  [[ "$PID" =~ ^[0-9]+$ && -n "$BAR_PID" ]] || return 1
  [[ "$(ps -p "$PID" -o args= 2>/dev/null)" == "/usr/bin/caffeinate -di -w $BAR_PID" ]]
}

if [[ "${1:-status}" == toggle ]]; then
  if is_active; then
    kill "$PID" 2>/dev/null || true
    rm -f "$PID_FILE"
  else
    if [[ -z "$BAR_PID" ]]; then
      echo 'Cannot enable caffeinate: SketchyBar is not running.' >&2
      exit 1
    fi
    # Prevent idle display and system sleep on both battery and AC power.
    nohup /usr/bin/caffeinate -di -w "$BAR_PID" </dev/null >/dev/null 2>&1 &
    printf '%s\n' "$!" > "$PID_FILE"
    # Wait for nohup to exec caffeinate before reporting its state.
    for attempt in {1..10}; do
      if is_active; then break; fi
      sleep 0.05
    done
    if ! is_active; then
      rm -f "$PID_FILE"
      echo 'Failed to start caffeinate.' >&2
      exit 1
    fi
  fi
fi

if is_active; then
  sketchybar --set "$NAME" icon.highlight=on
else
  sketchybar --set "$NAME" icon.highlight=off
fi
