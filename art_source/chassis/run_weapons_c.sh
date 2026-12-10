#!/bin/bash
# 武器のモデル（3回目）：バンパー（装甲板だけを描かせた weapon_ref3 の s14）。run_weapons_b.sh が終わってから動かす
cd ~/hunyuan3d
while pgrep -f run_weapons_b.sh >/dev/null; do sleep 10; done
P=out/weapon_pick; O=out/weapon_3d
cp out/weapon_ref3/bumper_s14.png $P/weapon_bumper.png
venv/bin/python shape3d.py $O $P/weapon_bumper.png
HY3D_TARGET_FACES=40000 venv/bin/python paint_hq.py $O/weapon_bumper_shape.glb $O/weapon_bumper_cut.png out/weapon_hq weapon_bumper 0
echo WEAPONS_C_DONE
