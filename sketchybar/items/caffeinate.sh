#!/bin/bash

sketchybar --add item caffeinate right \
           --set caffeinate icon="" \
                            icon.font="Hack Nerd Font:Regular:16.0" \
                            icon.width=38 \
                            icon.padding_left=8 \
                            icon.padding_right=8 \
                            icon.align=center \
                            icon.highlight_color=0xfff9e2af \
                            label.drawing=off \
                            background.drawing=on \
                            update_freq=5 \
                            script="$PLUGIN_DIR/caffeinate.sh" \
                            click_script="$PLUGIN_DIR/caffeinate.sh toggle" \
           --subscribe caffeinate system_woke
