#!/bin/bash
# Workspace items (space.0 … space.b) are created per monitor by
# plugins/rebalance.sh, which sketchybarrc runs once all items exist and again
# whenever a display is plugged in or removed.

# Separator between the workspaces and the front app; shown on the active screen.
sketchybar --add item space_separator left                             \
           --set space_separator icon="􀆊"                                \
                                 icon.color=$ACCENT_COLOR                \
                                 icon.padding_left=5                     \
                                 label.drawing=off                       \
                                 background.drawing=off                  \
                                 display=active

# Hidden item that keeps highlights and app icons up to date.
# Window/app events update immediately. Polling also catches moves between
# AeroSpace workspaces that keep the same app focused, and startup ordering.
sketchybar --add item spaces_updater left                              \
           --set spaces_updater drawing=off                            \
                                update_freq=5                          \
                                script="$PLUGIN_DIR/space_windows.sh"  \
           --subscribe spaces_updater aerospace_workspace_change front_app_switched space_windows_change system_woke

# Hidden item that re-splits workspaces when monitors change.
sketchybar --add item display_watcher left                             \
           --set display_watcher drawing=off                           \
                                 script="$PLUGIN_DIR/rebalance.sh"     \
           --subscribe display_watcher display_change system_woke
