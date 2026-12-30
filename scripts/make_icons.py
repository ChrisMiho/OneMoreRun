"""Generates the panel's own header buttons: media/trash.tga (destroy a grey)
and media/flag.tga (start a new session), and the lead countdown's art:
media/crown.tga (gold, 128 x 128) and media/ring.tga (white, 512 x 512, tinted in
game), large enough to stay sharp at the 300% ring size.

Drawn to sit beside the game's own header icons (the cog, the note, the
refresh arrows): warm gold shading from light at the top to deep at the
bottom, and a dark brown outline (and dark slits in the can's body). 32 x 32,
uncompressed 32-bit TGA (what the game loads), sampled 4 x 4 per pixel for
soft edges. The colours are baked in; the panel does not tint it. Run from
the repo root:

    python scripts/make_icons.py
"""

import struct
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


def main():
    draw(can, "trash.tga")
    draw(flag, "flag.tga")
    draw(crown, "crown.tga", 128)
    ring()


if __name__ == "__main__":
    main()
