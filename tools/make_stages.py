"""Generate the world-tour stage artwork main.lua draws.

Eight stages, each a city on a route east around the world. For each one:

  stage_<key>_bg.png    320x569 lane background: banded sky, clouds, a
                        generic skyline and the city's landmark
  stage_<key>_land.png  640x213 scrolling ground strip, same layout as
                        land.png (dark rim, diagonal stripe band, fill)

plus the stage-select screen's art:

  map_world.png         the world map the route is drawn over
  map_button.png        160x90 HUD button that opens it (same frame as
                        theme_button.png, with a map pin on it)

Run from the repo root:

    python tools/make_stages.py

Backgrounds are drawn at half size and doubled with nearest-neighbour so the
pixels come out as chunky as the original ground.png. The land strip's top
edge sits at 81% of the lane height (LAND_HEIGHT_FRACTION in main.lua), so
everything in a background that should be seen stands above y = 461.

The map is an equirectangular projection from MAP_LAT_TOP to MAP_LAT_BOTTOM
across all 360 degrees of longitude. main.lua's STAGE.mapXY() projects each
city's lat/lon the same way, so those constants have to agree.
"""

import os
import random

from PIL import Image, ImageDraw

ASSETS = os.path.join("mainGame", "Assets")

BG_W, BG_H = 320, 569
LAND_W, LAND_H = 640, 213
S = 2                          # backgrounds are drawn at 1/S, then blown up
HW, HH = BG_W // S, (BG_H + 1) // S
BASE = 229                     # half-res y the scenery stands on (461 / 2)

MAP_LAT_TOP, MAP_LAT_BOTTOM = 80, -60
MAP_CELL = 2                   # degrees per map pixel before blow-up
MAP_BLOW = 4


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c)


# ---------------------------------------------------------------- sky + city

def sky(d, top, bottom, bands=9):
    # banded rather than smooth, like the pixel art it sits beside
    band_h = BASE / bands
    for i in range(bands):
        c = lerp(top, bottom, i / (bands - 1))
        d.rectangle([0, int(i * band_h), HW, int((i + 1) * band_h) + 1], fill=c)


def clouds(d, rng, y, color, count=9):
    for i in range(count):
        cx = int(i * HW / (count - 1)) + rng.randint(-6, 6)
        r = rng.randint(9, 15)
        d.ellipse([cx - r, y - r, cx + r, y + r], fill=color)
    d.rectangle([0, y, HW, BASE], fill=color)


def stars(d, rng, color, n=40, below=150):
    for _ in range(n):
        x, y = rng.randrange(HW), rng.randrange(below)
        d.point((x, y), fill=color)


def skyline(d, rng, color, win, top=175, bottom=BASE, gap=0):
    # low filler blocks, with windows, either side of the landmark
    x = -4
    while x < HW:
        w = rng.randint(8, 16)
        h = rng.randint(14, bottom - top)
        if gap and abs(x + w / 2 - HW / 2) < gap:
            h = rng.randint(6, 14)
        d.rectangle([x, bottom - h, x + w - 1, bottom], fill=color)
        if win:
            for wy in range(bottom - h + 3, bottom - 2, 4):
                for wx in range(x + 2, x + w - 2, 3):
                    if rng.random() < 0.55:
                        d.point((wx, wy), fill=win)
        x += w + rng.randint(0, 2)


def ground_band(d, color):
    d.rectangle([0, BASE - 2, HW, HH], fill=color)


# ------------------------------------------------------------------ landmarks
# Each draws in half-res coordinates standing on BASE, roughly centred.

