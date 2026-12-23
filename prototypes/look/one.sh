#!/bin/bash
S=$WORK; cd $S; mkdir -p out/$1; export HOME=$S/home
timeout -s KILL 100 xvfb-run -a -s "-screen 0 1600x1000x24" godot --path g --resolution 1600x1000 --rendering-driver opengl3 --audio-driver Dummy -s res://tools/look.gd -- --out=$S/out/$1 --look=$1 --days=5 > log$1 2>&1
echo "== $1"; grep -v "V-Sync\|vsync\|^$\|OpenGL\|Godot Eng" log$1 | head -14
