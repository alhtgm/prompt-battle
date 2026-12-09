#!/bin/bash
# 武器のモデル（2回目）：リフターと、選び直したバンパー。run_weapons.sh と画像の生成が終わってから動かす
cd ~/hunyuan3d
while pgrep -f run_weapons.sh >/dev/null || pgrep -f run_wref3.sh >/dev/null; do sleep 10; done
P=out/weapon_pick; O=out/weapon_3d
cp out/weapon_ref2/lifter_s7.png $P/weapon_lifter.png
venv/bin/python shape3d.py $O $P/weapon_lifter.png
HY3D_TARGET_FACES=40000 venv/bin/python paint_hq.py $O/weapon_lifter_shape.glb $O/weapon_lifter_cut.png out/weapon_hq weapon_lifter 0
echo WEAPONS_B_DONE
