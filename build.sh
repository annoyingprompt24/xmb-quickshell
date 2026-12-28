#!/bin/sh
# Builds the generated files: the native visualizer (xmb/xmb-viz) and, if Qt's qsb tool is around,
# the compiled wave shader (xmb/waves.frag.qsb, which is also committed so users never need qsb).
set -e
cd "$(dirname "$0")"
cc -O2 -Wall -static -o xmb/xmb-viz src/viz.c -lm
echo "built xmb/xmb-viz (static)"
qsb=$(command -v qsb || ls /usr/lib/qt6/bin/qsb /usr/lib64/qt6/bin/qsb 2>/dev/null | head -n 1 || true)
if [ -n "$qsb" ]; then
    "$qsb" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o shaders/waves.frag.qsb shaders/waves.frag
    cp shaders/waves.frag.qsb xmb/waves.frag.qsb
    echo "rebuilt waves.frag.qsb"
fi
