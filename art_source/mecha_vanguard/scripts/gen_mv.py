"""Hunyuan3D-2mv で、正面・左・背面の画像から形を作る（形だけ。色は後で塗る）。
python gen_mv.py <prep_dir> <out_dir> <seed> [views=front,left,back] [octree=384]
prep_dir の front_rgba.png / side_rgba.png（left として使う）/ back_rgba.png を読む。
"""
import os
import sys
import time

sys.path.insert(0, os.path.expanduser("~/hunyuan3d/repo2"))
import numpy as np  # noqa: E402
import torch  # noqa: E402
from PIL import Image  # noqa: E402
from hy3dgen.shapegen import DegenerateFaceRemover, FloaterRemover, Hunyuan3DDiTFlowMatchingPipeline  # noqa: E402

prep, out = sys.argv[1:3]
seed = int(sys.argv[3])
views = (sys.argv[4] if len(sys.argv) > 4 else "front,left,back").split(",")
octree = int(sys.argv[5]) if len(sys.argv) > 5 else 384
os.makedirs(out, exist_ok=True)
FILES = {"front": "front", "left": "side", "back": "back", "right": "side"}


def load(name):
    im = Image.open(f"{prep}/{FILES[name]}_rgba.png").convert("RGBA")
    a = np.asarray(im).copy()
    a[:, :, 3] = np.where(a[:, :, 3] > 110, 255, 0)  # 半透明のもやを消す
    if name == "right":
        a = a[:, ::-1]
    return Image.fromarray(a)


pipe = Hunyuan3DDiTFlowMatchingPipeline.from_pretrained("tencent/Hunyuan3D-2mv", subfolder="hunyuan3d-dit-v2-mv",
                                                        variant="fp16")
t = time.time()
mesh = pipe(image={v: load(v) for v in views}, num_inference_steps=50, octree_resolution=octree,
            num_chunks=20000, generator=torch.manual_seed(seed), output_type="trimesh")[0]
mesh = FloaterRemover()(mesh)
mesh = DegenerateFaceRemover()(mesh)
tag = "_".join(views) + f"_s{seed}"
mesh.export(f"{out}/mv_{tag}.glb")
print("MV_DONE", tag, len(mesh.faces), np.round(mesh.bounds, 3).tolist(), f"{time.time() - t:.0f}s", flush=True)
