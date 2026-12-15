#!/bin/bash

# APFS stores user files on the Data volume; show its available space in GiB.
FREE_SPACE=$(df -k /System/Volumes/Data 2>/dev/null | awk '
  NR == 2 && $4 ~ /^[0-9]+$/ { printf "%.0f GB free", $4 / 1048576 }
')

sketchybar --set "$NAME" label="${FREE_SPACE:-N/A}"
