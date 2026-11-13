"""Repaint the stage art with local SDXL from the sibling ImageGenFarm project.

Run with ImageGenFarm's Python (it has torch/diffusers and the SDXL cache):

    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_ai_art.py render bg
    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_ai_art.py render tex
    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_ai_art.py render coin
    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_ai_art.py render map
    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_ai_art.py render portrait
    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_ai_art.py render pipe
    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_ai_art.py render sprite
    ..\\ImageGenFarm\\.venv\\Scripts\\python.exe tools/make_ai_art.py install

`render` writes candidates (several seeds each) to
ImageGenFarm/outputs/ratcopter/<kind>/ and skips files that already exist.
`install` builds the game files from the seeds chosen in PICK below.

  bg    img2img over the procedural stage_<key>_bg.png from make_stages.py
        (kept as the layout guide in tools/ai_art_guides/), so each landmark
        and the horizon stay where they were -- everything that should show
        must stand above the land strip at 81% of the lane height.
        Installed at 932x1080: twice the lane's on-screen size (main.lua
        draws it LANE_W x LANE_H, ~466x540), so it is no longer stretched.
  tex   seamless textures (circular conv padding) for the land strips.
        A strip is drawn LANE_W*2 wide and wraps every LANE_W, so its left
        and right halves must be identical: one tileable period, twice.
  coin  gold coin icon; silver is the same coin desaturated.
  map   seamless ocean and parchment textures, painted through the original
        map_world.png's land mask at 2x -- coastlines must stay put because
        STAGE.mapXY() projects city lat/lon onto it.
  portrait  pilot portraits for the select and VS screens (CHAR in main.lua).
  pipe  a seamless material per city, wrapped round the jaw outlines of
        make_pipe_shapes.py (same notch_at, so hitboxes still match) as
        jaw_city_<key>_<shape>.png at 2x, with cylinder shading and a
        darker mouth band.
  sprite  each pilot's flying sprite sheet, char_<key>.png. SDXL cannot
        keep four animation frames consistent, so frame 1 of bird.png is
        repainted (img2img, keeping the pose) in the pilot's portrait look,
        cut out, and frames 2-4 are that one image turned to each original
        frame's tilt, with the rotor mirrored on alternate frames so it
        still reads as spinning.
"""

import os
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter, ImageOps

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_pipe_shapes as shapes  # noqa: E402  (jaw outline maths)

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "mainGame" / "Assets"
GUIDES = ROOT / "tools" / "ai_art_guides"
FARM = ROOT.parent / "ImageGenFarm"
OUT = FARM / "outputs" / "ratcopter"
os.environ.setdefault("HF_HOME", str(FARM / "models" / "huggingface"))
os.environ.setdefault("HF_HUB_OFFLINE", "1")

MODEL = "stabilityai/stable-diffusion-xl-base-1.0"
SEEDS = (11, 23, 37)

STYLE = ("hand-painted 2D cartoon video game background, storybook illustration, "
         "clean dark ink outlines, soft cel shading, rich painterly colors, "
         "highly detailed, side-scrolling game art")
NEG = ("text, letters, watermark, signature, logo, people, person, crowd, animal, "
       "character, photograph, photo, photorealistic, 3d render, blurry, noisy, "
       "frame, border, collage, grid, split screen, lowres, jpeg artifacts")

# key -> scene description, matched to the landmark already in the guide
STAGES = {
    "newyork": "New York City skyline, the green Statue of Liberty on the left, tall grey "
               "skyscrapers with lit windows, bright blue daytime sky with fluffy white clouds",
    "rio": "Rio de Janeiro, Christ the Redeemer statue on top of a lush green Corcovado "
           "mountain, Sugarloaf mountain beside it, tropical green hills, bright blue sky with clouds",
    "paris": "Paris at sunset, the Eiffel Tower in the center, rows of cream Parisian buildings "
             "with grey roofs, glowing pink and peach sky, soft clouds",
    "rome": "Rome, the ancient Colosseum ruins with arched windows, warm golden afternoon sky, "
            "cypress trees, terracotta rooftops",
    "cairo": "the Great Pyramids of Giza in a golden desert, large glowing sun, "
             "orange sunset sky, sand dunes",
    "agra": "the white marble Taj Mahal with its dome and four minarets, purple and pink "
            "dusk sky, Indian city buildings on both sides, garden trees",
    "tokyo": "Tokyo at dusk, red and white Tokyo Tower in front of snow-capped Mount Fuji, "
             "city skyline with glowing windows, purple twilight sky",
    "sydney": "Sydney at night, white sail roofs of the Sydney Opera House under the arch of "
              "the Harbour Bridge, deep blue starry night sky, city lights",
}

