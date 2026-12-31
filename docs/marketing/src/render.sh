#!/bin/sh
# Renders slides.html to the ten 1920x1080 PNGs one folder up. Needs Chrome.
# Usage (Git Bash, from this folder):  sh render.sh
# Edit the words and layout in slides.html; each <div class="slide" id="sN"> is one image,
# saved as NN-<name>, the Nth name below. A picture missing from this folder would
# render as a labelled placeholder, so build.sh refuses to render without every one
# (scene list in ../README.md). Exits 1 if any slide could not be rendered.
set -e
CHROME="${CHROME:-/c/Program Files/Google/Chrome/Application/chrome.exe}"
if [ ! -x "$CHROME" ]; then
	echo "Chrome not found at $CHROME: set CHROME to its path" >&2
	exit 1
fi

shoot() { # slide-number file
	rm -f "$2"
	"$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
		--virtual-time-budget=2000 --window-size=1920,1080 --screenshot="$(cygpath -w "$PWD/$2")" \
		"file:///$(cygpath -m "$PWD/slides.html")#$1" >/dev/null 2>&1 || true
	[ -s "$2" ]
}

# Headless Chrome now and then saves a partly painted page: a slide counts only
# when two renders in a row come out byte for byte the same.
steady() { # slide-number out
	last="$2.last.png"
	shoot "$1" "$last" || rm -f "$last"
	for try in 1 2 3 4; do
		if shoot "$1" "$2" && cmp -s "$last" "$2"; then
			[ "$try" = 1 ] || echo "  slide $1: retaken until two renders matched ($((try + 1)) taken)"
			rm -f "$last"
			return 0
		fi
		[ ! -s "$2" ] || cp "$2" "$last"
	done
	rm -f "$last" "$2"
	echo "slide $1 failed: no two renders in a row matched" >&2
	return 1
}

i=0
for n in hero glance-panel loot-bar overview loot runs records career reset more; do
	i=$((i + 1))
	out=$(printf '../%02d-%s.png' "$i" "$n")
	steady "$i" "$out"
done
