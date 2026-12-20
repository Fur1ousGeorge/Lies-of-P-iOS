#!/bin/bash
set -euo pipefail
base="$(cd "$(dirname "$0")" && pwd)"
sdk="$1"
target="$2"
out="$3"
xcrun -sdk "$sdk" clang++ -target "$target" -std=c++17 -fblocks -O2 -fvisibility=hidden -fno-exceptions -fno-rtti -isystem "$base/metal-cpp" -c "$base/Framing.cpp" -o "$out"
