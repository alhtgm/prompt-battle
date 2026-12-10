#!/bin/bash
cd ~/hunyuan3d
P=out/chassis_pick3; O=out/chassis_3d3
venv/bin/python shape3d.py $O $P/body_brick.png $P/body_disc.png $P/body_wedge.png $P/body_dome.png $P/loco_wheel.png $P/loco_track.png $P/loco_hover.png
for spec in body_brick:0.33 body_disc:0.02 body_wedge:0.2 body_dome:0.3 loco_wheel:0 loco_track:0.02 loco_hover:0.02; do
  n=${spec%%:*}; c=${spec##*:}
  HY3D_TARGET_FACES=40000 venv/bin/python paint_hq.py $O/${n}_shape.glb $O/${n}_cut.png out/chassis_hq3 $n $c
done
echo CHASSIS_ALL_DONE
