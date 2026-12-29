#!/bin/sh
# Local vocabulary evaluation. Converted clips are temporary.
set -eu
cd "$(dirname "$0")/.."
[ "$#" -gt 0 ] || { echo "Usage: sh Tools/vocab-try.sh CLIP ..."; exit 2; }
[ -f .local/test-vocab.json ] || { echo "Create .local/test-vocab.json first."; exit 1; }
umask 077
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
build() { swift build --product inkvoice-vocab --disable-sandbox --cache-path .build/cache "$@"; }
if build; then
    bin=$(build --show-bin-path)
else
    build --build-system native
    bin=$(build --build-system native --show-bin-path)
fi
stage=$(mktemp -d .local/.vocab.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
n=0
for file in "$@"; do
    n=$((n + 1))
    afconvert -f WAVE -d LEI16@16000 -c 1 "$file" "$stage/$n.wav" 2>/dev/null ||
        { echo "Cannot convert clip $n."; exit 1; }
    ref="${file%.*}.txt"
    if [ -f "$ref" ]; then cp "$ref" "$stage/$n.txt"; fi
done
"$bin/inkvoice-vocab" .local/models/ggml-parakeet-tdt-0.6b-v2-q8_0.bin .local/test-vocab.json "$stage"/*.wav