BG_GEN = (896, 1024)      # SDXL size nearest the lane's 0.86 aspect
BG_OUT = (932, 1080)
BG_STRENGTH = 0.8

# land strip: (rim color, band texture prompt, fill texture prompt)
LAND = {
    "newyork": ((28, 28, 32), "grey concrete sidewalk curb with yellow painted edge",
                "dark grey city asphalt road surface"),
    "rio": ((24, 24, 24), "black and white wavy portuguese stone mosaic pavement",
            "golden beach sand"),
    "paris": ((40, 34, 38), "grey rounded cobblestones", "pale beige gravel path"),
    "rome": ((50, 34, 24), "old cream travertine stone blocks", "terracotta brown packed earth"),
    "cairo": ((70, 44, 20), "weathered sandstone blocks", "rippled golden desert sand"),
    "agra": ((60, 24, 20), "red sandstone tiles", "dusty red earth with small stones"),
    "tokyo": ((30, 26, 40), "green grass covered in pink cherry blossom petals",
              "dark grey stone paving slabs"),
    "sydney": ((18, 22, 40), "weathered wooden boardwalk planks",
               "dark blue grey sandstone rock"),
}
TEX_STYLE = ("seamless tileable texture, flat top-down view, even lighting, "
             "hand-painted 2D cartoon game texture, clean outlines, cel shading")
LAND_OUT = (1864, 206)    # 2 * LANE_W x LAND_HEIGHT_FRACTION * LANE_H, at 2x
RIM_H, BAND_H = 8, 52

# seed chosen for each candidate after review
PICK = {
    "bg": {k: 23 for k in STAGES},
    "band": {"newyork": 23, "rio": 11, "paris": 11, "rome": 23, "cairo": 23,
             "agra": 23, "tokyo": 23, "sydney": 23},
    "fill": {"newyork": 11, "rio": 23, "paris": 23, "rome": 37, "cairo": 11,
             "agra": 11, "tokyo": 23, "sydney": 11},
    "coin": 37,
    "map": {"ocean": 23, "land": 23},
    "portrait": {"rufus": 23, "zippy": 37, "mimi": 23, "volt": 23, "tank": 23},
    "pipe": {"newyork": 11, "rio": 11, "paris": 11, "rome": 23, "cairo": 11,
             "agra": 23, "tokyo": 11, "sydney": 23},
    "sprite": {"rufus": 23, "zippy": 23, "mimi": 23, "volt": 23, "tank": 23},
}


def out(kind, name, seed):
    return OUT / kind / f"{name}_s{seed}.png"


# ---------------------------------------------------------------- SDXL

def load(img2img=False):
    import torch
    from diffusers import StableDiffusionXLImg2ImgPipeline, StableDiffusionXLPipeline

    cls = StableDiffusionXLImg2ImgPipeline if img2img else StableDiffusionXLPipeline
    pipe = cls.from_pretrained(MODEL, dtype=torch.float16, variant="fp16",
                               use_safetensors=True, local_files_only=True,
                               add_watermarker=False)
    pipe.enable_model_cpu_offload()
    pipe.vae.enable_tiling()
    return pipe


def set_tiling(pipe, on):
    import torch
    for model in (pipe.unet, pipe.vae):
        for m in model.modules():
            if isinstance(m, torch.nn.Conv2d):
                m.padding_mode = "circular" if on else "zeros"
    # tiled VAE decoding would break the wraparound
    (pipe.vae.disable_tiling if on else pipe.vae.enable_tiling)()


def run(pipe, path, prompt, seed, steps=32, **kw):
    import torch
    if path.exists():
        print("exists", path.name, flush=True)
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    print("render", path.name, flush=True)
    img = pipe(prompt=prompt, negative_prompt=kw.pop("negative", NEG),
               num_inference_steps=steps, guidance_scale=7.0,
               generator=torch.Generator("cpu").manual_seed(seed), **kw).images[0]
    img.save(path)


