#!/bin/sh
# Checks every exercise animation frame by frame (see Tools/figure/check/main.swift). About a minute, most of it compiling.
set -e
cd "$(dirname "$0")/../.."
OUT="${FIGURE_CHECK_OUT:-build/figure-check}"
mkdir -p "$OUT"
swiftc -O -wmo Figure/*.swift Tools/figure/check/main.swift -o "$OUT/check"
"$OUT/check" Figure/FigureBody.bin Tools/figure/check/sketches.json "$@"