def statue_of_liberty(d, c, hi):
    cx = 52
    d.polygon([(cx - 13, BASE), (cx + 13, BASE), (cx + 9, BASE - 22), (cx - 9, BASE - 22)], fill=c)
    d.rectangle([cx - 7, BASE - 34, cx + 7, BASE - 22], fill=c)
    d.polygon([(cx - 6, BASE - 34), (cx + 6, BASE - 34), (cx + 4, BASE - 70), (cx - 4, BASE - 70)], fill=hi)
    d.ellipse([cx - 4, BASE - 78, cx + 4, BASE - 69], fill=hi)
    for dx in (-6, -3, 0, 3, 6):
        d.line([(cx, BASE - 76), (cx + dx, BASE - 84)], fill=hi)
    d.polygon([(cx + 2, BASE - 66), (cx + 6, BASE - 66), (cx + 9, BASE - 96), (cx + 6, BASE - 96)], fill=hi)
    d.rectangle([cx + 5, BASE - 101, cx + 10, BASE - 96], fill=hi)
    d.ellipse([cx + 5, BASE - 107, cx + 10, BASE - 101], fill=(255, 206, 84))
    d.rectangle([cx - 8, BASE - 58, cx - 4, BASE - 50], fill=hi)  # tablet


def empire_state(d, c, win):
    cx = 112
    for half, top in ((16, 120), (12, 104), (8, 94), (5, 86)):
        d.rectangle([cx - half, BASE - top, cx + half, BASE], fill=c)
    d.rectangle([cx - 2, BASE - 100, cx + 2, BASE - 86], fill=c)
    d.line([(cx, BASE - 116), (cx, BASE - 100)], fill=c)
    for y in range(BASE - 116, BASE - 4, 5):
        for x in range(cx - 14, cx + 15, 4):
            if abs(x - cx) < 16 - (BASE - y) // 12 and (x + y) % 3:
                d.point((x, y), fill=win)


def christ_redeemer(d, c, hi, mtn):
    # Corcovado with the statue on top, Sugarloaf off to the right
    d.polygon([(0, BASE), (14, BASE - 60), (30, BASE - 96), (46, BASE - 104),
               (60, BASE - 92), (84, BASE - 50), (104, BASE)], fill=mtn)
    d.polygon([(100, BASE), (116, BASE - 58), (126, BASE - 76), (138, BASE - 70),
               (150, BASE - 30), (160, BASE)], fill=shade(mtn, 0.85))
    d.polygon([(84, BASE), (92, BASE - 26), (102, BASE - 32), (110, BASE)], fill=shade(mtn, 0.92))
    cx, top = 46, BASE - 104
    d.rectangle([cx - 3, top - 6, cx + 3, top], fill=c)
    d.polygon([(cx - 3, top - 6), (cx + 3, top - 6), (cx + 2, top - 26), (cx - 2, top - 26)], fill=hi)
    d.rectangle([cx - 16, top - 25, cx + 16, top - 22], fill=hi)
    d.ellipse([cx - 2, top - 31, cx + 2, top - 26], fill=hi)
    # cable car line
    d.line([(104, BASE - 30), (126, BASE - 76)], fill=shade(mtn, 0.6))


def eiffel(d, c, hi):
    cx = 80
    top = BASE - 150
    d.line([(cx, top - 10), (cx, top)], fill=c)
    # outline tapering in a curve: half-width at height h
    for y in range(top, BASE + 1):
        t = (y - top) / (BASE - top)
        half = 2 + 32 * (t ** 2.2)
        d.line([(cx - half, y), (cx + half, y)], fill=c)
    # the arch between the legs
    d.chord([cx - 21, BASE - 30, cx + 21, BASE + 20], 180, 360, fill=hi)
    d.rectangle([cx - 21, BASE - 6, cx + 21, BASE], fill=hi)
    # platforms
    for y, w in ((BASE - 38, 26), (BASE - 80, 12), (BASE - 128, 5)):
        d.rectangle([cx - w, y, cx + w, y + 2], fill=shade(c, 0.75))
    # lattice cross-hatching
    for y in range(top + 6, BASE - 38, 6):
        t = (y - top) / (BASE - top)
        half = int(2 + 32 * (t ** 2.2)) - 1
        if half > 3:
            d.line([(cx - half, y), (cx + half, y + 5)], fill=shade(c, 0.8))
            d.line([(cx + half, y), (cx - half, y + 5)], fill=shade(c, 0.8))


