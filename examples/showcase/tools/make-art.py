# chezstro-i45
# Makes the showcase's artwork (src/assets/): abstract neon posters, one per
# act, plus the hero, the grounds and the stages map. Needs Pillow.
#   python3 tools/make-art.py src/assets
import math, random, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops
out = sys.argv[1]
def poster(w, h, seed, palette, style):
    r = random.Random(seed)
    base = Image.new("RGB", (w, h), palette[0])
    # soft gradient blobs
    glow = Image.new("RGB", (w, h), (0, 0, 0))
    d = ImageDraw.Draw(glow)
    for i in range(7):
        c = palette[1 + i % (len(palette) - 1)]
        x, y = r.uniform(0, w), r.uniform(0, h)
        rad = r.uniform(0.2, 0.55) * max(w, h)
        d.ellipse((x - rad, y - rad, x + rad, y + rad), fill=c)
    glow = glow.filter(ImageFilter.GaussianBlur(max(w, h) / 9))
    img = ImageChops.screen(base, glow.point(lambda v: int(v * 0.5)))
    d = ImageDraw.Draw(img)
    cx, cy = w * r.uniform(0.35, 0.65), h * r.uniform(0.35, 0.65)
    if style == "rings":
        for k in range(26, 0, -1):
            rad = k * max(w, h) / 34
            d.ellipse((cx - rad, cy - rad, cx + rad, cy + rad), outline=palette[1 + k % (len(palette) - 1)], width=max(2, w // 220))
    elif style == "bars":
        n = 42
        for k in range(n):
            x = k * w / n
            bh = h * (0.15 + 0.75 * abs(math.sin(k * 0.37 + seed)) * r.uniform(0.6, 1))
            d.rectangle((x + 3, h - bh, x + w / n - 3, h), fill=palette[1 + k % (len(palette) - 1)])
    elif style == "dots":
        step = max(w, h) // 40
        for y in range(0, h, step):
            for x in range(0, w, step):
                dist = math.hypot(x - cx, y - cy) / max(w, h)
                rad = step * 0.48 * max(0.05, 1 - dist * 1.6)
                d.ellipse((x - rad, y - rad, x + rad, y + rad), fill=palette[1 + (x // step + y // step) % (len(palette) - 1)])
    elif style == "bolt":
        pts = [(w * 0.58, 0), (w * 0.3, h * 0.55), (w * 0.5, h * 0.55), (w * 0.38, h), (w * 0.75, h * 0.4), (w * 0.53, h * 0.4), (w * 0.7, 0)]
        d.polygon(pts, fill=palette[1])
        for k in range(1, 6):
            d.line([(x + k * w * 0.02, y) for x, y in pts] + [(pts[0][0] + k * w * 0.02, 0)], fill=palette[2], width=max(2, w // 300))
    elif style == "waves":
        for k in range(18):
            ys = h * (k + 1) / 19
            pts = [(x, ys + math.sin(x / w * 6.28 * 2 + k * 0.5 + seed) * h * 0.06) for x in range(0, w + 10, 10)]
            d.line(pts, fill=palette[1 + k % (len(palette) - 1)], width=max(3, w // 150))
    # grain
    noise = Image.effect_noise((w, h), 28).convert("RGB")
    img = Image.blend(img, ImageChops.overlay(img, noise), 0.15)
    return img
P = {
  "acid": [(12, 6, 24), (255, 46, 151), (196, 255, 46), (46, 230, 255)],
  "lava": [(20, 4, 4), (255, 94, 20), (255, 200, 40), (255, 30, 90)],
  "ice": [(4, 10, 26), (60, 140, 255), (160, 240, 255), (180, 90, 255)],
  "jungle": [(4, 18, 10), (40, 255, 140), (255, 230, 60), (0, 160, 255)],
  "dusk": [(18, 6, 30), (255, 120, 180), (140, 80, 255), (255, 190, 90)],
}
poster(2400, 1260, 7, P["acid"], "bars").save(f"{out}/hero.jpg", quality=78)
poster(1800, 1000, 11, P["dusk"], "waves").save(f"{out}/grounds.jpg", quality=78)
acts = [("neon-vultures", "acid", "bolt"), ("the-semicolons", "ice", "rings"), ("lambda-lambda", "lava", "dots"),
        ("tail-call-tina", "jungle", "waves"), ("garbage-collective", "dusk", "bars"), ("macro-expansion", "lava", "rings"),
        ("call-cc-riders", "acid", "dots"), ("cons-cell-choir", "ice", "waves"), ("secret-guest", "jungle", "bolt")]
for i, (slug, pal, style) in enumerate(acts):
    poster(1200, 1200, 100 + i * 13, P[pal], style).save(f"{out}/{slug}.jpg", quality=78)
# a PNG too, for the stages map
poster(1200, 700, 3, P["ice"], "dots").quantize(64).save(f"{out}/stages.png", optimize=True)
