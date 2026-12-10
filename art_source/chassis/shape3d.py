"""Image -> untextured shape GLB only (Hunyuan3D-2.1). Usage: python shape3d.py out_dir img1.png [...]
Output: out_dir/<name>_shape.glb and out_dir/<name>_cut.png (background removed), for paint_hq.py.
"""
import os
import sys
import time

REPO = os.path.expanduser('~/hunyuan3d/repo')
out_dir = os.path.abspath(os.path.expanduser(sys.argv[1]))
images = [os.path.abspath(os.path.expanduser(p)) for p in sys.argv[2:]]
os.chdir(REPO)
sys.path.insert(0, REPO)
sys.path.insert(0, './hy3dshape')
sys.path.insert(0, './hy3dpaint')
from torchvision_fix import apply_fix  # noqa: E402

apply_fix()
from PIL import Image  # noqa: E402
from hy3dshape.rembg import BackgroundRemover  # noqa: E402
from hy3dshape.pipelines import Hunyuan3DDiTFlowMatchingPipeline  # noqa: E402

os.makedirs(out_dir, exist_ok=True)
shape = Hunyuan3DDiTFlowMatchingPipeline.from_pretrained('tencent/Hunyuan3D-2.1')
rembg = BackgroundRemover()
for p in images:
    name = os.path.splitext(os.path.basename(p))[0]
    t = time.time()
    img = rembg(Image.open(p).convert('RGB'))
    cut = os.path.join(out_dir, f'{name}_cut.png')
    img.save(cut)
    mesh = shape(image=img)[0]
    mesh.export(os.path.join(out_dir, f'{name}_shape.glb'))
    print(f'SHAPE {name} faces={len(mesh.faces)} {time.time() - t:.0f}s', flush=True)
print('SHAPE_ALL_DONE', flush=True)
