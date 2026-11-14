"""itch.io cover image (630x500, rendered at 2x) from local SDXL + game art.

    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_cover.py render
    python tools/make_cover.py install

`render` paints background candidates (several seeds) to
ImageGenFarm/outputs/ratcopter/cover/. `install` composites the chosen seed
with the pilots' high-res flying renders (the green-screen SDXL frames that
make_ai_art.py turns into char_<key>.png) and the game's Troika title font,
writing cover.png (1260x1000) and cover_630x500.png to the repo root.
"""

import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_ai_art as art  # noqa: E402  (SDXL loader, paths, sprite keying)

ROOT = art.ROOT
OUT = art.OUT / "cover"
SEEDS = (5, 11, 23, 37, 51, 77)
PICK = 77

W, H = 1260, 1000

PROMPT = (
    "epic wide video game key art background, a magical world tour skyline at golden "
    "sunset: the Eiffel Tower, the Statue of Liberty, Tokyo Tower and the Sydney Opera "
    "House standing together on the horizon, huge glowing orange and pink sky with "
    "dramatic fluffy clouds and sun rays, in the foreground big rusty green sewer pipes "
    "and an open manhole glowing with green light, steam rising, lots of open sky in "
    "the upper half, " + art.STYLE)
NEG = art.NEG + ", rat, mouse, bird, airplane, helicopter"


def render():
    pipe = art.load()
    for seed in SEEDS:
        art.run(pipe, OUT / f"bg_s{seed}.png", PROMPT, seed, steps=36,
                negative=NEG, width=1216, height=960)


# ---------------------------------------------------------------- composite

def cutout(key, seed=23):
    """A pilot's flying render keyed off its green backdrop, cropped tight."""
    img = Image.open(art.out("sprite", key, seed)).convert("RGB")
    r, g, b = img.split()
    # green dominance -> transparency, with a soft edge and green spill removed
    dom = ImageChops.subtract(g, ImageChops.lighter(r, b))
    alpha = dom.point(lambda v: 255 if v < 40 else (0 if v > 90 else int(255 * (90 - v) / 50)))
    alpha = alpha.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(0.8))
    g2 = ImageChops.darker(g, ImageChops.lighter(r, b).point(lambda v: min(255, v + 25)))
    rgba = Image.merge("RGBA", (r, g2, b, alpha))
    return rgba.crop(alpha.point(lambda v: 255 if v > 40 else 0).getbbox())


def outlined(sprite, width=6, color=(20, 14, 30, 255)):
    """Thick ink outline so the small game sprite reads on a busy cover."""
    a = sprite.getchannel("A")
    grown = a.filter(ImageFilter.MaxFilter(width * 2 + 1))
    pad = width + 2
    out = Image.new("RGBA", (sprite.width + pad * 2, sprite.height + pad * 2), (0, 0, 0, 0))
    ring = Image.new("RGBA", grown.size, color)
    ring.putalpha(grown)
    out.alpha_composite(ring, (pad, pad))
    out.alpha_composite(sprite, (pad, pad))
    return out


def place(canvas, sprite, height, center, angle=0, shadow=True):
    s = sprite.resize((round(sprite.width * height / sprite.height), height), Image.LANCZOS)
    if angle:
        s = s.rotate(angle, resample=Image.BICUBIC, expand=True)
    x, y = center[0] - s.width // 2, center[1] - s.height // 2
    if shadow:
        sh = Image.new("RGBA", s.size, (10, 0, 20, 0))
        sh.putalpha(s.getchannel("A").point(lambda v: v * 0.45).filter(ImageFilter.GaussianBlur(10)))
        canvas.alpha_composite(sh, (x + 14, y + 18))
    canvas.alpha_composite(s, (x, y))