def guide(name):
    """The procedural original, kept so re-runs don't feed on AI output."""
    GUIDES.mkdir(parents=True, exist_ok=True)
    g = GUIDES / name
    if not g.exists():
        Image.open(ASSETS / name).convert("RGB").save(g)
    return Image.open(g).convert("RGB")


def render_bg():
    pipe = load(img2img=True)
    for key, scene in STAGES.items():
        init = guide(f"stage_{key}_bg.png").resize(BG_GEN, Image.BICUBIC)
        init = init.filter(ImageFilter.GaussianBlur(2))   # soften the pixel bands
        for seed in SEEDS:
            run(pipe, out("bg", key, seed), f"{scene}, {STYLE}", seed, steps=40,
                image=init, strength=BG_STRENGTH)


def render_tex():
    pipe = load()
    set_tiling(pipe, True)
    for key, (_, band, fill) in LAND.items():
        for seed in SEEDS:
            for kind, what in (("band", band), ("fill", fill)):
                run(pipe, out(kind, key, seed), f"{what}, {TEX_STYLE}", seed, steps=28,
                    width=1024, height=1024)


def render_coin():
    pipe = load()
    for seed in SEEDS + (51, 67):
        run(pipe, out("coin", "gold", seed),
            "a single shiny gold coin seen straight on, embossed cute rat head emblem, thick "
            "raised rim, centered, isolated on plain white background, game item icon, "
            "hand-painted 2D cartoon, clean dark ink outline, cel shading", seed,
            negative=NEG + ", multiple coins, stack, perspective, tilted, shadow",
            width=1024, height=1024)


PILOTS = {
    "rufus": ("warm orange-brown fur, brown leather aviator cap and goggles pushed up, "
              "red scarf, confident friendly smile", "sky blue"),
    "zippy": ("bright blue fur, red sporty headband, cheeky toothy grin, winking", "orange"),
    "mimi": ("soft pink fur, small white flower behind one ear, calm dreamy half-closed eyes, "
             "gentle smile", "mint green"),
    "volt": ("electric yellow fur, spiky hair crackling with little lightning sparks, "
             "excited wide eyes", "deep purple"),
    "tank": ("dark slate grey fur, big burly shoulders, yellow hard hat, small scar on the nose, "
             "tough determined frown", "red"),
}


def render_portrait():
    pipe = load()
    for key, (look, bg) in PILOTS.items():
        for seed in SEEDS:
            run(pipe, out("portrait", key, seed),
                f"character portrait of a cute cartoon rat pilot, {look}, wearing a small "
                f"backpack with a helicopter rotor, head and shoulders, facing the viewer, "
                f"centered, plain flat {bg} background, video game character select portrait, "
                f"hand-painted 2D cartoon, bold clean dark ink outlines, cel shading, vibrant",
                seed, negative=NEG.replace("animal, character, ", "") + ", human, multiple characters",
                width=1024, height=1024)


MAP_TEX = {
    "ocean": "deep blue ocean water with soft painted wave strokes and small white wave crests",
    "land": "warm tan parchment map terrain with faint painted green grass patches and tiny hills",
}


# city -> pipe material; each stage's pipes are its own (STAGE.list in main.lua)
PIPES = {
    "newyork": "oxidized green copper metal plates with rows of rivets, verdigris patina",
    "rio": "green bamboo stalks with nodes and vertical fibers",
    "paris": "dark wrought iron with art nouveau ornamental relief swirls",
    "rome": "white marble column with vertical fluting grooves",
    "cairo": "sandstone carved with rows of egyptian hieroglyphs",
    "agra": "white marble with red and green floral inlay pattern",
    "tokyo": "glossy red lacquered wood with thin black bands",
    "sydney": "weathered grey wooden harbour pylon with barnacles",
}


def render_pipe():
    pipe = load()
    set_tiling(pipe, True)
    for key, what in PIPES.items():
        for seed in SEEDS[:2]:
            run(pipe, out("pipe", key, seed),
                f"{what}, seamless tileable texture, flat front view, even lighting, "
                f"hand-painted 2D cartoon game texture, clean outlines, cel shading",
                seed, steps=28, width=1024, height=1024)


SPRITE_KEY = (0, 177, 64)   # backdrop the sprite is painted on, keyed out after


