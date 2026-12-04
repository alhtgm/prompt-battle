"""AI の色の画像から、材質ごとの画像（色・金属らしさ・粗さ・発光）を作る。
python make_maps.py <color.png> <ai_roughness.jpg> <out_prefix>
明るい所 = 白銀の主装甲（光沢）、暗い所 = ダークガンメタル、彩度の高い青 = シアンの発光。
"""
import sys

import numpy as np
from PIL import Image, ImageFilter

src, rough_src, pre = sys.argv[1:4]
img = Image.open(src).convert("RGB")
rgb = np.asarray(img).astype(np.float32) / 255.0
hsv = np.asarray(img.convert("HSV")).astype(np.float32) / 255.0
hue, sat, val = hsv[..., 0], hsv[..., 1], hsv[..., 2]
lum = rgb @ np.array([0.299, 0.587, 0.114])


def smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# 発光：シアン〜青（色相 0.48〜0.70）、彩度と明るさが高い所
glow = smooth(sat, 0.35, 0.6) * smooth(val, 0.45, 0.75) * smooth(hue, 0.46, 0.5) * (1 - smooth(hue, 0.70, 0.74))
glow = np.asarray(Image.fromarray((glow * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))) / 255.0
# 白銀：明るく彩度の低い所
white = smooth(lum, 0.28, 0.62)
white = np.asarray(Image.fromarray((white * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.0))) / 255.0
white = white * (1 - glow)
dark = 1 - white - glow
dark = np.clip(dark, 0, 1)

# 色：白銀は少し青みのある明るい銀、ガンメタルは暗い灰色に寄せる（元の明暗の細部は残す）
silver = np.array([0.86, 0.88, 0.92])
gun = np.array([0.11, 0.12, 0.15])
cyan = np.array([0.25, 0.75, 1.0])
detail = (lum / np.maximum(np.where(white > 0.5, 0.72, 0.18), 1e-3))[..., None]
base = white[..., None] * silver * np.clip(detail, 0.75, 1.2) + dark[..., None] * gun * np.clip(detail, 0.5, 1.6) \
    + glow[..., None] * cyan * 0.6
# 青の線の周りに残った、薄い青みはそのまま少し残す
base = np.clip(base * 0.85 + rgb * 0.15, 0, 1)
Image.fromarray((base * 255).astype(np.uint8)).save(pre + "_basecolor.png")

# 金属らしさ：白銀 0.3（つやのある塗装）、ガンメタル 0.85、発光部 0.1
metal = white * 0.3 + dark * 0.85 + glow * 0.1
# 粗さ：白銀 0.3、ガンメタル 0.38。AI の粗さの画像で汚れの揺らぎを足す
ai_r = np.asarray(Image.open(rough_src).convert("L").resize(img.size)).astype(np.float32) / 255.0
rough = white * 0.3 + dark * 0.38 + glow * 0.3 + (ai_r - ai_r.mean()) * 0.25
rough = np.clip(rough, 0.12, 0.85)
Image.fromarray((metal * 255).astype(np.uint8)).save(pre + "_metallic.png")
Image.fromarray((rough * 255).astype(np.uint8)).save(pre + "_roughness.png")
emis = glow[..., None] * cyan
Image.fromarray((np.clip(emis, 0, 1) * 255).astype(np.uint8)).save(pre + "_emission.png")
print("MAPS", pre, "white%.2f dark%.2f glow%.3f" % (white.mean(), dark.mean(), glow.mean()))
