#!/bin/sh
# Renders slides.html to the seven 1920x1080 PNGs one folder up. Needs Chrome.
# Usage (Git Bash, from this folder):  sh render.sh
# Edit the words and layout in slides.html; each <div class="slide" id="sN"> is one image.
CHROME="${CHROME:-/c/Program Files/Google/Chrome/Application/chrome.exe}"
i=0
for n in hero glance-panel overview loot runs records career; do
	i=$((i + 1))
	"$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
		--window-size=1920,1080 --screenshot="$(cygpath -w "$PWD/../0$i-$n.png")" \
		"file:///$(cygpath -m "$PWD/slides.html")#$i" >/dev/null 2>&1
done
