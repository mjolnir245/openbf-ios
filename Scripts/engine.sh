#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
commit=144d32fb7f2d7eeb9bb1f7d3577ab4a80421574f
tree=b1c443816f57cfe753e8ce35a794865ca89f678c
dir=.build/OpenBF
mkdir -p .build
if [[ ! -d "$dir/.git" ]]; then
    git clone --no-checkout --depth 1 --branch v0.1.0 https://github.com/sprucey149/openbf.git "$dir"
    git -C "$dir" remote remove origin
fi
[[ $(git -C "$dir" rev-parse HEAD) == "$commit" ]] || {
    echo "Unexpected OpenBF revision. Check the release and move .build/OpenBF aside." >&2
    exit 1
}
if [[ ! -e "$dir/engine/Cargo.toml" ]]; then
    git -C "$dir" checkout --detach "$commit"
fi
if git -C "$dir" diff --quiet HEAD; then
    git -C "$dir" apply --index "$PWD/ios.patch"
fi
if [[ $(git -C "$dir" write-tree) != "$tree" ]] || ! git -C "$dir" diff --quiet ||
   ! git -C "$dir" apply --reverse --check "$PWD/ios.patch"; then
    echo "Unexpected engine changes. Save any edits and move .build/OpenBF aside before retrying." >&2
    exit 1
fi
