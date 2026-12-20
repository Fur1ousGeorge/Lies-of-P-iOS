#!/bin/bash
# Stage a complete, private copy. A failed transfer never becomes the active tree.
set -euo pipefail
source "$(dirname "$0")/env.sh"
python3 -B verify.py --check source
if [[ -e "$T/assets" ]]; then
    python3 -B verify.py --check assets
    exit 0
fi
mkdir -p "$T"
work="$(mktemp -d "$T/prepare.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
content="$GAME/Contents/UE4/LiesofP/Content"
# macOS cp -c uses copy-on-write where available, otherwise a full copy.
cp -cR "$content" "$work/Content"
python3 -B retag.py "$content" "$work/Content"
python3 -B - "$work" <<'PY'
import sys
from pathlib import Path
from verify import BUILD, check_content, game_source
work = Path(sys.argv[1])
check_content(game_source(), work / 'Content', deep=True)
if (BUILD / 'assets').exists() or (BUILD / 'assets').is_symlink():
    sys.exit('Another preparation created build/assets. Leaving it untouched.')
work.rename(BUILD / 'assets')
PY
