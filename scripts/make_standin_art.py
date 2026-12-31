"""Generates the stand-in game's art (scripts/standin/art/*.png): a small glyph for
each Blizzard texture the addon names (src/ greps "Interface\\"), a dark tile for
item icons (item.png; the drawer adds the quality border) and the cave backdrop
(backdrop.png, 1366 x 768) the "game world" shots sit on. Blizzard's own art is
not in the repo and never copied: each glyph is an original simple shape that
reads as the same thing (a cog, a check, a star) at the size the addon draws it.

Glyphs are 64 x 64, sampled 4 x 4 per pixel, named after the texture's file name
lowercased, the way scripts/standin/draw.lua looks them up. The faction crests are
drawn into the part of the 64 x 64 texture that src/Theme.lua's tex coords show
(x 7..36, y 1..36); the rest stays clear. The backdrop is seeded and has no
random module in it, so every run writes the same bytes.

    python scripts/make_standin_art.py             # the art above
    python scripts/make_standin_art.py --tga-only  # media/*.tga -> build/standin/media/*.png

The second form is the build's (it leaves media/ untouched: it only reads it).
"""

import math
import struct
import sys
from pathlib import Path

from make_icons import in_ellipse, in_polygon, in_round_rect, mix, smooth, write_png

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "scripts" / "standin" / "art"
SIZE, SS = 64, 4

DARK = (24, 14, 6)             # outline
GOLD_HI, GOLD_LOW = (255, 220, 110), (196, 128, 24)


