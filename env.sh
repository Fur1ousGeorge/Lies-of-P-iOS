# Common paths. No implicit provisioning or device discovery.
umask 077
unset CDPATH
PROJ="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$PROJ"
export PROJ T="$PROJ/build" PYTHONDONTWRITEBYTECODE=1
CAPS=(com.apple.developer.kernel.increased-memory-limit com.apple.developer.kernel.extended-virtual-addressing)
require_signing() {
    IDENTITY="$(python3 -B verify.py --check identity)" || return 1
    export IDENTITY PROFILE="$T/profiles/$BID.mobileprovision"
}
