#!/bin/bash
# Render every menu screen to the scratchpad: tests/shot_ui_screens.sh [screen...]
cd "$(dirname "$0")/.."
OUT=${OUT:-/tmp/claude-0/s/876931534889/scratchpad}
SCREENS=${@:-menu collection themes missions stats settings daily}
for s in $SCREENS; do
	SCREEN=$s SHOT_OUT=$OUT/$s.png RICH=${RICH:-1} timeout 120 xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 -s res://tests/shot_ui_menu.gd 2>&1 | grep -E "SCRIPT|ERROR|saved" | grep -v "ALSA\|status < 0"
done
