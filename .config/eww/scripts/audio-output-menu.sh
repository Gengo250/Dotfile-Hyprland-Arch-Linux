#!/usr/bin/env sh
# The compositor owns the menu process, independently of Eww's click timeout.
exec hyprctl dispatch 'hl.dsp.exec_cmd("python3 ~/.config/eww/scripts/audio-output.py --menu")'
