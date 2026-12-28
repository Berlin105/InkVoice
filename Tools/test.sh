#!/bin/sh
# Run the Swift tests. Falls back to the native build engine on machines whose
# Command Line Tools can't start the default one.
set -eu
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
if swift build --disable-sandbox --cache-path .build/cache; then
    exec swift test --disable-sandbox --cache-path .build/cache
fi
tools=$(xcode-select -p)/Library/Developer
exec swift test --build-system native --disable-sandbox --cache-path .build/cache \
    -Xswiftc -F -Xswiftc "$tools/Frameworks" -Xlinker -F -Xlinker "$tools/Frameworks" \
    -Xlinker -rpath -Xlinker "$tools/Frameworks" -Xlinker -rpath -Xlinker "$tools/usr/lib"
