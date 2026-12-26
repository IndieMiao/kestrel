"""Procedural 24x24 pixel-art UI icons for the UI framework (KES-C-79).

Programmatic placeholders only: no provider, no network, no paid generation. Every icon is drawn on a
24x24 grid with the kestrel32 palette (art/pixelart.json), then gets a 1-px #140c1c outline on every
transparent pixel 4-adjacent to a coloured one, matching game/assets/pixel/ui/icon_*.png.

Usage:
  python3 tools/ui_icons.py write          (re)write game/assets/pixel/icons/*.png + icons.pixel.json
  python3 tools/ui_icons.py check          regenerate in memory and compare with disk (exit 1 on mismatch)
  python3 tools/ui_icons.py sheet OUT.png  4x nearest-neighbour contact sheet for review
"""
import hashlib
import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import pngio  # noqa: E402

ROOT = HERE.parent
OUT_DIR = ROOT / 'game' / 'assets' / 'pixel' / 'icons'
PACK = 'icons.pixel.json'
CARD = 'KES-C-79'
SIZE = 24
OUTLINE = '#140c1c'

PALETTE = [
    '#140c1c', '#3b2d3f', '#6b5a6e', '#a89aa6', '#f2ece4', '#5a2e1e', '#8c4a2c', '#c77b45',
    '#eab486', '#ffe0b8', '#6e1a26', '#b4283a', '#e8503c', '#ff9070', '#e07a1c', '#f5b331',
    '#fff07a', '#c8962e', '#1e3a2a', '#2f6b3a', '#5aa83c', '#a8dc54', '#1a4a5a', '#2a8a8a',
    '#5ee0d0', '#1c2a6e', '#2e52b8', '#5a8ae8', '#a0c8ff', '#4a2468', '#8a4ab8', '#d68ae0',
]

# One-letter keys for hand-written spans.
KEY = {
    'K': '#140c1c', 'd': '#3b2d3f', 'g': '#6b5a6e', 's': '#a89aa6', 'w': '#f2ece4',
    'B': '#5a2e1e', 'b': '#8c4a2c', 'o': '#c77b45', 't': '#eab486', 'c': '#ffe0b8',
    'r': '#6e1a26', 'R': '#b4283a', 'e': '#e8503c', 'p': '#ff9070', 'O': '#e07a1c',
    'y': '#f5b331', 'Y': '#fff07a', 'G': '#c8962e', 'n': '#1e3a2a', 'm': '#2f6b3a',
    'l': '#5aa83c', 'L': '#a8dc54', 'u': '#1a4a5a', 'q': '#2a8a8a', 'Q': '#5ee0d0',
    'N': '#1c2a6e', 'v': '#2e52b8', 'V': '#5a8ae8', 'i': '#a0c8ff', 'x': '#4a2468',
    'z': '#8a4ab8', 'Z': '#d68ae0',
}
assert sorted(KEY.values()) == sorted(PALETTE)


