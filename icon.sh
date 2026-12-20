#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"
python3 -B verify.py --check source
require_signing
base="$T/Payload"
app="$base/LiesofP.app"
codesign --verify --strict --deep "$app"
work="$(mktemp -d "$T/icon.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
catalog="$work/Images.xcassets"
mkdir -p "$catalog/AppIcon.appiconset"
iconutil -c iconset "$GAME/Contents/Resources/LOP.icns" -o "$work/LOP.iconset"
cp "$work/LOP.iconset/icon_512x512@2x.png" "$catalog/AppIcon.appiconset/AppIcon.png"
echo '{"info":{"author":"xcode","version":1}}' > "$catalog/Contents.json"
echo '{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$catalog/AppIcon.appiconset/Contents.json"
xcrun --sdk iphoneos actool "$catalog" --compile "$app" --app-icon AppIcon --platform iphoneos --target-device iphone --target-device ipad --minimum-deployment-target 17.0 --output-partial-info-plist "$work/icons.plist" --warnings --errors
python3 - "$app/Info.plist" "$work/icons.plist" <<'PY'
import plistlib,sys
from pathlib import Path
p=Path(sys.argv[1])
d=plistlib.loads(p.read_bytes())
i=plistlib.loads(Path(sys.argv[2]).read_bytes())
if i['CFBundleIcons']['CFBundlePrimaryIcon']['CFBundleIconName'] != 'AppIcon': sys.exit('Invalid icon catalog')
d.update(i)
p.write_bytes(plistlib.dumps(d))
PY
codesign -f -s "$IDENTITY" --entitlements "$base/entitlements.plist" "$app"
codesign --verify --deep --strict "$app"
