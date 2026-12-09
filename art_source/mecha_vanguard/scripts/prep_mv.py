"""参考画像の各視点を 4 倍に拡大し、背景を取り除いて正方形の RGBA にする。
python prep_mv.py <in_dir> <out_dir> names...
"""
import os
import sys

sys.path.insert(0, os.path.expanduser("~/hunyuan3d/repo"))
from torchvision_fix import apply_fix  # noqa: E402

apply_fix()
import numpy as np  # noqa: E402
from PIL import Image
from basicsr.archs.rrdbnet_arch import RRDBNet
from realesrgan import RealESRGANer
from rembg import new_session, remove

in_dir, out_dir = sys.argv[1:3]
names = sys.argv[3:]
os.makedirs(out_dir, exist_ok=True)
model = RRDBNet(num_in_ch=3, num_out_ch=3, num_feat=64, num_block=23, num_grow_ch=32, scale=4)
up = RealESRGANer(scale=4, model_path=os.path.expanduser("~/hunyuan3d/repo/hy3dpaint/ckpt/RealESRGAN_x4plus.pth"),
                  model=model, half=True, device="cuda")
sess = new_session("isnet-general-use")
for n in names:
    im = np.asarray(Image.open(f"{in_dir}/{n}.png").convert("RGB"))[:, :, ::-1]
    big, _ = up.enhance(im, outscale=4)
    big = Image.fromarray(big[:, :, ::-1])
    big.save(f"{out_dir}/{n}_x4.png")
    rgba = remove(big, session=sess)
    # 正方形に置き、周りに余白を取る
    bb = rgba.getchannel("A").point(lambda a: 255 if a > 20 else 0).getbbox()
    rgba = rgba.crop(bb)
    s = int(max(rgba.size) * 1.15)
    sq = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    sq.paste(rgba, ((s - rgba.width) // 2, (s - rgba.height) // 2))
    sq = sq.resize((1024, 1024), Image.LANCZOS)
    sq.save(f"{out_dir}/{n}_rgba.png")
    flat = Image.new("RGB", sq.size, (255, 255, 255))
    flat.paste(sq, mask=sq.getchannel("A"))
    flat.save(f"{out_dir}/{n}_check.png")
    print("PREP", n, big.size, bb)