def speed_lines(canvas, right_x, y0, y1, length, color, n=6, seed=3):
    """Motion streaks trailing off to the left of a pilot, fading out."""
    import random
    rnd = random.Random(seed)
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for i in range(n):
        y = y0 + (y1 - y0) * (i + 0.5) / n + rnd.randint(-12, 12)
        L = rnd.randint(length // 2, length)
        x1 = right_x - rnd.randint(0, 40)
        w = rnd.choice((4, 6, 8))
        steps = 24
        for k in range(steps):
            a = int(color[3] * (k + 1) / steps)
            xa = x1 - L + L * k / steps
            d.line((xa, y, xa + L / steps + 1, y), fill=color[:3] + (a,), width=w)
    canvas.alpha_composite(layer.filter(ImageFilter.GaussianBlur(1.2)))


def title(canvas, text, center_x, top, size, fill, ink, shadow, stroke=14, tilt=-4):
    font = ImageFont.truetype(str(art.ASSETS / "troika.otf"), size)
    tw, th = font.getbbox(text, stroke_width=stroke)[2:]
    layer = Image.new("RGBA", (tw + 80, th + 80), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    # deep drop shadow, then outline + fill, then a top highlight band
    d.text((40 + 10, 40 + 14), text, font=font, fill=shadow, stroke_width=stroke, stroke_fill=shadow)
    d.text((40, 40), text, font=font, fill=fill, stroke_width=stroke, stroke_fill=ink)
    hi = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    ImageDraw.Draw(hi).text((40, 40), text, font=font, fill=(255, 255, 255, 255))
    mask = hi.getchannel("A")
    band = Image.linear_gradient("L").resize(layer.size).point(lambda v: 110 if v < 105 else 0)
    hl = Image.new("RGBA", layer.size, (255, 255, 230, 0))
    hl.putalpha(ImageChops.multiply(mask, band))
    layer.alpha_composite(hl)
    layer = layer.rotate(-tilt, resample=Image.BICUBIC, expand=True)
    canvas.alpha_composite(layer, (center_x - layer.width // 2, top))
    return top + layer.height


def install():
    bg = Image.open(OUT / f"bg_s{PICK}.png").convert("RGB")
    # cover-crop to 630:500
    scale = max(W / bg.width, H / bg.height)
    bg = bg.resize((round(bg.width * scale), round(bg.height * scale)), Image.LANCZOS)
    bg = bg.crop(((bg.width - W) // 2, (bg.height - H) // 2,
                  (bg.width - W) // 2 + W, (bg.height - H) // 2 + H))
    bg = ImageEnhance.Color(bg).enhance(1.15)
    canvas = bg.convert("RGBA")

    # darken the top for the title and the edges as a vignette
    grad = Image.linear_gradient("L").resize((W, H))
    top = Image.new("RGBA", (W, H), (25, 10, 45, 0))
    top.putalpha(grad.point(lambda v: int(170 * max(0, 1 - v / 110) ** 1.6)))
    canvas.alpha_composite(top)
    vig = Image.radial_gradient("L").resize((W, H)).point(lambda v: int(max(0, v - 120) * 1.1))
    vl = Image.new("RGBA", (W, H), (15, 5, 25, 0))
    vl.putalpha(vig)
    canvas.alpha_composite(vl)

    # the rival chasing in the back, the hero big up front
    speed_lines(canvas, 250, 600, 760, 230, (255, 245, 220, 150), n=4, seed=3)
    place(canvas, outlined(cutout("zippy"), 5), 340, (300, 650), angle=8)
    speed_lines(canvas, 750, 600, 900, 420, (255, 245, 220, 170), n=6, seed=9)
    place(canvas, outlined(cutout("rufus"), 7), 580, (830, 700), angle=6)

    y = title(canvas, "RATCOPTER", W // 2, 10, 210, (255, 196, 40, 255),
              (40, 16, 30, 255), (30, 0, 40, 200))
    title(canvas, "SEWER RACE", W // 2, y - 85, 74, (140, 255, 120, 255),
          (20, 30, 20, 255), (0, 0, 0, 170), stroke=9, tilt=-3)

    canvas = canvas.convert("RGB")
    canvas.save(ROOT / "cover.png", optimize=True)
    canvas.resize((630, 500), Image.LANCZOS).save(ROOT / "cover_630x500.png", optimize=True)
    print("wrote cover.png, cover_630x500.png")


if __name__ == "__main__":
    {"render": render, "install": install}[sys.argv[1]]()
