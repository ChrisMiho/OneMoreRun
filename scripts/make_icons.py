"""Generates the panel's own header buttons: media/trash.tga (destroy a grey)
and media/flag.tga (start a new session), the lead countdown's art:
media/crown.tga (gold, 128 x 128) and media/ring.tga (white, 512 x 512, tinted in
game), large enough to stay sharp at the 300% ring size, and the addon's icon
(media/icon.tga and docs/marketing/icon.png, see logo()).

Drawn to sit beside the game's own header icons (the cog, the note, the
refresh arrows): warm gold shading from light at the top to deep at the
bottom, and a dark brown outline (and dark slits in the can's body). 32 x 32,
uncompressed 32-bit TGA (what the game loads), sampled 4 x 4 per pixel for
soft edges. The colours are baked in; the panel does not tint it. Run from
the repo root:

    python scripts/make_icons.py
"""

import math
import struct
import zlib
from pathlib import Path

SIZE, SS = 32, 4
OUTLINE = 1.4  # px of dark edge around the can
TOP_GOLD = (255, 222, 96)
LOW_GOLD = (204, 124, 8)
EDGE = (38, 22, 6)


def can(x, y, grow=0.0, slits=True):
    """Whether (x, y), in pixels from the top-left, is on the can; `grow` widens it."""
    g = grow
    if 12.5 - g <= x <= 19.5 + g and 3.5 - g <= y <= 7 + g:  # handle
        return True
    if 5 - g <= x <= 27 + g and 7 - g <= y <= 10.5 + g:  # lid
        return True
    if 12 - g <= y <= 28.5 + g:  # body, narrowing to the bottom
        t = min(max((y - 12) / 16.5, 0), 1)
        left, right = 7 + 1.5 * t - g, 25 - 1.5 * t + g
        if left <= x <= right:
            if slits:
                for slit in (12.3, 16, 19.7):
                    if slit - 0.75 <= x <= slit + 0.75 and 14.5 <= y <= 26:
                        return False
            return True
    return False


def flag(x, y, grow=0.0, slits=True):
    """Whether (x, y) is on the flag: a pole and a swallowtailed pennant; `grow` widens it."""
    g = grow
    if 7 - g <= x <= 9.5 + g and 3.5 - g <= y <= 29 + g:  # pole
        return True
    if 9.5 - g <= x <= 26.5 + g and 5 - g <= y <= 18 + g:  # cloth, the tail cut into it
        notch = 26.5 - 6 * (1 - abs(y - 11.5) / 6.5)
        return x <= notch + g
    return False


def crown(x, y, grow=0.0, slits=True):
    """Whether (x, y) is on the crown: three points over a band, a jewel on each point."""
    g = grow
    for cx, cy in ((6, 7.5), (16, 4.5), (26, 7.5)):  # jewels
        if (x - cx) ** 2 + (y - cy) ** 2 <= (2.2 + g) ** 2:
            return True
    if not (6 - g <= x <= 26 + g and y <= 26 + g):
        return False
    # The top edge runs point, valley, point, valley, point.
    edge = ((6, 9), (11, 16), (16, 6), (21, 16), (26, 9))
    cx = min(max(x, 6), 26)
    for (x0, y0), (x1, y1) in zip(edge, edge[1:]):
        if x0 <= cx <= x1:
            top = y0 + (y1 - y0) * (cx - x0) / (x1 - x0)
            break
    if y < top - g:
        return False
    if slits and 20 <= y <= 21.2 and 7.5 <= x <= 24.5:  # the line above the band
        return False
    return True


