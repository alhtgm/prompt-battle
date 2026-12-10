#!/bin/bash
cd ~/hunyuan3d
P=out/chassis_pick; O=out/chassis_3d
while ! grep -q SHAPE_ALL_DONE out/chassis_shape1.log; do sleep 10; done
venv/bin/python shape3d.py $O $P/body_brick.png $P/body_wedge.png $P/body_dome.png $P/loco_track.png
for spec in body_disc:0.02 loco_wheel:0 loco_hover:0.02 body_brick:0.3 body_wedge:0.02 body_dome:0.02 loco_track:0.02; do
  n=${spec%%:*}; c=${spec##*:}
  HY3D_TARGET_FACES=40000 venv/bin/python paint_hq.py $O/${n}_shape.glb $O/${n}_cut.png out/chassis_hq $n $c
done
echo CHASSIS_ALL_DONE