def colosseum(d, c, hi, dark):
    left, right = 12, 148
    tiers = [(BASE - 26, BASE), (BASE - 50, BASE - 26), (BASE - 72, BASE - 50), (BASE - 88, BASE - 72)]
    for i, (y0, y1) in enumerate(tiers):
        r = right - (0 if i < 2 else 34 + (i - 2) * 22)  # the broken side
        d.rectangle([left, y0, r, y1], fill=c)
        d.line([(left, y1), (r, y1)], fill=shade(c, 0.8))
        if i < 3:
            for x in range(left + 3, r - 6, 10):
                d.rectangle([x, y0 + 5, x + 6, y1 - 2], fill=dark)
                d.ellipse([x, y0 + 3, x + 6, y0 + 8], fill=dark)
        else:
            for x in range(left + 4, r - 4, 8):
                d.rectangle([x, y0 + 5, x + 3, y0 + 9], fill=dark)
    # crumbling steps down the broken edge
    for k in range(6):
        d.rectangle([right - 34 - k * 4, BASE - 72 + k * 4, right - 30 - k * 4, BASE - 50], fill=c)
    d.line([(left, BASE - 88), (right - 56, BASE - 88)], fill=hi)


def pyramids(d, c, lit, sun):
    d.ellipse([112, 70, 142, 100], fill=sun)
    for cx, h in ((34, 62), (86, 92), (134, 50)):
        d.polygon([(cx - h, BASE), (cx, BASE - h), (cx + h, BASE)], fill=c)
        d.polygon([(cx - h, BASE), (cx, BASE - h), (cx - 4, BASE)], fill=lit)
        for y in range(BASE - h + 6, BASE, 6):
            d.line([(cx - (y - (BASE - h)), y), (cx + (y - (BASE - h)), y)], fill=shade(c, 0.88))


def taj_mahal(d, c, hi, dark):
    cx = 80
    d.rectangle([14, BASE - 8, 146, BASE], fill=shade(c, 0.9))            # plinth
    d.rectangle([cx - 36, BASE - 56, cx + 36, BASE - 8], fill=c)          # hall
    d.rectangle([cx - 12, BASE - 62, cx + 12, BASE - 8], fill=hi)         # iwan
    d.chord([cx - 9, BASE - 56, cx + 9, BASE - 30], 180, 360, fill=dark)
    d.rectangle([cx - 9, BASE - 43, cx + 9, BASE - 8], fill=dark)
    for sx in (-26, 18):
        d.chord([cx + sx, BASE - 48, cx + sx + 8, BASE - 36], 180, 360, fill=dark)
        d.rectangle([cx + sx, BASE - 42, cx + sx + 8, BASE - 30], fill=dark)
        d.chord([cx + sx, BASE - 28, cx + sx + 8, BASE - 16], 180, 360, fill=dark)
        d.rectangle([cx + sx, BASE - 22, cx + sx + 8, BASE - 10], fill=dark)
    d.rectangle([cx - 14, BASE - 66, cx + 14, BASE - 56], fill=c)         # drum
    d.ellipse([cx - 22, BASE - 104, cx + 22, BASE - 58], fill=hi)         # dome
    d.polygon([(cx - 6, BASE - 100), (cx, BASE - 116), (cx + 6, BASE - 100)], fill=hi)
    d.line([(cx, BASE - 124), (cx, BASE - 114)], fill=(214, 176, 90))
    for sx in (-28, 28):
        d.rectangle([cx + sx - 6, BASE - 70, cx + sx + 6, BASE - 56], fill=c)
        d.ellipse([cx + sx - 7, BASE - 82, cx + sx + 7, BASE - 64], fill=hi)
    for mx in (18, 142):                                                   # minarets
        d.rectangle([mx - 3, BASE - 80, mx + 3, BASE - 8], fill=hi)
        for y in (BASE - 60, BASE - 36):
            d.rectangle([mx - 5, y, mx + 5, y + 2], fill=c)
        d.rectangle([mx - 5, BASE - 84, mx + 5, BASE - 80], fill=c)
        d.ellipse([mx - 4, BASE - 92, mx + 4, BASE - 82], fill=hi)


