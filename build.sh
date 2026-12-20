#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"
python3 -B verify.py --check source
require_signing
mkdir -p "$T/Payload" logs
app="$T/Payload/LiesofP.app"
python3 -B -u src/tools/convert_app.py "$GAME" "$app" "$BID" --profile "$PROFILE" \
 --entitlement "${CAPS[0]}" --entitlement "${CAPS[1]}" --no-controller-replay --exclude UE4/LiesofP/Content \
 --redirect '/LiesofP/Content=Documents/Content' --redirect '/LiesofP/Saved=Documents/Saved' \
 2>&1 | tee logs/build.log
codesign --verify --strict --deep "$app"
./icon.sh
python3 -B verify.py --check app