def seg_dist(x, y, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(x - ax - t * dx, y - ay - t * dy)


def gold(y):
    return mix(GOLD_HI, GOLD_LOW, min(max((y - 8) / 48, 0), 1))


def render(paint, size=SIZE):
    """Rows of RGBA for paint(x, y) -> (r, g, b, a in 0..1) or None, x, y on a 64 grid."""
    k = SIZE / size
    rows = []
    for py in range(size):
        row = bytearray()
        for px in range(size):
            r = g = b = a = 0.0
            for sy in range(SS):
                for sx in range(SS):
                    c = paint((px + (sx + 0.5) / SS) * k, (py + (sy + 0.5) / SS) * k)
                    if c:
                        w = c[3] if len(c) > 3 else 1.0
                        r += c[0] * w
                        g += c[1] * w
                        b += c[2] * w
                        a += w
            if a:
                row += bytes((round(r / a), round(g / a), round(b / a), round(255 * a / (SS * SS))))
            else:
                row += bytes(4)
        rows.append(row)
    return rows


def outlined(inside, fill, width=2.5):
    """A paint: fill(x, y) where inside(x, y, 0), a dark edge out to `width`."""
    def paint(x, y):
        if inside(x, y, 0):
            return fill(x, y)
        if inside(x, y, width):
            return DARK
        return None
    return paint


# --- Buttons ----------------------------------------------------------------

def arrow(up, colour_hi, colour_low):
    def inside(x, y, g):
        yy = y if up else 64 - y
        head = in_polygon(x, yy, [(32, 8 - g * 1.6), (54 + g * 1.6, 32 + g * 0.8), (10 - g * 1.6, 32 + g * 0.8)])
        shaft = 23 - g <= x <= 41 + g and 30 <= yy <= 56 + g
        return head or shaft

    return outlined(inside, lambda x, y: mix(colour_hi, colour_low, y / 64))


def gear():
    def inside(x, y, g):
        dx, dy = x - 32, y - 32
        d = math.hypot(dx, dy)
        if d < 9 - g:
            return False  # the hole
        a = math.atan2(dy, dx)
        tooth = math.cos(a * 8) > 0.15
        return d <= (27 if tooth else 21) + g

    return outlined(inside, lambda x, y: gold(y))


def refresh():
    """Two arrows chasing round a circle."""
    def inside(x, y, g):
        dx, dy = x - 32, y - 32
        d = math.hypot(dx, dy)
        a = math.degrees(math.atan2(dy, dx)) % 180  # the same for both halves
        if 15 - g <= d <= 23 + g and 25 - g * 3 <= a <= 160:
            return True
        # Each arrow head sits at the arc's start (0 and 180 degrees, shifted).
        for s in (1, -1):
            hx, hy = 32 + s * 19 * math.cos(math.radians(20)), 32 + s * 19 * math.sin(math.radians(20))
            tri = [(hx - s * 11 - g, hy), (hx + s * 11 + g, hy), (hx, hy - s * 12 - g * 1.5)]
            if in_polygon(x, y, tri):
                return True
        return False

    return outlined(inside, lambda x, y: gold(y))


def note():
    """A sheet of paper with its corner folded and three lines written on it."""
    def inside(x, y, g):
        return in_polygon(x, y, [(13 - g, 6 - g), (41 + g * 0.4, 6 - g), (52 + g, 17 - g * 0.4),
                                 (52 + g, 58 + g), (13 - g, 58 + g)])

    def fill(x, y):
        if in_polygon(x, y, [(41, 6), (41, 17), (52, 17)]):
            return (196, 170, 120)
        for ly in (26, 35, 44):
            if 19 <= x <= 46 and abs(y - ly) <= 1.4:
                return (110, 80, 40)
        return mix((250, 236, 196), (220, 196, 140), y / 64)

    return outlined(inside, fill)


def next_page():
    """A round button with a play arrow on it."""
    def paint(x, y):
        d = math.hypot(x - 32, y - 32)
        if in_polygon(x, y, [(25, 18), (46, 32), (25, 46)]):
            return gold(y)
        if in_polygon(x, y, [(22, 13), (51, 32), (22, 51)]):
            return DARK
        if d <= 25:
            return mix((70, 40, 18), (30, 16, 8), y / 64)
        if d <= 29:
            return gold(y)
        if d <= 30.5:
            return DARK
        return None

    return paint


def grabber(colour):
    """Three diagonal ridges in the bottom-right corner."""
    def paint(x, y):
        for c in (72, 90, 108):
            d = abs(x + y - c) / math.sqrt(2)
            if d <= 3 and x <= 60 and y <= 60:
                return colour if d <= 2 else DARK
        return None

    return paint


def check():
    def inside(x, y, g):
        return seg_dist(x, y, 10, 34, 26, 50) <= 6 + g or seg_dist(x, y, 26, 50, 54, 14) <= 6 + g

    return outlined(inside, lambda x, y: mix((150, 255, 110), (30, 170, 20), y / 64), 2)


# --- Crests (inside x 7..36, y 1..36, the part src/Theme.lua shows) ---------

def shield(x, y, g):
    """A shield in the crest area: square top, a point at the bottom."""
    return in_polygon(x, y, [(9 - g, 3 - g), (34 + g, 3 - g), (34 + g, 20), (21.5, 35 + g), (9 - g, 20)])


def horde():
    """A dark red shield with three black spikes rising from its foot."""
    def fill(x, y):
        for tip, foot in (((21.5, 6), (21.5, 31)), ((14, 10), (19, 28)), ((29, 10), (24, 28))):
            if seg_dist(x, y, *tip, *foot) <= 2.2 - (foot[1] - y) * 0.06:
                return (20, 10, 8)
        return mix((210, 40, 30), (110, 14, 10), y / 36)

    return outlined(shield, fill, 1.6)


def alliance():
    """A blue shield with a gold rim and a gold four-pointed star."""
    def fill(x, y):
        if not shield(x, y, -2):
            return gold(y * 1.6)
        sx, sy = x - 21.5, y - 17
        if abs(sx) * abs(sy) <= 6 and abs(sx) + abs(sy) <= 11:
            return gold(y * 1.6)
        return mix((60, 110, 220), (20, 40, 120), y / 36)

    return outlined(shield, fill, 1.6)


def star():
    """A five-pointed star (raid target 1)."""
    pts = []
    for i in range(10):
        r = 28 if i % 2 == 0 else 11.5
        a = math.radians(-90 + i * 36)
        pts.append((32 + r * math.cos(a), 34 + r * math.sin(a)))

    def inside(x, y, g):
        if g == 0:
            return in_polygon(x, y, pts)
        return in_polygon(x, y, pts) or any(
            seg_dist(x, y, *pts[i], *pts[(i + 1) % 10]) <= g for i in range(10))

    return outlined(inside, lambda x, y: mix((255, 246, 140), (230, 170, 10), y / 64), 2)


# --- Icon-style tiles (fill the square, as item icons do) -------------------

def tile(x, y):
    """The dark tile behind item icons."""
    c = mix((54, 50, 62), (16, 14, 20), y / 64)
    d = math.hypot((x - 26) / 34, (y - 22) / 34)
    return mix(c, (84, 78, 96), 0.35 * (1 - smooth(0.0, 1.0, d)))


def gem():
    """An amethyst: a hexagonal cut stone, its facets lit from the top left."""
    outer = [(32, 8), (52, 20), (52, 42), (32, 56), (12, 42), (12, 20)]
    table_ = [(32, 18), (42, 25), (42, 37), (32, 44), (22, 37), (22, 25)]

    def paint(x, y):
        if in_polygon(x, y, table_):
            return mix((230, 170, 255), (170, 90, 220), (y - 18) / 26)
        if in_polygon(x, y, outer):
            # Facet shade by the direction from the centre.
            a = math.atan2(y - 32, x - 32)
            light = 0.5 + 0.5 * math.cos(a + 2.3)
            return mix((70, 20, 110), (200, 120, 240), light)
        d = min(seg_dist(x, y, *outer[i], *outer[(i + 1) % 6]) for i in range(6))
        if d <= 2:
            return (30, 8, 44)
        return tile(x, y)

    return paint


def watch():
    """A gold pocket watch: a cream face, two hands, the crown on top."""
    def paint(x, y):
        d = math.hypot(x - 32, y - 35)
        if d <= 17:
            if seg_dist(x, y, 32, 35, 32, 24) <= 1.6 or seg_dist(x, y, 32, 35, 40, 39) <= 1.6:
                return (30, 20, 10)
            if any(abs(d - 14.5) <= 1 and abs(math.atan2(y - 35, x - 32) - math.radians(a)) < 0.08
                   for a in (-90, 0, 90, 180, -180)):
                return (90, 70, 40)
            return mix((255, 248, 226), (226, 210, 170), (y - 18) / 34)
        if d <= 22:
            return gold(y)
        if d <= 23.5:
            return DARK
        if in_round_rect(x, y, 28, 7, 36, 14, 2):
            return gold(y)
        if in_ellipse(x, y, 32, 10.5, 7, 6):
            return DARK
        return tile(x, y)

    return paint


GLYPHS = {
    "arrow-up-up": arrow(True, (140, 255, 120), (20, 160, 30)),
    "arrow-down-up": arrow(False, (255, 110, 90), (170, 20, 10)),
    "ui-optionsbutton": gear(),
    "ui-refreshbutton": refresh(),
    "ui-guildbutton-publicnote-up": note(),
    "ui-spellbookicon-nextpage-up": next_page(),
    "ui-chatim-sizegrabber-up": grabber((176, 176, 176)),
    "ui-chatim-sizegrabber-down": grabber((112, 112, 112)),
    "ui-chatim-sizegrabber-highlight": grabber((255, 255, 255)),
    "readycheck-ready": check(),
    "ui-pvp-horde": horde(),
    "ui-pvp-alliance": alliance(),
    "ui-raidtargetingicon_1": star(),
    "inv_misc_gem_amethyst_02": gem(),
    "inv_misc_pocketwatch_01": watch(),
    "item": tile,
}


# --- The backdrop -----------------------------------------------------------

BACK_W, BACK_H = 1366, 768
LOW = 4  # the cave is worked out at a quarter size and smoothed up
SEED = 1337


def hash01(ix, iy, seed=SEED):
    """A fixed pseudo-random number in 0..1 for a lattice point (integer hashing only)."""
    n = (ix * 374761393 + iy * 668265263 + seed * 982451653) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFFFF) / 0xFFFFFF