def tokyo(d, red, white, fuji, snow):
    d.polygon([(0, BASE), (58, BASE - 96), (74, BASE - 100), (86, BASE - 94), (160, BASE)], fill=fuji)
    d.polygon([(46, BASE - 76), (58, BASE - 96), (74, BASE - 100), (86, BASE - 94), (98, BASE - 76),
               (88, BASE - 80), (80, BASE - 72), (70, BASE - 80), (60, BASE - 74)], fill=snow)
    cx, top = 118, BASE - 140
    d.line([(cx, top - 12), (cx, top)], fill=white)
    for y in range(top, BASE + 1):
        t = (y - top) / (BASE - top)
        half = 1.5 + 24 * (t ** 2.4)
        band = int(t * 7) % 2 == 0
        d.line([(cx - half, y), (cx + half, y)], fill=red if band else white)
    d.chord([cx - 16, BASE - 24, cx + 16, BASE + 14], 180, 360, fill=shade(fuji, 0.7))
    d.rectangle([cx - 16, BASE - 5, cx + 16, BASE], fill=shade(fuji, 0.7))
    for y, w in ((BASE - 48, 16), (BASE - 96, 7)):
        d.rectangle([cx - w, y, cx + w, y + 3], fill=white)


def sydney(d, sail, shadow, bridge, water):
    # Harbour Bridge arch behind, Opera House sails in front
    d.arc([2, BASE - 90, 158, BASE + 50], 200, 340, fill=bridge, width=4)
    d.rectangle([0, BASE - 26, HW, BASE - 23], fill=bridge)
    for x in range(12, 150, 8):
        d.line([(x, BASE - 23), (x, BASE - 23 - max(0, int(40 - abs(x - 80) * 0.55)))], fill=bridge)
    for px in (6, 146):
        d.rectangle([px, BASE - 44, px + 8, BASE - 14], fill=shade(bridge, 1.2))
    d.rectangle([0, BASE - 14, HW, BASE], fill=water)
    d.rectangle([34, BASE - 18, 132, BASE - 10], fill=shadow)  # podium
    for x0, w, h in ((38, 26, 44), (58, 24, 56), (78, 22, 48), (96, 20, 38), (112, 16, 28)):
        d.polygon([(x0, BASE - 18), (x0 + w, BASE - 18), (x0 + w - 3, BASE - 18 - h)], fill=sail)
        d.line([(x0 + w - 3, BASE - 18 - h), (x0 + 4, BASE - 18)], fill=shadow)


# ------------------------------------------------------------------- stages
# Each entry: sky top/bottom, cloud colour (or None), skyline colours,
# the landmark painter, and the land strip's stripe/fill colours.

