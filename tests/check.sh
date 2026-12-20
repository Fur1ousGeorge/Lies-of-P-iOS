#!/bin/bash
# Run local checks on synthetic data. Does not boot iOS or access a phone.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
[[ ! -L logs ]] || exit 1
mkdir -p logs
work=$(mktemp -d "$PWD/logs/tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work" CLANG_MODULE_CACHE_PATH="$work/cache"
for name in FolderGrantTests CloudTests LOPPresetTests; do
    xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -framework Foundation "tests/$name.m" -o "$work/$name"
done
"$work/FolderGrantTests"
"$work/CloudTests"
printf '[/Script/ProjectP.LGameUserSettings]\nFirstBrightnessSetting=True\n[Misc]\nLastOpened=LiesofP\n' > "$work/test.ini"
"$work/LOPPresetTests" "$work" "$work/test.ini"
xcrun --sdk macosx clang -Wall -Werror tests/TouchLayout.c -o "$work/touch"
"$work/touch"
python3 -B lop-mac-sync-test.py