def value_noise(x, y, seed):
    ix, iy = math.floor(x), math.floor(y)
    fx, fy = x - ix, y - iy
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a, b = hash01(ix, iy, seed), hash01(ix + 1, iy, seed)
    c, d = hash01(ix, iy + 1, seed), hash01(ix + 1, iy + 1, seed)
    return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy


def fbm(x, y, seed, octaves=4):
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        total += amp * value_noise(x, y, seed + o * 17)
        norm += amp
        x, y, amp = x * 2.03, y * 2.03, amp * 0.5
    return total / norm


# Crystal clusters (centre x, y in backdrop px, size, purple or green).
CRYSTALS = [
    (150, 640, 70, "purple"), (260, 700, 46, "green"), (1180, 600, 80, "purple"),
    (1290, 690, 52, "green"), (90, 210, 40, "green"), (1240, 180, 44, "purple"),
    (640, 735, 38, "green"), (470, 690, 30, "purple"), (900, 715, 34, "purple"),
]


def cave_colour(x, y):
    """The cave at (x, y) in backdrop px, as (r, g, b) floats."""
    u, v = x / BACK_W, y / BACK_H
    # The open middle of the cave: an ellipse a little above centre, rock around it.
    opening = math.hypot((u - 0.5) / 0.46, (v - 0.47) / 0.42)
    rock = fbm(x / 140, y / 110, SEED)
    wall = smooth(0.62, 1.1, opening + (rock - 0.5) * 0.55)
    # Deep space: a dim purple haze, lighter toward the middle.
    haze = fbm(x / 260 + 7, y / 200, SEED + 101)
    far = mix((26, 16, 40), (52, 34, 72), (1 - opening * 0.8) * 0.7 + haze * 0.3)
    near = mix((8, 5, 12), (62, 44, 70), smooth(0.25, 0.8, rock))
    c = [far[i] + (near[i] - far[i]) * wall for i in range(3)]
    # A mossy floor, greener where it catches light.
    floor = smooth(0.72, 1.0, v + (fbm(x / 90, 3.1, SEED + 7) - 0.5) * 0.12)
    moss = fbm(x / 60, y / 40, SEED + 55)
    floor_c = mix((18, 34, 20), (46, 84, 40), moss)
    c = [c[i] + (floor_c[i] - c[i]) * floor * 0.85 for i in range(3)]
    # Crystal glows.
    for cx, cy, s, kind in CRYSTALS:
        d = math.hypot(x - cx, (y - cy) * 1.2) / (s * 2.6)
        if d < 1:
            glow = (150, 70, 210) if kind == "purple" else (70, 200, 110)
            t = (1 - d) ** 2 * 0.45
            c = [c[i] + (glow[i] - c[i]) * t for i in range(3)]
    return c