STAGES = [
    dict(key="newyork",
         sky=((92, 172, 226), (178, 222, 240)), cloud=(234, 244, 248),
         city=((138, 170, 188), (206, 226, 232)), ground=(96, 110, 118),
         paint=lambda d: (statue_of_liberty(d, (70, 132, 118), (104, 176, 156)),
                          empire_state(d, (120, 136, 150), (220, 230, 196))),
         land=dict(rim=(40, 42, 46), a=(236, 196, 52), b=(52, 54, 60), edge=(24, 24, 28),
                   fill=(92, 94, 100), speck=(76, 78, 84))),
    dict(key="rio",
         sky=((40, 170, 222), (150, 226, 236)), cloud=(240, 250, 250),
         city=((206, 196, 170), (250, 240, 200)), ground=(76, 136, 90),
         paint=lambda d: christ_redeemer(d, (200, 200, 196), (238, 238, 232), (62, 118, 76)),
         land=dict(rim=(30, 60, 50), a=(246, 238, 226), b=(40, 44, 48), edge=(200, 170, 110),
                   fill=(236, 214, 150), speck=(218, 192, 126))),
    dict(key="paris",
         sky=((238, 150, 150), (252, 214, 170)), cloud=(252, 232, 222),
         city=((196, 150, 150), (250, 222, 170)), ground=(140, 120, 120),
         paint=lambda d: eiffel(d, (92, 70, 78), (252, 214, 170)),
         land=dict(rim=(46, 40, 44), a=(140, 150, 160), b=(110, 118, 128), edge=(70, 70, 80),
                   fill=(168, 162, 150), speck=(146, 140, 130))),
    dict(key="rome",
         sky=((244, 188, 104), (252, 230, 170)), cloud=(254, 242, 214),
         city=((206, 150, 108), (250, 222, 160)), ground=(170, 128, 90),
         paint=lambda d: colosseum(d, (214, 168, 118), (240, 200, 150), (130, 88, 60)),
         land=dict(rim=(70, 46, 32), a=(196, 120, 80), b=(170, 100, 66), edge=(110, 70, 46),
                   fill=(204, 170, 128), speck=(184, 148, 108))),
    dict(key="cairo",
         sky=((232, 128, 70), (250, 206, 128)), cloud=None,
         city=((196, 128, 84), (240, 196, 130)), ground=(210, 160, 100),
         paint=lambda d: pyramids(d, (206, 150, 86), (236, 186, 116), (254, 236, 170)),
         land=dict(rim=(130, 90, 50), a=(236, 196, 128), b=(220, 176, 108), edge=(170, 120, 70),
                   fill=(230, 190, 124), speck=(212, 170, 104))),
    dict(key="agra",
         sky=((120, 90, 160), (238, 160, 150)), cloud=(210, 150, 170),
         city=((150, 100, 130), (240, 190, 150)), ground=(90, 110, 80),
         paint=lambda d: taj_mahal(d, (232, 226, 236), (250, 248, 250), (150, 140, 170)),
         land=dict(rim=(60, 30, 26), a=(176, 72, 52), b=(150, 58, 42), edge=(90, 40, 30),
                   fill=(186, 104, 76), speck=(166, 88, 62))),
    dict(key="tokyo",
         sky=((34, 40, 86), (220, 120, 130)), cloud=(170, 110, 140),
         city=((60, 50, 90), (255, 214, 120)), ground=(50, 44, 70),
         paint=lambda d: tokyo(d, (226, 70, 50), (244, 240, 236), (90, 90, 140), (236, 236, 250)),
         land=dict(rim=(30, 26, 40), a=(250, 184, 200), b=(70, 64, 88), edge=(40, 36, 52),
                   fill=(84, 78, 98), speck=(70, 64, 84))),
    dict(key="sydney",
         sky=((12, 20, 52), (46, 70, 130)), cloud=None, stars=(230, 230, 200),
         city=((30, 40, 70), (255, 220, 120)), ground=(20, 40, 80),
         paint=lambda d: sydney(d, (244, 242, 232), (170, 176, 190), (70, 80, 100), (30, 60, 110)),
         land=dict(rim=(14, 20, 40), a=(60, 120, 190), b=(30, 70, 130), edge=(10, 20, 40),
                   fill=(40, 56, 90), speck=(32, 46, 76))),
]


def make_background(st, seed):
    rng = random.Random(seed)
    im = Image.new("RGB", (HW, HH))
    d = ImageDraw.Draw(im)
    sky(d, *st["sky"])
    if st.get("stars"):
        stars(d, rng, st["stars"])
    if st["cloud"]:
        clouds(d, rng, 176, st["cloud"])
    skyline(d, rng, st["city"][0], st["city"][1], gap=40)
    st["paint"](d)
    ground_band(d, st["ground"])
    return im.resize((BG_W, HH * S), Image.NEAREST).crop((0, 0, BG_W, BG_H))


def make_land(p, seed):
    # same bands as land.png: a dark rim, a diagonal stripe band, a thin
    # edge line, then speckled fill -- drawn at half size and doubled
    rng = random.Random(seed)
    w, h = LAND_W // S, (LAND_H + 1) // S
    im = Image.new("RGB", (w, h), p["fill"])
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, w, 1], fill=p["rim"])
    d.rectangle([0, 2, w, 17], fill=p["a"])
    for x in range(-20, w + 20, 14):   # 14 divides 320, so the strip tiles
        d.polygon([(x, 17), (x + 7, 17), (x + 14, 2), (x + 7, 2)], fill=p["b"])
    d.rectangle([0, 18, w, 19], fill=p["edge"])
    for _ in range(260):
        x, y = rng.randrange(w), rng.randrange(21, h)
        d.point((x, y), fill=p["speck"])
    return im.resize((w * S, h * S), Image.NEAREST).crop((0, 0, LAND_W, LAND_H))


