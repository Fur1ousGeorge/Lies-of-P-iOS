#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"
python3 -B verify.py --check install
mkdir -p logs
xcrun devicectl device install app --device "$UDID" "$T/Payload/LiesofP.app" --timeout 180 2>&1 | tee logs/install.log