class Canvas:
    """24x24 grid of palette keys (see KEY) or None for transparent."""

    def __init__(self):
        self.p = [[None] * SIZE for _ in range(SIZE)]

    def set(self, x, y, c):
        if 0 <= x < SIZE and 0 <= y < SIZE:
            self.p[y][x] = c

    def get(self, x, y):
        if 0 <= x < SIZE and 0 <= y < SIZE:
            return self.p[y][x]
        return None

    def fill(self, pred, col):
        """Paint every pixel (x, y) with pred(x, y) true; col is a key or a function (x, y) -> key."""
        for y in range(SIZE):
            for x in range(SIZE):
                if pred(x, y):
                    c = col(x, y) if callable(col) else col
                    if c is not None:
                        self.p[y][x] = c

    def rect(self, x0, y0, x1, y1, col):
        self.fill(lambda x, y: x0 <= x <= x1 and y0 <= y <= y1, col)

    def disc(self, cx, cy, r, col):
        self.fill(lambda x, y: (x - cx) ** 2 + (y - cy) ** 2 <= r * r, col)

    def ring(self, cx, cy, r_out, r_in, col):
        self.fill(lambda x, y: r_in * r_in < (x - cx) ** 2 + (y - cy) ** 2 <= r_out * r_out, col)

    def poly(self, pts, col):
        """Fill a polygon; pts in continuous coords where pixel x spans [x, x+1]."""
        self.fill(lambda x, y: inside(pts, x + 0.5, y + 0.5), col)

    def line(self, x0, y0, x1, y1, col, brush=0):
        """Bresenham line; brush > 0 stamps a (2*brush+1) square at every step."""
        dx, dy = abs(x1 - x0), -abs(y1 - y0)
        sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
        err = dx + dy
        while True:
            for by in range(-brush, brush + 1):
                for bx in range(-brush, brush + 1):
                    self.set(x0 + bx, y0 + by, col)
            if x0 == x1 and y0 == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x0 += sx
            if e2 <= dx:
                err += dx
                y0 += sy

    def spans(self, rows):
        """rows: list of (y, x, text); '.' and ' ' are skipped, other chars are KEY letters."""
        for y, x, text in rows:
            for i, ch in enumerate(text):
                if ch not in '. ':
                    self.set(x + i, y, ch)

    def mirror_x(self, remap=None):
        """Copy the left half (x 0..11) onto the right half, optionally remapping keys."""
        remap = remap or {}
        for y in range(SIZE):
            for x in range(SIZE // 2):
                c = self.p[y][x]
                self.p[y][SIZE - 1 - x] = remap.get(c, c) if c is not None else None

    def erase(self, pred):
        for y in range(SIZE):
            for x in range(SIZE):
                if pred(x, y):
                    self.p[y][x] = None

    def recolor(self, pred, remap):
        for y in range(SIZE):
            for x in range(SIZE):
                c = self.p[y][x]
                if c is not None and pred(x, y) and c in remap:
                    self.p[y][x] = remap[c]

    def outline(self):
        """Paint K on transparent pixels 4-adjacent to a non-K pixel (idempotent, so layers can stack)."""
        add = []
        for y in range(SIZE):
            for x in range(SIZE):
                if self.p[y][x] is None and any(
                        self.get(x + dx, y + dy) not in (None, 'K') for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    add.append((x, y))
        for x, y in add:
            self.p[y][x] = 'K'
        return self

    def paste(self, other):
        for y in range(SIZE):
            for x in range(SIZE):
                if other.p[y][x] is not None:
                    self.p[y][x] = other.p[y][x]
        return self

    def bbox(self):
        pts = [(x, y) for y in range(SIZE) for x in range(SIZE) if self.p[y][x] is not None]
        if not pts:
            return None
        xs, ys = [p[0] for p in pts], [p[1] for p in pts]
        return min(xs), min(ys), max(xs), max(ys)

    def rgba(self):
        out = bytearray(SIZE * SIZE * 4)
        for y in range(SIZE):
            for x in range(SIZE):
                c = self.p[y][x]
                if c is not None:
                    h = KEY[c]
                    i = (y * SIZE + x) * 4
                    out[i:i + 4] = bytes([int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16), 255])
        return bytes(out)


def inside(pts, px, py):
    """Even-odd point-in-polygon."""
    res = False
    n = len(pts)
    for i in range(n):
        x0, y0 = pts[i]
        x1, y1 = pts[(i + 1) % n]
        if (y0 > py) != (y1 > py):
            xi = x0 + (py - y0) * (x1 - x0) / (y1 - y0)
            if px < xi:
                res = not res
    return res


def layer(draw):
    """Draw into a fresh canvas and outline it, so stacked parts get their own dark edge."""
    c = Canvas()
    draw(c)
    return c.outline()


def angle_cw(x, y, cx, cy):
    """Angle in degrees, 0 = up (12 o'clock), increasing clockwise."""
    return math.degrees(math.atan2(x - cx, -(y - cy))) % 360


# ---------------------------------------------------------------- icons

def icon_scrap(c):
    def ingot(x0, y0, w, top, front):
        """Ingot seen from above-front: tapered light top face over a straight darker front face."""
        def draw(k):
            for i in range(top):
                inset = top - 1 - i
                left, right = x0 + inset, x0 + w - 1 - inset
                for x in range(left, right + 1):
                    if i == 0 or x == left:
                        col = 'w'
                    elif x == right:
                        col = 'g'
                    else:
                        col = 's'
                    k.set(x, y0 + i, col)
            for i in range(front):
                for x in range(x0, x0 + w):
                    col = 'd' if i == front - 1 or x >= x0 + w - 2 else 'g'
                    k.set(x, y0 + top + i, col)
        return layer(draw)
    c.paste(ingot(3, 12, 18, 4, 4))
    c.paste(ingot(6, 5, 12, 3, 3))


def icon_talent_point(c):
    cx, cy, a, b = 11.5, 11.5, 6.6, 8.6

    def col(x, y):
        left, top = x < 12, y < 12
        if top and left:
            return 'Q'
        if top:
            return 'q'
        if left:
            return 'q'
        return 'u'
    c.fill(lambda x, y: abs(x - cx) / a + abs(y - cy) / b <= 1.0, col)
    c.spans([(7, 10, 'w'), (8, 9, 'ww'), (9, 9, 'w')])


def icon_shard(c):
    def big(k):
        pts = [(13.5, 2), (18, 8), (16, 21), (9, 21), (8, 9)]
        k.poly(pts, lambda x, y: 'Z' if x + 0.5 < 13.5 - (y - 2) * 0.05 else 'z')
        k.fill(lambda x, y: k.get(x, y) == 'z' and (x >= 16 or y >= 19), 'x')
        k.spans([(5, 12, 'w'), (6, 11, 'w'), (7, 11, 'w')])

    def small(k):
        pts = [(5, 10), (8.5, 14), (8.5, 21), (3, 21), (3, 14)]
        k.poly(pts, lambda x, y: 'z' if x < 5 else 'x')
        k.set(4, 13, 'Z')
    c.paste(layer(small))
    c.paste(layer(big))


def icon_attack(c):
    streaks = [((15, 3), (5, 13)), ((20, 4), (5, 19)), ((20, 10), (11, 19))]
    for (x0, y0), (x1, y1) in streaks:
        n = max(abs(x1 - x0), abs(y1 - y0))
        for s in range(n + 1):
            t = s / n
            x = round(x0 + (x1 - x0) * t)
            y = round(y0 + (y1 - y0) * t)
            c.set(x, y, 'w')
            if 0.2 <= t <= 0.85:
                c.set(x + 1, y, 'Y')
                c.set(x, y + 1, 'Y')
            if 0.35 <= t <= 0.7:
                c.set(x + 1, y + 1, 'y')


def icon_cooldown(c):
    cx, cy = 11.5, 11.5
    # pie timer: blue face, white elapsed wedge from 12 o'clock clockwise to 135 degrees
    c.disc(cx, cy, 8.3, lambda x, y: 'v' if (x - cx) + (y - cy) > 6 else 'V')
    c.disc(cx, cy, 6.9, 'i')
    c.fill(lambda x, y: (x - cx) ** 2 + (y - cy) ** 2 <= 6.9 ** 2 and angle_cw(x, y, cx, cy) < 135, 'w')
    c.line(11, 11, 11, 5, 'N')
    c.line(12, 12, 16, 16, 'N')
    c.rect(11, 11, 12, 12, 'N')


def icon_speed(c):
    c.spans([
        (5, 9, 'ttttttt'),
        (6, 9, 'ooooooo'),
        (7, 9, 'bbbbbbb'),
        (8, 10, 'ottoob'),
        (9, 10, 'otoobb'),
        (10, 10, 'otoobb'),
        (11, 10, 'otoobb'),
        (12, 10, 'otoooob'),
        (13, 10, 'otooooob'),
        (14, 10, 'ootoooottb'),
        (15, 10, 'ooooooooooo'),
        (16, 10, 'bbbbbbbbbbb'),
        (17, 9, 'BBBBBBBBBBBB'),
    ])

    def lines(k):
        k.spans([(9, 3, 'ssww'), (12, 3, 'ssww'), (15, 4, 'ssw')])
    c.paste(layer(lines))


def icon_radius(c):
    cx, cy = 11.5, 11.5
    c.ring(cx, cy, 8.2, 6.0, lambda x, y: 'Q' if angle_cw(x, y, cx, cy) > 200 or angle_cw(x, y, cx, cy) < 20 else 'q')
    c.rect(10, 10, 13, 13, 'Q')
    c.set(10, 10, 'w')
    c.set(11, 10, 'w')
    c.set(10, 11, 'w')
    c.rect(13, 13, 13, 13, 'q')


def icon_wave(c):
    for (y, x1) in ((4, 20), (10, 16), (16, 12)):
        c.rect(3, y, x1, y + 3, lambda x, yy, y=y: 'Q' if yy < y + 2 else 'q')
        c.set(x1, y, None)
        c.set(x1, y + 3, None)
        c.set(4, y, 'w')
        c.set(5, y, 'w')
        c.set(4, y + 1, 'w')


def icon_stage(c):
    def pole(k):
        k.rect(5, 4, 6, 19, lambda x, y: 'w' if x == 5 else 's')
        k.rect(4, 20, 8, 20, 'g')
        k.rect(4, 2, 7, 3, 'y')
        k.set(4, 2, 'Y')

    def flag(k):
        for x in range(7, 20):
            wave = round(1.2 * math.sin((x - 7) / 12 * 2 * math.pi))
            top, bot = 5 + wave, 13 + wave
            for y in range(top, bot + 1):
                col = 'R'
                if y <= top + 1:
                    col = 'e'
                if y >= bot - 1:
                    col = 'r'
                k.set(x, y, col)
        k.set(8, 6, 'p')
        k.set(9, 6, 'p')
    c.paste(layer(flag))
    c.paste(layer(pole))


def icon_retry(c):
    cx, cy = 11.5, 12.5

    def arc(x, y):
        a = angle_cw(x, y, cx, cy)
        return a >= 80 and 4.4 ** 2 < (x - cx) ** 2 + (y - cy) ** 2 <= 7.6 ** 2

    c.fill(arc, lambda x, y: 's' if y >= 13 and x >= 9 else 'w')
    c.poly([(11, 1.5), (17.5, 6.5), (11, 11.5)], lambda x, y: 'w' if y < 7 else 's')


def icon_armor(c):
    """Cuirass: left half drawn, mirrored darker; shoulder pads split by a seam, belly plates by bands."""
    c.spans([
        (4, 6, 'wss'),
        (5, 4, 'wsssss'),
        (6, 3, 'wssgsss'),
        (7, 3, 'wssgsssss'),
        (8, 3, 'sssgwssss'),
        (9, 3, 'ggg'), (9, 6, 'wsssss'),
        (10, 6, 'wsssss'),
        (11, 6, 'wsssss'),
        (12, 6, 'gggggg'),
        (13, 6, 'wsssss'),
        (14, 7, 'wssss'),
        (15, 7, 'ggggg'),
        (16, 7, 'wssss'),
        (17, 8, 'ssss'),
    ])
    c.recolor(lambda x, y: x == 11, {'s': 'w'})
    c.mirror_x({'w': 's', 's': 'g', 'g': 'd'})


def icon_badge(c):
    def ribbon(k):
        k.poly([(6, 11), (11, 11), (11, 21.5), (8.5, 19), (6, 21.5)], lambda x, y: 'e' if x < 8 else 'R')
        k.poly([(13, 11), (18, 11), (18, 21.5), (15.5, 19), (13, 21.5)], lambda x, y: 'R' if x < 16 else 'r')

    def medal(k):
        cx, cy = 11.5, 8.5
        k.disc(cx, cy, 6.3, lambda x, y: 'y' if (x - cx) + (y - cy) < 2 else 'G')
        k.disc(cx, cy, 4.3, 'G')
        k.spans([
            (5, 11, 'Yy'),
            (6, 10, 'YYyy'),
            (7, 9, 'YYYyyy'),
            (8, 8, 'YYYYyyyy'),
            (9, 8, 'YYYyyyyy'),
            (10, 9, 'YYyyyy'),
            (11, 10, 'yyyy'),
            (12, 11, 'yy'),
            (3, 9, 'Y'), (4, 7, 'Y'),
        ])
    c.paste(layer(ribbon))
    c.paste(layer(medal))


def icon_hero(c):
    def helmet(k):
        cx, cy = 11.5, 11.5
        k.fill(lambda x, y: ((x - cx) ** 2 + (y - cy) ** 2 <= 7.3 ** 2 and y <= 12)
               or (5 <= x <= 18 and 12 <= y <= 18 and not (y == 18 and (x <= 6 or x >= 17))
                   and not (y == 17 and (x == 5 or x == 18))),
               lambda x, y: 'w' if x <= 7 and y <= 11 else ('s' if x <= 13 else 'g'))
        k.rect(6, 11, 17, 12, 'K')
        k.rect(11, 4, 12, 10, lambda x, y: 'w' if x == 11 else 's')
        k.rect(11, 13, 12, 18, lambda x, y: 's' if x == 11 else 'g')
        for y in (14, 16):
            for x in (8, 15):
                k.set(x, y, 'd')
        k.set(7, 6, 'w')
        k.set(6, 7, 'w')

    def plume(k):
        k.rect(10, 2, 13, 3, lambda x, y: 'e' if y == 2 else 'R')
    c.paste(layer(plume))
    c.paste(layer(helmet))


def icon_team(c):
    def figure(cx, head_r, top, x0, x1, light, mid, dark, bottom=19):
        def draw(k):
            k.disc(cx, top + head_r, head_r, lambda x, y: light if x < cx and y < top + head_r else mid)
            sy = top + 2 * head_r + 2
            k.fill(lambda x, y: x0 <= x <= x1 and sy <= y <= bottom
                   and not (y == sy and (x == x0 or x == x1)),
                   lambda x, y: light if x < cx - 1 and y < sy + 2 else (dark if x > cx + 1 else mid))
        return layer(draw)
    c.paste(figure(5.5, 2.6, 5, 2, 9, 'i', 'V', 'v'))
    c.paste(figure(17.5, 2.6, 5, 14, 21, 'i', 'V', 'v'))
    c.paste(figure(11.5, 2.8, 4, 8, 15, 'Y', 'y', 'G', bottom=20))


def icon_codex(c):
    def pages(k):
        k.rect(6, 4, 19, 20, lambda x, y: 'w' if (x + y) % 2 == 0 or x < 19 else 's')
        k.rect(6, 4, 19, 20, lambda x, y: 's' if x == 19 or y == 20 else 'w')

    def cover(k):
        k.rect(4, 3, 17, 19, lambda x, y: 'V' if x == 6 and y < 18 else 'v')
        k.rect(4, 3, 5, 19, 'N')
        # gold frame emblem with a gem
        k.rect(8, 6, 15, 13, lambda x, y: 'G' if x == 15 or y == 13 else 'y')
        k.rect(9, 7, 14, 12, 'N')
        k.spans([
            (8, 11, 'Yi'),
            (9, 10, 'YwiV'),
            (10, 10, 'iiVV'),
            (11, 11, 'VV'),
        ])
        k.set(8, 6, 'Y')
        k.rect(8, 16, 15, 16, 'V')
    c.paste(layer(pages))
    c.paste(layer(cover))


def icon_settings(c):
    cx, cy = 11.5, 11.5

    def tooth(x, y):
        a = angle_cw(x, y, cx, cy)
        d = (a + 22.5) % 45 - 22.5
        return abs(d) <= 13

    def body(x, y):
        r2 = (x - cx) ** 2 + (y - cy) ** 2
        return r2 <= 6.4 ** 2 or (r2 <= 8.9 ** 2 and tooth(x, y))

    c.fill(body, lambda x, y: 'w' if (x - cx) + (y - cy) < -5 else ('s' if (x - cx) + (y - cy) < 4 else 'g'))
    c.ring(cx, cy, 4.2, 2.6, lambda x, y: 'g' if (x - cx) + (y - cy) < 0 else 'w')
    c.erase(lambda x, y: (x - cx) ** 2 + (y - cy) ** 2 <= 2.6 ** 2)


def icon_back(c):
    c.poly([(2.5, 12), (11.5, 3), (11.5, 21)], lambda x, y: 'w' if y < 14 else 's')
    c.rect(11, 9, 20, 14, lambda x, y: 'w' if y < 13 else 's')
    c.set(20, 9, 's')


def icon_crown(c):
    c.spans([
        (6, 5, 'Y'), (6, 11, 'YY'), (6, 18, 'Y'),
        (7, 4, 'YYG'), (7, 11, 'YY'), (7, 17, 'YYG'),
        (8, 4, 'yy'), (8, 11, 'yy'), (8, 18, 'yy'),
        (9, 4, 'yy'), (9, 10, 'yyyy'), (9, 18, 'yy'),
        (10, 4, 'yyy'), (10, 9, 'yYyyyG'), (10, 17, 'yyy'),
        (11, 4, 'yyyyyYyyyyyyGyyy'),
        (12, 4, 'yyyyyyyyyyyyyyGG'),
        (13, 4, 'GGGGGGGGGGGGGGGG'),
        (14, 4, 'YyRyyyyvvyyyyRyG'),
        (15, 4, 'GGGGGGGGGGGGGGGG'),
    ])
    c.recolor(lambda x, y: y in (11, 12) and x <= 6, {'y': 'Y'})


def icon_fort(c):
    c.rect(6, 9, 17, 20, 's')
    c.rect(5, 6, 18, 9, 's')
    for x0, x1 in ((5, 7), (10, 13), (16, 18)):
        c.rect(x0, 3, x1, 5, 's')
    # brick courses with staggered joints
    for y in (9, 13, 17):
        c.rect(5, y, 18, y, lambda x, yy: 'g' if c.get(x, yy) else None)
    for y, xs in ((11, (9, 14)), (15, (8, 15)), (19, (9, 14))):
        for x in xs:
            c.set(x, y, 'g')
    # light left edge, shaded right edge
    c.recolor(lambda x, y: x == c_left(y), {'s': 'w'})
    c.recolor(lambda x, y: x >= 17, {'s': 'g', 'g': 'd'})
    # arched gate
    c.fill(lambda x, y: 10 <= x <= 13 and 15 <= y <= 20 and not (y == 15 and x in (10, 13)), 'd')
    c.rect(11, 16, 12, 20, 'K')


def c_left(y):
    """Left-most column of the fort silhouette on row y (merlons/parapet start at 5, wall at 6)."""
    return 5 if y <= 9 else 6


def icon_check(c):
    path = [(4, 12), (9, 17), (19, 6)]
    k = c
    for (x0, y0), (x1, y1) in zip(path, path[1:]):
        k.line(x0, y0, x1, y1, 'l', brush=1)
    # light top edge, dark lower edge
    for y in range(SIZE):
        for x in range(SIZE):
            if k.get(x, y) == 'l':
                if k.get(x, y - 1) is None:
                    k.set(x, y, 'L')
                elif k.get(x, y + 1) is None:
                    k.set(x, y, 'm')



# KES-C-100 new gear (design KES-C-95 v2 section 11): the paper doll's slot icons (头 / 肩膀 / 鞋子 /
# 项链 / 戒指; 衣服 keeps icon_armor, 主手 icon_sword, 副手 icon_shield from the ui pack), the market
# and the bag.

def icon_helm(c):
    """Helmet: a dome with a cheek guard and a dark eye slit, mirrored."""
    def dome(k):
        k.poly([(4, 20), (4, 10), (6, 6), (9, 4), (12, 3.5), (15, 4), (18, 6), (20, 10), (20, 20), (15, 20), (15, 14),
                (9, 14), (9, 20)], lambda x, y: 'w' if x < 9 and y < 11 else ('s' if x < 15 else 'g'))
        k.rect(6, 11, 17, 12, 'K')
        k.rect(11, 4, 12, 10, 'i')
        k.rect(11, 13, 12, 19, 'g')
    c.paste(layer(dome))


def icon_pauldron(c):
    """Two shoulder plates over a strap."""
    def plate(k, x0):
        k.poly([(x0, 15), (x0 + 1, 10), (x0 + 4, 7), (x0 + 8, 7), (x0 + 9, 9), (x0 + 9, 15)],
               lambda x, y: 'w' if y < 10 else ('s' if y < 13 else 'g'))
        k.rect(x0 + 1, 12, x0 + 8, 12, 'd')
    def strap(k):
        k.rect(8, 13, 15, 15, 'b')
        k.rect(8, 13, 15, 13, 'o')
    c.paste(layer(strap))
    c.paste(layer(lambda k: plate(k, 2)))
    c.paste(layer(lambda k: plate(k, 12)))


def icon_boot(c):
    """A boot seen from the side, toe to the right, a lighter cuff."""
    def boot(k):
        k.poly([(6, 3), (13, 3), (13, 14), (19, 15), (20.5, 18), (20.5, 21), (5, 21), (5, 14), (6, 13)],
               lambda x, y: 'o' if x < 9 else ('b' if y < 18 else 'B'))
        k.rect(5, 3, 14, 5, 't')
        k.rect(5, 19, 20, 20, 'B')
    c.paste(layer(boot))


def icon_necklace(c):
    """A V of chain links with a red gem in a gold setting."""
    def chain(k):
        for i in range(6):
            k.set(4 + i, 3 + i * 2, 'G')
            k.set(5 + i, 4 + i * 2, 'y')
            k.set(19 - i, 3 + i * 2, 'G')
            k.set(18 - i, 4 + i * 2, 'y')
    def gem(k):
        k.disc(11.5, 17, 4.2, 'G')
        k.disc(11.5, 17, 2.8, lambda x, y: 'e' if x + y < 28 else 'R')
        k.set(10, 15, 'p')
    c.paste(layer(chain))
    c.paste(layer(gem))


def icon_ring(c):
    """A gold band with a blue stone on top."""
    def band(k):
        k.ring(11.5, 14, 7.2, 4.6, lambda x, y: 'Y' if x < 9 and y < 15 else ('y' if x < 15 else 'G'))
    def stone(k):
        k.poly([(8, 7), (10, 3), (13, 3), (15, 7), (11.5, 10)], lambda x, y: 'i' if x < 12 and y < 6 else ('V' if x < 13 else 'v'))
    c.paste(layer(band))
    c.paste(layer(stone))


def icon_market(c):
    """A market stall: striped awning, wooden counter, a coin on it."""
    def stall(k):
        k.rect(4, 11, 5, 20, 'b')
        k.rect(18, 11, 19, 20, 'b')
        k.rect(3, 15, 20, 18, lambda x, y: 'o' if y == 15 else 'b')
    def awning(k):
        k.poly([(2, 10), (4, 4), (19, 4), (21, 10)], lambda x, y: 'e' if (x // 3) % 2 == 0 else 'w')
        k.rect(2, 10, 21, 11, lambda x, y: 'R' if (x // 3) % 2 == 0 else 's')
    def coin(k):
        k.disc(11.5, 13, 2.4, lambda x, y: 'Y' if x < 12 else 'y')
    c.paste(layer(stall))
    c.paste(layer(awning))
    c.paste(layer(coin))


def icon_bag(c):
    """A tied sack: round body, a cord at the neck, a lighter flap."""
    def sack(k):
        k.disc(11.5, 14.5, 6.8, lambda x, y: 'c' if x < 9 and y < 14 else ('t' if x < 14 else 'o'))
        k.poly([(8, 9), (9, 4), (14, 4), (15, 9)], lambda x, y: 't' if x < 12 else 'o')
    def cord(k):
        k.rect(8, 8, 15, 9, 'B')
        k.set(16, 10, 'B')
        k.set(17, 11, 'B')
    c.paste(layer(sack))
    c.paste(layer(cord))


ICONS = {
    'icon_scrap': (icon_scrap, '锻材'),
    'icon_talent_point': (icon_talent_point, '天赋点'),
    'icon_shard': (icon_shard, '英雄碎片'),
    'icon_attack': (icon_attack, '普攻'),
    'icon_cooldown': (icon_cooldown, '冷却'),
    'icon_speed': (icon_speed, '移速'),
    'icon_radius': (icon_radius, '集结半径'),
    'icon_wave': (icon_wave, '波次'),
    'icon_stage': (icon_stage, '关卡'),
    'icon_retry': (icon_retry, '重试'),
    'icon_armor': (icon_armor, '护甲槽'),
    'icon_badge': (icon_badge, '徽记槽'),
    'icon_hero': (icon_hero, '英雄'),
    'icon_team': (icon_team, '编队'),
    'icon_codex': (icon_codex, '图鉴'),
    'icon_settings': (icon_settings, '设置'),
    'icon_back': (icon_back, '返回'),
    'icon_crown': (icon_crown, '主将'),
    'icon_fort': (icon_fort, '据点'),
    'icon_check': (icon_check, '已装备'),
    'icon_helm': (icon_helm, '头部'),
    'icon_pauldron': (icon_pauldron, '肩膀'),
    'icon_boot': (icon_boot, '鞋子'),
    'icon_necklace': (icon_necklace, '项链'),
    'icon_ring': (icon_ring, '戒指'),
    'icon_market': (icon_market, '市场'),
    'icon_bag': (icon_bag, '背包'),
}


# ---------------------------------------------------------------- build / pack / check

def draw(name):
    c = Canvas()
    ICONS[name][0](c)
    c.outline()
    box = c.bbox()
    if box is None or box[0] < 1 or box[1] < 1 or box[2] > 22 or box[3] > 22:
        raise ValueError('%s: outlined bbox %s outside 1..22' % (name, box))
    return c


def build():
    """{name: (w, h, rgba bytes)} for all icons, sorted by name."""
    return {name: (SIZE, SIZE, draw(name).rgba()) for name in sorted(ICONS)}


def encode(rgba):
    return pngio.encode_rgba(SIZE, SIZE, rgba)


def pack(pngs):
    """Pack metadata dict for {name: png bytes}."""
    return {
        'schema': 1,
        'kind': 'kestrel.pixel_pack',
        'group': 'icons',
        'card': CARD,
        'source': 'tools/ui_icons.py (procedural placeholder, no provider)',
        'display_scale': 3,
        'items': {name: {'file': name + '.png', 'size': [SIZE, SIZE], 'frames': 1,
                         'sha256': hashlib.sha256(data).hexdigest()} for name, data in sorted(pngs.items())},
    }


def pack_text(pngs):
    return json.dumps(pack(pngs), indent=1, ensure_ascii=False) + '\n'


def outputs():
    """{relative file name: bytes} for everything `write` produces."""
    pngs = {name: encode(rgba) for name, (_w, _h, rgba) in build().items()}
    files = {name + '.png': data for name, data in pngs.items()}
    files[PACK] = pack_text(pngs).encode('utf-8')
    return files


def palette_problems(w, h, rgba):
    allowed = {tuple(int(c[i:i + 2], 16) for i in (1, 3, 5)) for c in PALETTE}
    bad = set()
    for i in range(0, w * h * 4, 4):
        a = rgba[i + 3]
        if a == 0:
            continue
        if a != 255 or tuple(rgba[i:i + 3]) not in allowed:
            bad.add('#%02x%02x%02x/%d' % (rgba[i], rgba[i + 1], rgba[i + 2], a))
    return sorted(bad)


def outline_problems(w, h, rgba):
    """Every opaque pixel touching transparency (or the canvas edge) must be the outline colour."""
    dark = (0x14, 0x0c, 0x1c)
    issues = 0
    opaque = 0

    def alpha(x, y):
        if 0 <= x < w and 0 <= y < h:
            return rgba[(y * w + x) * 4 + 3]
        return 0
    for y in range(h):
        for x in range(w):
            i = (y * w + x) * 4
            if rgba[i + 3] == 0:
                continue
            opaque += 1
            if x in (0, w - 1) or y in (0, h - 1):
                issues += 1
            edge = any(alpha(x + dx, y + dy) == 0 for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            if edge and tuple(rgba[i:i + 3]) != dark:
                issues += 1
    return issues if opaque else -1


def check(out_dir=OUT_DIR):
    report = {'ok': True, 'icons': len(ICONS), 'provider_requests': 0, 'mismatched': [], 'missing': [],
              'palette': {}, 'outline': []}
    for name, (w, h, rgba) in build().items():
        bad = palette_problems(w, h, rgba)
        if bad:
            report['palette'][name] = bad
        if outline_problems(w, h, rgba) != 0:
            report['outline'].append(name)
    for fname, data in outputs().items():
        path = Path(out_dir) / fname
        if not path.exists():
            report['missing'].append(fname)
        elif path.read_bytes() != data:
            report['mismatched'].append(fname)
    report['ok'] = not (report['mismatched'] or report['missing'] or report['palette'] or report['outline'])
    for k in ('missing', 'palette', 'outline'):
        if not report[k]:
            del report[k]
    return report


def write(out_dir=OUT_DIR):
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    files = outputs()
    for fname, data in files.items():
        (out_dir / fname).write_bytes(data)
    return sorted(files)


def sheet(path, scale=4, cols=5, pad=8, bg='#1c2a6e'):
    icons = build()
    names = sorted(icons)
    rows = (len(names) + cols - 1) // cols
    cell = SIZE * scale
    W = cols * cell + (cols + 1) * pad
    H = rows * cell + (rows + 1) * pad
    bgc = bytes([int(bg[1:3], 16), int(bg[3:5], 16), int(bg[5:7], 16), 255])
    out = bytearray(bgc * (W * H))
    for n, name in enumerate(names):
        _w, _h, rgba = icons[name]
        ox = pad + (n % cols) * (cell + pad)
        oy = pad + (n // cols) * (cell + pad)
        for y in range(SIZE):
            for x in range(SIZE):
                i = (y * SIZE + x) * 4
                if rgba[i + 3] == 0:
                    continue
                px = rgba[i:i + 4]
                for sy in range(scale):
                    row = ((oy + y * scale + sy) * W + ox + x * scale) * 4
                    out[row:row + 4 * scale] = px * scale
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    pngio.write_rgba(str(path), W, H, bytes(out))
    return names


def main(argv):
    if len(argv) < 2 or argv[1] not in ('write', 'check', 'sheet'):
        print(__doc__)
        return 2
    cmd = argv[1]
    if cmd == 'write':
        files = write()
        print(json.dumps({'ok': True, 'written': files, 'dir': str(OUT_DIR.relative_to(ROOT)),
                          'provider_requests': 0}, ensure_ascii=False))
        return 0
    if cmd == 'check':
        report = check()
        print(json.dumps(report, ensure_ascii=False))
        return 0 if report['ok'] else 1
    if len(argv) < 3:
        print('usage: ui_icons.py sheet OUT.png')
        return 2
    names = sheet(argv[2])
    print(json.dumps({'ok': True, 'sheet': argv[2], 'order': names}, ensure_ascii=False))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
