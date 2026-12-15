"""Generate the cheese the rats eat (mainGame/Assets/cheese.png).

A wedge of yellow cheese seen three-quarters on: a pale top face, a deeper
front face with holes in it, an orange rind on the back and a dark outline so
it reads against both the sewer wall and the sky. Drawn at 22x22 and doubled
with nearest-neighbour to 44x44, the same size and chunky pixels as the gold
coin it replaced. main.lua draws it at CHEESE.size, and the cheese meter and
the wave wheel use the same file.

Run from the repo root:

    python tools/make_cheese.py
"""

import os

from PIL import Image, ImageDraw

OUT = os.path.join("mainGame", "Assets", "cheese.png")
N = 22        # drawn at N x N ...
SCALE = 2     # ... then blown up this much

OUTLINE = (92, 52, 14, 255)
TOP = (255, 232, 128, 255)
TOP_SHINE = (255, 246, 190, 255)
FRONT = (246, 190, 52, 255)
FRONT_SHADE = (222, 158, 34, 255)
RIND = (232, 128, 30, 255)
HOLE = (196, 128, 24, 255)
HOLE_DEEP = (160, 98, 18, 255)

# The wedge's corners. The thin edge points left; the thick end, where the
# rind is, is on the right.
TIP = (1, 13)
TOP_BACK_L = (13, 4)
TOP_BACK_R = (20, 7)
BOT_BACK_R = (20, 17)
BOT_FRONT = (8, 19)
TOP_FRONT = (8, 15)    # front corner of the top face
TIP_LOW = (1, 15)

# (x, y, size) holes in the front face, by their top-left pixel: size 2 is a
# 2x2 hole, size 3 a 3x3 one with its corners rounded off
HOLES = [(5, 15, 2), (11, 11, 3), (16, 14, 2), (11, 16, 2)]


def main():
    img = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    front = [TIP, TOP_FRONT, TOP_BACK_R, BOT_BACK_R, BOT_FRONT, TIP_LOW]
    top = [TIP, TOP_BACK_L, TOP_BACK_R, TOP_FRONT]
    d.polygon(front, fill=FRONT)
    d.polygon([TOP_FRONT, TOP_BACK_R, BOT_BACK_R, BOT_FRONT], fill=FRONT)
    # a darker band along the bottom of the front face for weight
    d.line([BOT_FRONT, BOT_BACK_R], fill=FRONT_SHADE, width=2)
    d.polygon(top, fill=TOP)
    d.line([(4, 12), (12, 6)], fill=TOP_SHINE)
    # rind down the thick end
    d.line([TOP_BACK_R, BOT_BACK_R], fill=RIND, width=1)
    d.line([(19, 8), (19, 17)], fill=RIND, width=1)
    for x, y, size in HOLES:
        for dy in range(size):
            for dx in range(size):
                corner = size == 3 and dx != 1 and dy != 1
                if corner:
                    continue
                # the upper-left of a hole is in shadow, the rest catches light
                deep = dy == 0 or (dx == 0 and size == 2)
                d.point((x + dx, y + dy), fill=HOLE_DEEP if deep else HOLE)
    # outline last, so it sits on top of every fill
    d.polygon(top, outline=OUTLINE)
    d.line([TOP_FRONT, BOT_FRONT], fill=OUTLINE)
    d.line([TIP, TIP_LOW, BOT_FRONT, BOT_BACK_R, TOP_BACK_R], fill=OUTLINE)
    img = img.resize((N * SCALE, N * SCALE), Image.NEAREST)
    img.save(OUT)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