# What each portrait (as rendered) actually shows -- SDXL did not always keep
# the fur colour asked for in PILOTS -- and the fur ramp the guide is
# recoloured to first, since img2img otherwise keeps bird.png's brown.
SPRITE_LOOK = {
    "rufus": ("brown fur, brown leather aviator cap with goggles, red scarf", None),
    "zippy": ("white and light grey fur, blue headphones, orange jacket",
              ((70, 78, 96), (238, 242, 250))),
    "mimi": ("white fur, pink jacket, mint green aviator helmet with goggles",
             ((96, 86, 96), (250, 245, 248))),
    "volt": ("bright yellow fur, yellow jacket over a purple shirt, aviator goggles",
             ((120, 90, 0), (255, 238, 90))),
    "tank": ("dark grey fur, yellow hard hat with a headlamp, red jacket",
             ((26, 28, 36), (140, 146, 158))),
}


def sprite_guide(key="rufus"):
    """bird.png frame 1 at 5x on the key colour, 1024x768, for img2img, its
    warm fur and rotor recoloured to the pilot's ramp."""
    f1 = Image.open(ASSETS / "bird.png").convert("RGBA").crop((0, 0, 280, 200))
    ramp = SPRITE_LOOK[key][1]
    if ramp:
        hsv = f1.convert("RGB").convert("HSV")
        h, sat, _ = hsv.split()
        warm = Image.new("L", f1.size)
        hp, spx, wp = h.load(), sat.load(), warm.load()
        for y in range(f1.height):
            for x in range(f1.width):
                if (hp[x, y] < 48 or hp[x, y] > 250) and spx[x, y] > 30:
                    wp[x, y] = 255
        recol = ImageOps.colorize(ImageOps.grayscale(f1.convert("RGB")), ramp[0], ramp[1]).convert("RGBA")
        recol.putalpha(f1.getchannel("A"))
        f1 = Image.composite(recol, f1, warm)
    canvas = Image.new("RGBA", (1024, 768), SPRITE_KEY + (255,))
    big = f1.resize((1008, 720), Image.LANCZOS)
    canvas.alpha_composite(big, (8, 24))
    return canvas.convert("RGB")


def render_sprite():
    pipe = load(img2img=True)
    for key, (look, _) in SPRITE_LOOK.items():
        init = sprite_guide(key)
        for seed in SEEDS:
            run(pipe, out("sprite", key, seed),
                f"a cute cartoon rat pilot flying, hanging from a helicopter rotor on a pole "
                f"strapped to its back, {look}, side view facing right, full body with long "
                f"tail, isolated on a flat plain green background, 2D game sprite, "
                f"bold clean dark ink outlines, cel shading, vibrant", seed, steps=40,
                negative=NEG.replace("animal, character, ", "") + ", human, multiple characters, "
                "cropped, front view", image=init, strength=0.65 if key != "rufus" else 0.6)


def render_map():
    # img2img over the map moved the coastlines or only blurred them, so the
    # map is instead painted from two seamless textures through the original
    # land mask (see build_map)
    pipe = load()
    set_tiling(pipe, True)
    for name, what in MAP_TEX.items():
        for seed in SEEDS[:2]:
            run(pipe, out("map", name, seed), f"{what}, {TEX_STYLE}", seed, steps=28,
                width=1024, height=1024)


# ---------------------------------------------------------------- install

# The backgrounds are knocked back so pilots, pipes and coins read in front
# of them: less saturation and contrast, plus a light haze.
BG_SATURATION, BG_CONTRAST, BG_HAZE = 0.68, 0.7, 0.14


def soften(img):
    img = ImageEnhance.Color(img).enhance(BG_SATURATION)
    img = ImageEnhance.Contrast(img).enhance(BG_CONTRAST)
    return Image.blend(img, Image.new("RGB", img.size, (236, 240, 246)), BG_HAZE)