# ---------------------------------------------------------------------- map
# Rough coastlines as (lon, lat) polygons. Deliberately coarse: they are
# rasterised to a 2-degree grid, where anything finer would not show.

LAND_POLYS = [
    # North America
    [(-168, 66), (-162, 70), (-140, 70), (-125, 70), (-95, 72), (-80, 73), (-65, 62), (-60, 55),
     (-55, 50), (-66, 45), (-70, 42), (-76, 38), (-81, 31), (-80, 25), (-83, 29), (-90, 30),
     (-97, 26), (-97, 21), (-92, 18), (-87, 21), (-83, 15), (-78, 8), (-80, 9), (-85, 11),
     (-92, 15), (-105, 20), (-110, 24), (-114, 31), (-117, 33), (-124, 40), (-124, 48),
     (-130, 55), (-140, 60), (-152, 58), (-165, 54), (-160, 60), (-166, 62)],
    # Greenland, Iceland
    [(-70, 79), (-20, 80), (-20, 72), (-43, 60), (-53, 65), (-58, 75)],
    [(-24, 64), (-14, 65), (-16, 66.5), (-22, 66.5)],
    # South America
    [(-78, 8), (-72, 12), (-62, 10), (-50, 0), (-35, -5), (-38, -13), (-41, -22), (-48, -26),
     (-53, -34), (-58, -38), (-65, -41), (-68, -50), (-70, -55), (-74, -50), (-73, -40),
     (-71, -30), (-70, -18), (-76, -14), (-81, -5), (-80, 0), (-77, 4)],
    # Eurasia
    [(-10, 36), (-9, 43), (-2, 44), (-5, 48), (2, 51), (5, 53), (8, 57), (5, 62), (12, 66),
     (20, 70), (30, 71), (40, 68), (60, 70), (70, 73), (80, 73), (100, 77), (115, 74),
     (130, 71), (140, 72), (160, 70), (180, 68), (180, 64), (170, 60), (163, 56), (157, 51),
     (155, 58), (142, 59), (135, 54), (140, 48), (135, 43), (130, 42), (127, 39), (126, 35),
     (122, 40), (118, 38), (122, 30), (118, 24), (110, 21), (108, 16), (109, 12), (105, 9),
     (101, 13), (100, 6), (103, 1), (98, 8), (98, 16), (94, 17), (92, 22), (88, 22), (80, 15),
     (78, 8), (73, 18), (72, 22), (67, 25), (57, 25), (56, 27), (50, 30), (48, 29), (55, 24),
     (57, 22), (59, 22), (55, 17), (44, 12), (43, 15), (38, 22), (34, 28), (33, 31), (35, 33),
     (36, 36), (30, 36), (27, 37), (26, 40), (23, 40), (22, 37), (20, 40), (19, 42), (14, 45),
     (12, 44), (16, 41), (18, 40), (16, 38), (12, 38), (12, 42), (9, 44), (3, 43), (0, 39),
     (-2, 37), (-6, 36)],
    # Britain
    [(-5, 50), (1, 51), (1.5, 53), (-2, 56), (-3, 58.5), (-6, 58), (-5, 54), (-3, 53), (-5, 52)],
    # Africa, Madagascar
    [(-17, 21), (-17, 15), (-15, 11), (-8, 5), (-4, 5), (5, 6), (9, 4), (9, -1), (12, -6),
     (13, -12), (12, -17), (15, -27), (18, -34), (20, -35), (26, -34), (33, -28), (35, -24),
     (40, -15), (40, -10), (39, -4), (43, 0), (51, 11), (44, 11), (43, 13), (38, 18), (33, 28),
     (32, 31), (20, 32), (10, 34), (11, 37), (3, 37), (-5, 36), (-10, 30), (-13, 27)],
    [(44, -25), (47, -25), (50, -15), (49, -12), (44, -16)],
    # Japan, SE Asian islands
    [(130, 31), (131, 34), (136, 34), (140, 35), (141, 38), (142, 43), (145, 44), (141, 45.5),
     (139, 38), (136, 36.5), (132, 35.5)],
    [(109, 1), (117, 7), (119, 1), (116, -4), (110, -3)],
    [(95, 5.5), (98, 4), (106, -6), (104, -5.5)],
    [(131, -1), (141, -2), (150, -10), (141, -9), (137, -5)],
    # Australia, New Zealand
    [(114, -22), (114, -34), (117, -35), (123, -34), (131, -31), (137, -35), (140, -38),
     (146, -39), (150, -37), (153, -30), (153, -25), (146, -19), (142, -10), (141, -13),
     (136, -12), (136, -15), (130, -12), (125, -15), (122, -18)],
    [(172, -35), (178, -38), (174, -42), (167, -46), (170, -43)],
]

