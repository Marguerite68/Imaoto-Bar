#!/usr/bin/env bash
# Run the Release build with existing player/settings state. No playback commands.
set -euo pipefail
cd "$(dirname "$0")/../.."
seconds="${1:-60}"
[[ "$seconds" =~ ^[1-9][0-9]*$ ]] || exit 2
if ! ps -axo comm >/dev/null || pgrep -x ImaotoBar >/dev/null; then
    echo "Need process access and no running ImaotoBar" >&2
    exit 1
fi
IMAOTOBAR_NOTCH_METRICS=1 build/release/ImaotoBar.app/Contents/MacOS/ImaotoBar &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
echo "elapsed(s) CPU-time RSS(KiB) CPU(%)"
start=$SECONDS
while true; do
    elapsed=$((SECONDS - start))
    printf '%d ' "$elapsed"
    ps -p "$pid" -o time=,rss=,%cpu=
    if ((elapsed >= seconds)); then break; fi
    sleep 2
done