def build_land(key):
    rim, _, _ = LAND[key]
    W, H = LAND_OUT
    period = W // 2
    band = Image.open(out("band", key, PICK["band"][key])).convert("RGB")
    fill = Image.open(out("fill", key, PICK["fill"][key])).convert("RGB")
    # resample so a whole number of tiles fit the period exactly -> seamless wrap
    def periodic(tex, h, tiles):
        side = period // tiles
        t = tex.resize((side, side), Image.LANCZOS)
        s = Image.new("RGB", (side * tiles, h))
        for i in range(tiles):
            s.paste(t.crop((0, 0, side, h)), (i * side, 0))
        return s.resize((period, h), Image.LANCZOS)

    half = Image.new("RGB", (period, H))
    half.paste(periodic(fill, H, 4), (0, 0))
    half.paste(periodic(band, BAND_H, 8), (0, RIM_H))
    d = ImageDraw.Draw(half)
    d.rectangle([0, 0, period, RIM_H - 1], fill=rim)
    # shade under the band so it reads as a ledge
    shadow = Image.new("L", (period, 14))
    for y in range(14):
        ImageDraw.Draw(shadow).line([(0, y), (period, y)], fill=int(120 * (1 - y / 14)))
    dark = Image.new("RGB", (period, 14), (0, 0, 0))
    region = half.crop((0, RIM_H + BAND_H, period, RIM_H + BAND_H + 14))
    half.paste(Image.composite(dark, region, shadow), (0, RIM_H + BAND_H))
    d.line([(0, RIM_H + BAND_H), (period, RIM_H + BAND_H)], fill=rim, width=3)
    strip = Image.new("RGB", (W, H))
    strip.paste(half, (0, 0))
    strip.paste(half, (period, 0))
    return strip


def build_map():
    """map_world.png at 2x: the guide's exact coastlines, painted."""
    W, H = 1440, 560
    g = guide("map_world.png")
    r, _, b = g.split()
    # tan land vs blue sea, smoothed on the way up so the pixel steps go
    land = Image.new("L", g.size)
    rp, bp, lp = r.load(), b.load(), land.load()
    for y in range(g.height):
        for x in range(g.width):
            lp[x, y] = 255 if rp[x, y] > bp[x, y] else 0
    # the guide is 2-degree blocks (8px here); blur past them before thresholding
    mask = land.resize((W, H), Image.BICUBIC).filter(ImageFilter.GaussianBlur(6))
    mask = mask.point(lambda v: 255 if v > 127 else 0)

    def tiled(name, side):
        t = Image.open(out("map", name, PICK["map"][name])).convert("RGB")
        t = t.resize((side, side), Image.LANCZOS)
        img = Image.new("RGB", (W, H))
        for x in range(0, W, side):
            for y in range(0, H, side):
                img.paste(t, (x, y))
        return img

    def solid(color):
        return Image.new("RGB", (W, H), color)

    # squeezed into a calm blue band around the map blocker's (40, 96, 140)
    # so the route and city nodes stay readable on top of it
    sea = ImageOps.colorize(ImageOps.grayscale(tiled("ocean", 480)), (32, 84, 128), (84, 142, 186))
    shallows = mask.filter(ImageFilter.MaxFilter(15)).filter(ImageFilter.GaussianBlur(8))
    sea = Image.composite(solid((150, 205, 230)), sea, shallows.point(lambda v: int(v * 0.45)))
    img = Image.composite(tiled("land", 360), sea, mask)
    # a 2px outline just outside the land: dilated mask minus the land
    outline = ImageChops.subtract(mask.filter(ImageFilter.MaxFilter(5)), mask)
    return Image.composite(solid((92, 62, 30)), img, outline)


