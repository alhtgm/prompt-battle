#!/bin/bash
# 武器のモデル：選んだ参照画像から形 → 色塗り（40k 面・2048 の画像）
cd ~/hunyuan3d
P=out/weapon_pick; O=out/weapon_3d
mkdir -p $P
cp out/weapon_ref/drill_s3.png $P/weapon_drill.png
cp out/weapon_ref/saw_s1.png $P/weapon_saw.png
cp out/weapon_ref/spike_s2.png $P/weapon_spike.png
cp out/weapon_ref/mg_s2.png $P/weapon_mg.png
cp out/weapon_ref/flamethrower_s3.png $P/weapon_flamethrower.png
cp out/weapon_ref/rocket_s2.png $P/weapon_rocket.png
venv/bin/python shape3d.py $O $P/weapon_drill.png $P/weapon_saw.png $P/weapon_spike.png $P/weapon_mg.png $P/weapon_flamethrower.png $P/weapon_rocket.png
for n in weapon_drill weapon_saw weapon_spike weapon_mg weapon_flamethrower weapon_rocket; do
  HY3D_TARGET_FACES=40000 venv/bin/python paint_hq.py $O/${n}_shape.glb $O/${n}_cut.png out/weapon_hq $n 0
done
echo WEAPONS_A_DONE
