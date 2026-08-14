#!/usr/bin/env bash
set -e

pkill -x mpvpaper 2>/dev/null || true
pkill -x hyprpaper 2>/dev/null || true
sleep 0.1
nohup hyprpaper >/dev/null 2>&1 &