def build_city_jaw(tex, shape):
    """One top jaw at 2x (200x1120): the city material on make_pipe_shapes'
    outline, shaded as a cylinder, with a darker band at the mouth."""
    import math
    k = 2
    W, H = shapes.JAW_W * k, shapes.JAW_H * k
    half = shapes.ART_HALF_FRAC * W / 2.0
    centre = (W - 1) / 2.0
    left, right = int(round(centre - half)), int(round(centre + half))
    bw = right - left + 1
    tile = tex.convert("RGB").resize((bw * 2, bw * 2), Image.LANCZOS)
    tile = tile.crop((bw // 2, 0, bw // 2 + bw, bw * 2))
    body = Image.new("RGB", (bw, H))
    for y in range(0, H, tile.height):
        body.paste(tile, (0, y))
    bp = body.load()
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = img.load()
    rim = shapes.RIM_PX * k
    flat = H - shapes.NOTCH_PX * k
    for x in range(left, right + 1):
        t = (x - left) / max(1, bw - 1)
        light = 0.5 + 0.62 * math.sin(math.pi * t) ** 0.55
        spec = 60 * math.exp(-((t - 0.3) / 0.07) ** 2)
        edge = min(x - left, right - x)
        tip = flat + shapes.notch_at(shape, (x - centre) / half) * k
        for y in range(H):
            if y >= tip:
                break
            r, g, b = bp[x - left, y]
            kk = light
            if y > tip - rim:
                kk *= 0.72                     # the mouth band
            if tip - rim - 6 < y <= tip - rim:
                kk *= 1.25                     # a lit lip where the band starts
            sp = spec
            if edge < 3 or y > tip - 4:
                kk, sp = kk * 0.3, 0           # outline down the sides and round the tip
            c = [max(0, min(255, int(v * kk + sp))) for v in (r, g, b)]
            a = 255 if y < tip - 1 else int(255 * (tip - y))
            px[x, y] = (c[0], c[1], c[2], max(0, min(255, a)))
    return img


def cut_sprite(img):
    """The repainted frame back at 2x sprite size with the key colour
    flood-filled away from the edges -- the bold outline stops the fill."""
    rgb = img.convert("RGB").crop((8, 24, 1016, 744)).resize((560, 400), Image.LANCZOS)
    w, h = rgb.size
    p = rgb.load()

    def keyish(c):
        # green-dominant: the backdrop, not outlines or fur
        return c[1] > c[0] + 40 and c[1] > c[2] + 25

    bg = bytearray(w * h)
    stack = [(x, y) for x in range(w) for y in (0, h - 1)] + [(x, y) for y in range(h) for x in (0, w - 1)]
    while stack:
        x, y = stack.pop()
        if 0 <= x < w and 0 <= y < h and not bg[y * w + x] and keyish(p[x, y]):
            bg[y * w + x] = 1
            stack += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
    alpha = Image.new("L", (w, h), 255)
    ap = alpha.load()
    for y in range(h):
        for x in range(w):
            c = p[x, y]
            near_key = abs(c[0] - SPRITE_KEY[0]) + abs(c[1] - SPRITE_KEY[1]) + abs(c[2] - SPRITE_KEY[2]) < 110
            if bg[y * w + x] or near_key:   # near_key: backdrop shut inside the rotor blades
                ap[x, y] = 0
    alpha = alpha.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(0.7))
    # pull the green out of the fringe that survives the erode
    r, g, b = rgb.split()
    g = ImageChops.darker(g, ImageChops.lighter(r, b).point(lambda v: min(255, v + 30)))
    return Image.merge("RGBA", (r, g, b, alpha)).resize((280, 200), Image.LANCZOS)


def solid_mask(im):
    return im.getchannel("A").point(lambda v: 255 if v > 100 else 0)


def best_turn(sprite, target):
    """Angle and offset that best lay `sprite` over `target`'s silhouette."""
    ta = solid_mask(target)
    tb = ta.getbbox()
    best = None
    for ang in range(-10, 61, 2):
        ra = solid_mask(sprite.rotate(ang, resample=Image.BICUBIC, center=(140, 20)))
        rb = ra.getbbox()
        dx, dy = tb[0] - rb[0], tb[1] - rb[1]
        moved = ImageChops.offset(ra, dx, dy)
        inter = ImageChops.multiply(moved, ta).histogram()[255]
        union = ImageChops.lighter(moved, ta).histogram()[255]
        score = inter / max(1, union)
        if best is None or score > best[0]:
            best = (score, ang, dx, dy)
    return best[1:]


def build_sheet(key):
    painted = cut_sprite(Image.open(out("sprite", key, PICK["sprite"][key])))
    src = Image.open(ASSETS / "bird.png").convert("RGBA")
    # the rotor is the band above the ears in the upright frame; mirrored
    # round the hub its blades sweep the other way, which reads as a spin
    top = painted.getchannel("A").crop((0, 0, 280, 10)).getbbox() or (130, 0, 150, 10)
    hub = (top[0] + top[2]) // 2
    rotor_h = 44
    band = ImageOps.mirror(painted.crop((0, 0, 280, rotor_h)))
    band = ImageChops.offset(band, 2 * hub - 279, 0)
    flipped = painted.copy()
    flipped.paste(Image.new("RGBA", (280, rotor_h), (0, 0, 0, 0)), (0, 0))
    flipped.alpha_composite(band, (0, 0))
    sheet = Image.new("RGBA", (1120, 200), (0, 0, 0, 0))
    for f in range(4):
        base = painted if f % 2 == 0 else flipped
        if f == 0:
            frame = base
        else:
            # the tilt is measured between bird.png's own frames (same art, so
            # the fit is exact) and the move applied round the painted hub
            ang, _, _ = best_turn(src.crop((0, 0, 280, 200)), src.crop((f * 280, 0, f * 280 + 280, 200)))
            frame = base.rotate(ang, resample=Image.BICUBIC, center=(hub, 20))
        if f == 3:  # the sheet's 4th frame has always been a dark purple variant
            a = frame.getchannel("A")
            tint = ImageOps.colorize(ImageOps.grayscale(frame.convert("RGB")), (30, 0, 40), (190, 90, 200))
            frame = Image.merge("RGBA", (*tint.split(), a))
        sheet.alpha_composite(frame, (f * 280, 0))
    return sheet


def cut_coin(img, size):
    g = ImageOps.grayscale(img)
    # coin = not near-white; take its bounding circle
    mask = g.point(lambda v: 255 if v < 235 else 0).filter(ImageFilter.MedianFilter(9))
    box = mask.getbbox()
    cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
    r = max(box[2] - box[0], box[3] - box[1]) / 2
    crop = img.crop((int(cx - r), int(cy - r), int(cx + r), int(cy + r))).convert("RGBA")
    n = crop.width
    circle = Image.new("L", (n * 4, n * 4))
    ImageDraw.Draw(circle).ellipse([2, 2, n * 4 - 3, n * 4 - 3], fill=255)
    crop.putalpha(circle.resize((n, n), Image.LANCZOS))
    return crop.resize((size, size), Image.LANCZOS)


def install():
    for key in STAGES:
        img = Image.open(out("bg", key, PICK["bg"][key])).convert("RGB")
        soften(img.resize(BG_OUT, Image.LANCZOS)).save(ASSETS / f"stage_{key}_bg.png", optimize=True)
        guide(f"stage_{key}_land.png")
        build_land(key).save(ASSETS / f"stage_{key}_land.png", optimize=True)
    guide("gold.png"), guide("silver.png")
    gold = cut_coin(Image.open(out("coin", "gold", PICK["coin"])).convert("RGB"), 88)
    gold.save(ASSETS / "gold.png", optimize=True)
    rgb = ImageOps.grayscale(gold.convert("RGB"))
    rgb = ImageOps.autocontrast(rgb, cutoff=1).point(lambda v: int(70 + v * 0.75))
    silver = Image.merge("RGB", (rgb, rgb, rgb.point(lambda v: min(255, v + 12)))).convert("RGBA")
    silver.putalpha(gold.getchannel("A"))
    silver.save(ASSETS / "silver.png", optimize=True)
    build_map().save(ASSETS / "map_world.png", optimize=True)
    for key, seed in PICK["portrait"].items():
        p = Image.open(out("portrait", key, seed)).convert("RGB")
        p.resize((320, 320), Image.LANCZOS).save(ASSETS / f"portrait_{key}.png", optimize=True)
    for key in PIPES:
        tex = Image.open(out("pipe", key, PICK["pipe"][key]))
        for shape in shapes.SHAPE_DEPTH:
            if shape not in shapes.RETIRED:
                # 256 colours: looks the same and is a sixth of the size (24 of these)
                jaw = build_city_jaw(tex, shape).quantize(256, method=Image.Quantize.FASTOCTREE,
                                                         dither=Image.Dither.NONE)
                jaw.save(ASSETS / f"jaw_city_{key}_{shape}.png", optimize=True)
    for key in PICK["sprite"]:
        build_sheet(key).save(ASSETS / f"char_{key}.png", optimize=True)
    print("installed")


if __name__ == "__main__":
    cmd = sys.argv[1:]
    if cmd[:1] == ["render"]:
        {"bg": render_bg, "tex": render_tex, "coin": render_coin, "map": render_map,
         "portrait": render_portrait, "pipe": render_pipe, "sprite": render_sprite}[cmd[1]]()
    elif cmd[:1] == ["install"]:
        install()
    else:
        sys.exit(__doc__)
