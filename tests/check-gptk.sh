#!/bin/bash
# Standalone macOS GPU test. Run from any directory. No game or device launch.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p logs
work="$(mktemp -d "$PWD/logs/gptk-framing.XXXXXX")"
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work" CLANG_MODULE_CACHE_PATH="$work/modules"
# Compile the exact MSL in the Objective-C shim, without running its constructors.
python3 -B - "$work/portrait.metal" <<'PY'
import json, re, sys
from pathlib import Path
text = Path('src/shim/overrides/AppKit_Portrait.m').read_text()
literal = r'@"(?:[^"\\]|\\.)*"'
parts = re.findall(r'NSString\s*\*\s*source\s*=\s*((?:' + literal + r'\s*)+);', text)
sources = [''.join(json.loads(s[1:]) for s in re.findall(literal, part)) for part in parts]
shader, = (s for s in sources if 'kernel void portraitScene(' in s)
Path(sys.argv[1]).write_text(shader)
PY
target="$(uname -m)-apple-macos14.0"
bash src/shim/gptk4/compile.sh macosx "$target" "$work/Framing.o"
xcrun --sdk macosx clang -target "$target" -fobjc-arc -fblocks -O2 -Wall -Werror \
  -c tests/GPTKFraming.m -o "$work/test.o"
xcrun --sdk macosx clang++ -target "$target" "$work/test.o" "$work/Framing.o" \
  -framework Foundation -framework Metal -framework MetalFX -o "$work/test"
"$work/test" "$work/portrait.metal"
