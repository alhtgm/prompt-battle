"""参考画像を Real-ESRGAN で 4 倍に拡大する。python up.py in.png out.png"""
import os
import sys

sys.path.insert(0, os.path.expanduser("~/hunyuan3d/repo"))
from torchvision_fix import apply_fix  # noqa: E402

apply_fix()
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402
from basicsr.archs.rrdbnet_arch import RRDBNet  # noqa: E402
from realesrgan import RealESRGANer  # noqa: E402

model = RRDBNet(num_in_ch=3, num_out_ch=3, num_feat=64, num_block=23, num_grow_ch=32, scale=4)
up = RealESRGANer(scale=4, model_path=os.path.expanduser("~/hunyuan3d/repo/hy3dpaint/ckpt/RealESRGAN_x4plus.pth"),
                  model=model, half=True, device="cuda")
im = np.asarray(Image.open(sys.argv[1]).convert("RGB"))[:, :, ::-1]
big, _ = up.enhance(im, outscale=4)
Image.fromarray(big[:, :, ::-1]).save(sys.argv[2])
print("UP", big.shape)
