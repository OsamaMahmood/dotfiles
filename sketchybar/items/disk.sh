#!/bin/bash

sketchybar --add item disk right \
           --set disk icon="" \
                      icon.font="Hack Nerd Font:Regular:16.0" \
                      update_freq=60 \
                      background.drawing=on \
                      script="$PLUGIN_DIR/disk.sh" \
           --subscribe disk system_woke
