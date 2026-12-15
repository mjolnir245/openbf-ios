#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
data=".build/source.pak"
if [[ ! -r "$data" ]] || [[ "$(tail -c 32 "$data" | head -c 8)" != OPENBFPK ]]; then
    echo "error: Missing or invalid local game archive at $data" >&2
    exit 1
fi
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
python3 Scripts/pack-music.py
dest=".build/Branding/AppIcon.icon"
mkdir -p "$dest/Assets"
for pair in "Badge.svg Assets/Badge.svg" "AppIcon.json icon.json"; do
    if ! cmp -s "Scripts/${pair% *}" "$dest/${pair#* }"; then
        cp "Scripts/${pair% *}" "$dest/${pair#* }"
    fi
done

licenses=.build/Mobile/THIRD_PARTY_LICENSES.txt
base="Scripts/THIRD_PARTY_LICENSES.txt"
if [[ ! -s "$licenses" || "$base" -nt "$licenses" || Scripts/Opus-Licenses.txt -nt "$licenses" ]]; then
    cat "$base" Scripts/Opus-Licenses.txt > "$licenses"
fi
