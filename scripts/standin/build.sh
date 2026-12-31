#!/bin/sh
# Builds every marketing image from the stand-in game, which runs src/ unchanged:
# the scene shots into docs/marketing/src/, then the ten slides from them.
# Needs LuaJIT (or Lua 5.1), Python and Chrome. Git Bash, from the repo root:
#   sh scripts/standin/build.sh
# LUA, PYTHON and CHROME override the programs (only LuaJIT is looked for: with
# Lua 5.1, set LUA=lua5.1 or its path); SKIP_SHOTS=1 takes no scene shots
# (the pages and slides are still built from the shots already there).
set -e
cd "$(dirname "$0")/../.."

CHROME="${CHROME:-/c/Program Files/Google/Chrome/Application/chrome.exe}"
if [ ! -x "$CHROME" ]; then
	echo "Chrome not found at $CHROME: set CHROME to its path" >&2
	exit 1
fi
export CHROME
PYTHON="${PYTHON:-python}"
if [ -z "$LUA" ]; then
	LUA=luajit
	command -v luajit >/dev/null 2>&1 || LUA="$HOME/AppData/Local/Programs/LuaJIT/bin/luajit.exe"
fi

OUT=build/standin
SHOTS=$OUT/shots
SRC=docs/marketing/src

"$PYTHON" scripts/make_standin_art.py --tga-only
"$LUA" scripts/standin/run.lua "$OUT"

# One screenshot of <name>.html, transparent around the addon's frames. The time
# budget lets the web font load before the picture is taken.
shoot() { # name width height scale file
	rm -f "$5"
	"$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor="$4" \
		--default-background-color=00000000 --virtual-time-budget=2000 --window-size="$2,$3" \
		--screenshot="$(cygpath -w "$PWD/$5")" "file:///$(cygpath -m "$PWD/$OUT/$1.html")" >/dev/null 2>&1 || true
	[ -s "$5" ]
}

# Headless Chrome now and then saves a partly painted page: a shot counts only
# when two in a row come out byte for byte the same.
steady() { # name width height scale
	last=$SHOTS/$1.last.png
	next=$SHOTS/$1.png
	shoot "$1" "$2" "$3" "$4" "$last" || rm -f "$last"
	for try in 1 2 3 4; do
		if shoot "$1" "$2" "$3" "$4" "$next" && cmp -s "$last" "$next"; then
			[ "$try" = 1 ] || echo "  $1: retaken until two shots matched ($((try + 1)) taken)"
			rm -f "$last"
			return 0
		fi
		[ ! -s "$next" ] || cp "$next" "$last"
	done
	echo "shot $1 failed: no two shots in a row matched" >&2
	return 1
}

if [ -z "$SKIP_SHOTS" ]; then
	mkdir -p "$SHOTS"
	while read -r name width height; do
		# A whole-screen shot at 3x would be a needlessly large file.
		scale=3
		[ "$width" -lt 1000 ] || scale=1.5
		steady "$name" "$width" "$height" "$scale"
		cp "$SHOTS/$name.png" "$SRC/$name.png"
		echo "shot $name (${width}x$height at ${scale}x)"
	done < "$OUT/sizes.txt"
fi

# A slide must never render with a picture missing.
missing=
for png in $(grep -o 'src="[^"]*\.png"' "$SRC/slides.html" | cut -d'"' -f2 | sort -u); do
	[ -s "$SRC/$png" ] || missing="$missing $png"
done
if [ -n "$missing" ]; then
	echo "slides.html needs pictures that are not in $SRC:$missing" >&2
	exit 1
fi

cd "$SRC"
sh render.sh
echo "slides rendered into docs/marketing/"
