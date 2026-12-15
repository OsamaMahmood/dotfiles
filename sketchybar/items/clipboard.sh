#!/bin/bash

sketchybar --add item clipboard right \
           --set clipboard icon="􀉄" \
                          icon.font="SF Pro:Regular:16.0" \
                          icon.width=36 \
                          icon.align=center \
                          icon.padding_left=8 \
                          icon.padding_right=8 \
                          label.drawing=off \
                          background.drawing=on \
                          click_script="$PLUGIN_DIR/clipboard.sh"

# The pinned app font has no Maccy glyph. Use its native application icon,
# keeping a clipboard symbol as a fallback if Maccy is not installed.
if [[ -d /Applications/Maccy.app || -d "$HOME/Applications/Maccy.app" ]]; then
  sketchybar --set clipboard icon="" \
                            icon.background.drawing=on \
                            icon.background.image=app.org.p0deje.Maccy \
                            icon.background.image.scale=0.6 \
                            icon.background.image.padding_left=8 \
                            icon.background.image.padding_right=8 \
                            icon.background.image.drawing=on
fi
