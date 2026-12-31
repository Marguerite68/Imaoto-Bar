#!/usr/bin/env bash
# Run after building release, with both players and ImaotoBar closed.
set -euo pipefail
cd "$(dirname "$0")/../.."
if ! ps -axo comm > /dev/null || pgrep -x 'Music|Spotify|ImaotoBar' >/dev/null; then
    echo "Need process access and no running Music, Spotify or ImaotoBar" >&2
    exit 1
fi
build/release/ImaotoBar.app/Contents/MacOS/ImaotoBar &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 3
for i in {0..10}; do
    ps -p "$pid" -o time=,rss=,%cpu=
    if [[ "$i" != 10 ]]; then sleep 1; fi
done