OCEAN = (40, 96, 140)
OCEAN_LINE = (52, 110, 154)
LANDC = (204, 184, 128)
LAND_SHADE = (176, 152, 98)
COAST = (120, 96, 60)


def make_map():
    fine = 4                                    # supersample before the grid
    gw = 360 // MAP_CELL
    gh = (MAP_LAT_TOP - MAP_LAT_BOTTOM) // MAP_CELL
    mask = Image.new("L", (gw * fine, gh * fine), 0)
    md = ImageDraw.Draw(mask)
    for poly in LAND_POLYS:
        pts = [((lon + 180) / MAP_CELL * fine, (MAP_LAT_TOP - lat) / MAP_CELL * fine) for lon, lat in poly]
        md.polygon(pts, fill=255)
    grid = mask.resize((gw, gh), Image.BOX).point(lambda v: 255 if v >= 100 else 0)

    im = Image.new("RGB", (gw, gh), OCEAN)
    px, g = im.load(), grid.load()
    for y in range(gh):
        for x in range(gw):
            if g[x, y]:
                px[x, y] = LAND_SHADE if (x + y) % 5 == 0 else LANDC
            elif y % 10 == 5 and x % 4 < 2:
                px[x, y] = OCEAN_LINE           # faint dashed latitude lines
    # a one-pixel coast where land meets sea
    for y in range(gh):
        for x in range(gw):
            if g[x, y] and any(0 <= x + dx < gw and 0 <= y + dy < gh and not g[x + dx, y + dy]
                               for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                px[x, y] = COAST
    return im.resize((gw * MAP_BLOW, gh * MAP_BLOW), Image.NEAREST)


def make_map_button():
    # the theme button's frame with its cycle icon painted out and a pin in
    im = Image.open(os.path.join(ASSETS, "theme_button.png")).convert("RGBA")
    face = im.getpixel((30, 45))
    d = ImageDraw.Draw(im)
    d.rectangle([56, 12, 104, 78], fill=face)
    ink = (148, 88, 40, 255)
    d.polygon([(64, 30), (76, 24), (84, 30), (96, 24), (96, 62), (84, 68), (76, 62), (64, 68)], fill=ink)
    d.polygon([(67, 33), (75, 28), (75, 60), (67, 64)], fill=face)
    d.polygon([(85, 33), (93, 28), (93, 60), (85, 64)], fill=face)
    d.ellipse([72, 16, 88, 32], fill=(200, 60, 50, 255))
    d.polygon([(74, 28), (86, 28), (80, 42)], fill=(200, 60, 50, 255))
    d.ellipse([77, 20, 83, 26], fill=face)
    return im


def main():
    for i, st in enumerate(STAGES):
        make_background(st, 100 + i).save(os.path.join(ASSETS, f"stage_{st['key']}_bg.png"))
        make_land(st["land"], 200 + i).save(os.path.join(ASSETS, f"stage_{st['key']}_land.png"))
    make_map().save(os.path.join(ASSETS, "map_world.png"))
    make_map_button().save(os.path.join(ASSETS, "map_button.png"))
    print(f"wrote {len(STAGES) * 2 + 2} images to {ASSETS}")


if __name__ == "__main__":
    main()
