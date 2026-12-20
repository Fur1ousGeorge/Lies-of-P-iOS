#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"
python3 -B verify.py --check app
cd "$T"
work="$(mktemp -d "$T/package.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
# A newly created archive cannot carry forward stale files from a failed build.
unset ZIPOPT ZIP UNZIPOPT UNZIP
/usr/bin/zip -qrX -1 "$work/app.zip" Payload/LiesofP.app
/usr/bin/unzip -tq "$work/app.zip"
[[ ! -d LiesofP-Lab.ipa ]] || { echo "Output must not be a directory" >&2; exit 1; }
mv -f "$work/app.zip" LiesofP-Lab.ipa
