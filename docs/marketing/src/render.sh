#!/bin/sh
# Renders slides.html to the ten 1920x1080 PNGs one folder up. Needs Chrome.
# Usage (Git Bash, from this folder):  sh render.sh
# Edit the words and layout in slides.html; each <div class="slide" id="sN"> is one image,
# saved as NN-<name>, the Nth name below. A screenshot not yet in this folder renders as
# a labelled placeholder (shot list in ../README.md).
CHROME="${CHROME:-/c/Program Files/Google/Chrome/Application/chrome.exe}"
i=0
for n in hero glance-panel loot-bar overview loot runs records career reset more; do
	i=$((i + 1))
	out=$(printf '%02d-%s.png' "$i" "$n")
	"$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
		--window-size=1920,1080 --screenshot="$(cygpath -w "$PWD/../$out")" \
		"file:///$(cygpath -m "$PWD/slides.html")#$i" >/dev/null 2>&1
done