def crystal(x, y):
    """A crystal shard's colour at (x, y), or None; shards point up out of each cluster."""
    for cx, cy, s, kind in CRYSTALS:
        if abs(x - cx) > s or y > cy + s * 0.2 or y < cy - s * 1.3:
            continue
        for i in (1, 2, 0, 3):  # the tall middle shards first: they stand in front
            lean = (i - 1.5) * 0.16 + (hash01(i, cx, SEED) - 0.5) * 0.1
            h = s * ((1.0 if i in (1, 2) else 0.6) + 0.3 * hash01(i, cy, SEED + 3))
            w = s * 0.24
            bx = cx + (i - 1.5) * s * 0.3
            tip = (bx + lean * h, cy - h)
            pts = [(bx - w, cy + s * 0.15), tip, (bx + w, cy + s * 0.15)]
            if in_polygon(x, y, pts):
                hi, lo = ((210, 150, 255), (90, 40, 140)) if kind == "purple" else ((150, 255, 170), (30, 120, 60))
                side = 1 if x < bx + lean * (cy - y) else 0
                c = mix(lo, hi, 0.35 + 0.4 * side + 0.25 * (cy - y) / h)
                return [ch * 0.62 for ch in c]  # dim: the UI sits on it
    return None


def backdrop():
    lw, lh = BACK_W // LOW + 2, BACK_H // LOW + 2
    low = [[cave_colour(min(ix * LOW, BACK_W - 1), min(iy * LOW, BACK_H - 1)) for ix in range(lw)]
           for iy in range(lh)]
    rows = []
    for y in range(BACK_H):
        fy = y / LOW
        iy = int(fy)
        ty = fy - iy
        r0, r1 = low[iy], low[iy + 1]
        row = bytearray()
        for x in range(BACK_W):
            fx = x / LOW
            ix = int(fx)
            tx = fx - ix
            a, b, c, d = r0[ix], r0[ix + 1], r1[ix], r1[ix + 1]
            px = [(a[i] + (b[i] - a[i]) * tx) * (1 - ty) + (c[i] + (d[i] - c[i]) * tx) * ty for i in range(3)]
            shard = crystal(x + 0.5, y + 0.5)
            if shard:
                px = shard
            # Vignette and a little grain, so the flat dark does not band.
            vig = 1 - 0.45 * smooth(0.55, 1.25, math.hypot(x / BACK_W - 0.5, (y / BACK_H - 0.5) * 0.9) * 1.6)
            grain = (hash01(x, y, SEED + 999) - 0.5) * 4
            row += bytes(max(0, min(255, round(ch * vig + grain))) for ch in px)
            row += b"\xff"
        rows.append(row)
    return rows


# --- media/*.tga -> PNG -------------------------------------------------------

def read_tga(path):
    """An uncompressed 32-bit TGA (what make_icons.py writes) as (width, height, RGBA rows top-down)."""
    data = path.read_bytes()
    id_len, cmap, kind = data[0], data[1], data[2]
    width, height, depth, desc = struct.unpack("<HHBB", data[12:18])
    if cmap or kind != 2 or depth != 32:
        raise SystemExit(f"{path}: not an uncompressed 32-bit TGA")
    pixels = data[18 + id_len:18 + id_len + width * height * 4]
    rows = []
    for y in range(height):
        bgra = pixels[y * width * 4:(y + 1) * width * 4]
        row = bytearray(len(bgra))
        row[0::4], row[1::4], row[2::4], row[3::4] = bgra[2::4], bgra[1::4], bgra[0::4], bgra[3::4]
        rows.append(row)
    if not desc & 0x20:  # origin bottom-left
        rows.reverse()
    return width, height, rows


def tga_to_png():
    out = ROOT / "build" / "standin" / "media"
    out.mkdir(parents=True, exist_ok=True)
    for tga in sorted((ROOT / "media").glob("*.tga")):
        width, height, rows = read_tga(tga)
        write_png(out / (tga.stem + ".png"), width, rows, height)


def main():
    if "--tga-only" in sys.argv[1:]:
        tga_to_png()
        return
    ART.mkdir(parents=True, exist_ok=True)
    for name in sorted(GLYPHS):
        write_png(ART / (name + ".png"), SIZE, render(GLYPHS[name]))
    write_png(ART / "backdrop.png", BACK_W, backdrop(), BACK_H)


if __name__ == "__main__":
    main()