def mix(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def draw(shape, name, size=SIZE):
    """Draws `shape` (laid out on a 32 px grid) at `size` px square."""
    pixels = bytearray()
    n = SS * SS
    k = SIZE / size
    for py in range(size):
        for px in range(size):
            fill = edge = 0
            for sx in range(SS):
                for sy in range(SS):
                    x, y = (px + (sx + 0.5) / SS) * k, (py + (sy + 0.5) / SS) * k
                    if shape(x, y):
                        fill += 1
                    elif shape(x, y, OUTLINE, slits=False):
                        edge += 1
            covered = fill + edge
            if covered == 0:
                pixels += bytes((0, 0, 0, 0))
                continue
            # A highlight on the lid and the left of the body, like lit metal.
            t = min(max((py * k - 3) / 25, 0), 1)
            gold = mix(TOP_GOLD, LOW_GOLD, t)
            if px * k <= 10 and py * k >= 12:
                gold = mix(gold, (255, 240, 170), 0.2)
            r, g, b = mix(EDGE, gold, fill / covered)
            pixels += bytes((b, g, r, round(255 * covered / n)))  # BGRA
    write(name, size, pixels)


def write(name, size, pixels):
    # Origin top-left (descriptor bit 5) with 8 alpha bits.
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    out = Path(__file__).resolve().parent.parent / "media" / name
    out.write_bytes(header + bytes(pixels))
    print("wrote", out)


RING = 512           # px square: sharp up to the 300% size setting
RING_IN = 0.80       # inner edge, as a share of the outer radius


def ring():
    """A white ring with soft edges: the countdown's track and, as the Cooldown
    frame's swipe texture, its sweep. The addon tints it."""
    pixels = bytearray()
    n = SS * SS
    half = RING / 2
    outer, inner = half - 1, (half - 1) * RING_IN
    for py in range(RING):
        for px in range(RING):
            on = 0
            for sx in range(SS):
                for sy in range(SS):
                    dx, dy = px + (sx + 0.5) / SS - half, py + (sy + 0.5) / SS - half
                    if inner * inner <= dx * dx + dy * dy <= outer * outer:
                        on += 1
            pixels += bytes((255, 255, 255, round(255 * on / n)))
    write("ring.tga", RING, pixels)


# The addon's icon: a stack of gold coins wearing the lead ring's crown, on a dark
# rounded tile with a gold frame (the panel's colours). Laid out on a unit square;
# the user picked it from three mock-ups (Dec 30). Written twice: media/icon.tga,
# 64 x 64, the game's AddOns list icon (the .toc's IconTexture), and
# docs/marketing/icon.png, 512 x 512, the CurseForge logo (docs are not shipped).

BG_TOP, BG_LOW = (52, 24, 18), (22, 10, 8)
FRAME = (196, 146, 58)
GLOW = (255, 170, 60)
COIN_HI, COIN, COIN_LOW = (255, 226, 120), (236, 176, 52), (168, 98, 14)
RIDGE, SHINE, LINE = (140, 78, 10), (255, 244, 196), (46, 24, 6)
JEWEL = (200, 40, 40)

TILE_R = 0.18           # corner radius of the tile
FRAME_IN, FRAME_W = 0.035, 0.012
COIN_RX = 0.2           # a coin's half width
COINS, BASE_X, BASE_Y, LEAN = 5, 0.5, 0.77, 0.6


def in_round_rect(x, y, x0, y0, x1, y1, r):
    if x < x0 or x > x1 or y < y0 or y > y1:
        return False
    cx = min(max(x, x0 + r), x1 - r)
    cy = min(max(y, y0 + r), y1 - r)
    return (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def in_ellipse(x, y, cx, cy, rx, ry):
    return ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1


def in_polygon(x, y, pts):
    inside = False
    j = len(pts) - 1
    for i in range(len(pts)):
        xi, yi = pts[i]
        xj, yj = pts[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


def coins():
    """Each coin's centre, bottom first: a slight wobble up the stack."""
    rx = COIN_RX
    h = rx * 0.30
    return [(BASE_X + LEAN * rx * math.sin(i * 1.7) * 0.12 + LEAN * i * rx * 0.03, BASE_Y - i * h)
            for i in range(COINS)]


def coin_colour(x, y, cx, cy):
    """The colour of one coin at (x, y), or None off it. Seen from slightly above."""
    rx = COIN_RX
    ry, h, o = rx * 0.36, rx * 0.30, rx * 0.05
    # The top face, drawn over the band.
    if in_ellipse(x, y, cx, cy, rx + o, ry + o):
        if not in_ellipse(x, y, cx, cy, rx, ry):
            return LINE
        if in_ellipse(x, y, cx - rx * 0.3, cy - ry * 0.4, rx * 0.2, ry * 0.15):
            return SHINE
        if in_ellipse(x, y, cx, cy, rx * 0.64, ry * 0.64):
            return COIN
        if in_ellipse(x, y, cx, cy, rx * 0.78, ry * 0.78):
            return COIN_HI
        return COIN
    # The band: a box down to a lower half ellipse, ridged.
    on_band = (cx - rx <= x <= cx + rx and cy <= y <= cy + h) or in_ellipse(x, y, cx, cy + h, rx, ry)
    if on_band:
        for i in range(-8, 9):
            a = i / 9 * math.pi / 2
            rxi = cx + rx * math.sin(a) * 0.98
            if abs(x - rxi) <= rx * 0.0125 and cy + ry * 0.2 <= y <= cy + h + ry * 0.6 * math.cos(a):
                return RIDGE
        return COIN_LOW
    on_edge = (cx - rx - o <= x <= cx + rx + o and cy - o <= y <= cy + h) or \
        in_ellipse(x, y, cx, cy + h, rx + o, ry + o)
    return LINE if on_edge else None


def crown_colour(x, y, cx, cy):
    """The crown from crown(), scaled to sit on the top coin; None off it."""
    k = COIN_RX * 1.3 / 20

    def p(px, py):
        return (cx + (px - 16) * k, cy + (py - 16) * k)

    for jx, jy in ((6, 7.5), (16, 4.5), (26, 7.5)):
        jcx, jcy = p(jx, jy)
        r = 2.4 * k
        if (x - jcx) ** 2 + (y - jcy) ** 2 <= r * r:
            return COIN_HI
        if (x - jcx) ** 2 + (y - jcy) ** 2 <= (r + 0.6 * k) ** 2:
            return LINE
    jcx, jcy = p(16, 22.6)
    if (x - jcx) ** 2 + (y - jcy) ** 2 <= (1.6 * k) ** 2:
        return JEWEL
    inner = [p(7.2, 11.5), p(11, 17.6), p(16, 8.6), p(21, 17.6), p(24.8, 11.5), p(24.8, 24.8), p(7.2, 24.8)]
    if in_polygon(x, y, inner):
        x0, y0 = p(7.2, 20.5)
        if y >= y0:
            return COIN_LOW
        if abs(y - p(0, 20.2)[1]) <= 0.45 * k:
            return LINE
        return COIN
    outer = [p(6, 9), p(11, 16), p(16, 6), p(21, 16), p(26, 9), p(26, 26), p(6, 26)]
    return LINE if in_polygon(x, y, outer) else None


def smooth(a, b, t):
    t = min(max((t - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)


def logo_colour(x, y, stack, top):
    """The icon's colour at (x, y) in the unit square as (r, g, b, a), a in 0..1."""
    if not in_round_rect(x, y, 0, 0, 1, 1, TILE_R):
        return None
    crown_at = (BASE_X, top[1] - COIN_RX * 0.6)
    c = crown_colour(x, y, *crown_at)
    if c is None:
        for cx, cy in reversed(stack):  # the top coin covers the ones below
            c = coin_colour(x, y, cx, cy)
            if c:
                break
    if c is None:
        m, w = FRAME_IN, FRAME_W
        r = TILE_R - m
        if in_round_rect(x, y, m - w / 2, m - w / 2, 1 - m + w / 2, 1 - m + w / 2, r + w / 2) and \
                not in_round_rect(x, y, m + w / 2, m + w / 2, 1 - m - w / 2, 1 - m - w / 2, r - w / 2):
            c = FRAME
        else:
            c = mix(BG_TOP, BG_LOW, y)
            d = math.hypot((x - 0.5) / 0.32, (y - 0.56) / 0.34)
            c = mix(c, GLOW, 0.27 * (1 - smooth(0.3, 1.4, d)))
    return c + (1,)


def logo(size, ss):
    """The icon at `size` px square, sampled `ss` x `ss` per pixel, as top-down RGBA rows."""
    stack = coins()
    top = stack[-1]
    rows = []
    for py in range(size):
        row = bytearray()
        for px in range(size):
            r = g = b = a = 0.0
            for sy in range(ss):
                for sx in range(ss):
                    c = logo_colour((px + (sx + 0.5) / ss) / size, (py + (sy + 0.5) / ss) / size, stack, top)
                    if c:
                        r += c[0]
                        g += c[1]
                        b += c[2]
                        a += 1
            n = ss * ss
            if a:
                row += bytes((round(r / a), round(g / a), round(b / a), round(255 * a / n)))
            else:
                row += bytes(4)
        rows.append(row)
    return rows


def write_png(path, size, rows, height=None):
    """Writes top-down RGBA rows as a PNG, `size` px wide and `height` (default `size`) high."""
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    raw = b"".join(b"\x00" + bytes(row) for row in rows)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, height or size, 8, 6, 0, 0, 0)) + \
        chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)
    print("wrote", path)


def icons():
    rows = logo(64, 6)
    pixels = bytearray()
    for row in rows:
        for i in range(0, len(row), 4):
            pixels += bytes((row[i + 2], row[i + 1], row[i], row[i + 3]))  # BGRA
    write("icon.tga", 64, pixels)
    out = Path(__file__).resolve().parent.parent / "docs" / "marketing" / "icon.png"
    write_png(out, 512, logo(512, 3))


def main():
    draw(can, "trash.tga")
    draw(flag, "flag.tga")
    draw(crown, "crown.tga", 128)
    ring()
    icons()


if __name__ == "__main__":
    main()
