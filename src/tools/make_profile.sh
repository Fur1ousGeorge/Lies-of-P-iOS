#!/bin/bash
# Explicit opt-in only. Xcode may register this device and App ID with Apple.
# Export BID, TEAM and the hardware UDID, then run bash src/tools/make_profile.sh.
set -euo pipefail
source "$(dirname "$0")/../../env.sh"
[[ $# == 0 ]] || { echo 'Set BID, TEAM and UDID in the environment, not as arguments.' >&2; exit 2; }
python3 -B verify.py --check provision
command -v xcodegen >/dev/null || { echo 'Install XcodeGen before requesting a profile.' >&2; exit 1; }
mkdir -p "$T/profiles" logs
profile="$T/profiles/$BID.mobileprovision"
[[ ! -d "$profile" ]] || { echo "Profile path is a directory." >&2; exit 1; }
# Always generate into a fresh project, never reuse a stale embedded profile.
work="$(mktemp -d "${TMPDIR:-/tmp}/lop-profile.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir "$work/Src"
printf '@main struct App { static func main() {} }\n' > "$work/Src/App.swift"
cat > "$work/project.yml" <<YML
name: ProfileGen
targets:
  App:
    type: application
    platform: iOS
    deploymentTarget: "17.0"
    sources: [Src]
    settings:
      PRODUCT_BUNDLE_IDENTIFIER: "$BID"
      DEVELOPMENT_TEAM: "$TEAM"
      CODE_SIGN_STYLE: Automatic
      GENERATE_INFOPLIST_FILE: YES
    entitlements:
      path: Src/app.entitlements
      properties:
        ${CAPS[0]}: true
        ${CAPS[1]}: true
YML
echo "Requesting a development profile for $BID. Xcode may register the App ID and device."
(
    cd "$work"
    xcodegen -q
    xcodebuild -project ProfileGen.xcodeproj -scheme App -configuration Debug -destination "id=$UDID" \
        -derivedDataPath dd -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
) > logs/profile.log 2>&1 || { echo 'Profile generation failed. See logs/profile.log.' >&2; exit 1; }
candidate="$work/dd/Build/Products/Debug-iphoneos/App.app/embedded.mobileprovision"
python3 -B verify.py --check identity --profile "$candidate" >/dev/null
python3 -B - "$candidate" "$profile" <<'PY'
import os, sys, tempfile
from pathlib import Path
src, dest = map(Path, sys.argv[1:])
with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as f:
    f.write(src.read_bytes())
os.replace(f.name, dest)
PY
echo "Development profile saved to $profile"
