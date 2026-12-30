#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
case "$*" in
    ""|--dmg|--change-identity|--check|--check-signing) ;;
    *) echo "Usage: sh Scripts/package.sh [--dmg | --check | --check-signing | --change-identity]" >&2; exit 2 ;;
esac

identity=-
if [ "$*" != --dmg ] && { [ -e .local/signing-identity ] || [ -L .local/signing-identity ]; }; then
    identity=$(cat .local/signing-identity)
    case "$identity" in
        *[!0-9A-Fa-f]*) identity="" ;;
    esac
    if [ "${#identity}" -ne 40 ]; then
        echo "Expected one 40-digit certificate fingerprint in .local/signing-identity." >&2
        exit 1
    fi
fi

requirement_for() {
    /usr/bin/codesign -dr - "$1" 2>&1 | sed -nE 's/^(# )?designated => //p'
}

export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
# Some Command Line Tools installs can't start the default build engine.
build() { swift build -c release --product InkVoice --disable-sandbox --cache-path .build/cache "$@"; }
if [ "$*" = --dmg ]; then
    if [ -n "${UPDATE_SDK:-}" ]; then
        build --build-system native -Xswiftc -DINKVOICE_UPDATES -Xswiftc "-F$UPDATE_SDK" -Xlinker "-F$UPDATE_SDK"
    else
        build --build-system native
    fi
    binary=$(build --build-system native --show-bin-path)/InkVoice
elif build; then
    binary=$(build --show-bin-path)/InkVoice
else
    build --build-system native
    binary=$(build --build-system native --show-bin-path)/InkVoice
fi
mkdir -p .local
stage=$(mktemp -d .local/.package.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/InkVoice.app"
folder=/Applications
if [ ! -e "$folder/InkVoice.app" ] && { [ -e "$HOME/Applications/InkVoice.app" ] || [ ! -w "$folder" ]; }; then
    folder="$HOME/Applications"
fi
installed="$folder/InkVoice.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$binary" "$app/Contents/MacOS/InkVoice"
if [ "$*" = --dmg ]; then
    strip -S -x "$app/Contents/MacOS/InkVoice"
fi
cp Resources/Info.plist "$app/Contents/Info.plist"
swift Scripts/render-icons.swift "$stage"
# Encode the rendered PNG representations directly on headless builders.
python3 -I - "$stage/InkVoice.iconset" "$app/Contents/Resources/InkVoice.icns" <<'PYICON'
from pathlib import Path
from struct import pack
import sys

def chunk(tag, data):
    return tag + pack(">I", 8 + len(data)) + data

# macOS draws PNG data in icp4 and icp5 as noise in app icons, so small sizes use the @2x entries.
icons = []
for scale, sizes, tags in [("", [128, 256, 512], b"ic07 ic08 ic09"),
                           ("@2x", [16, 32, 128, 256, 512], b"ic11 ic12 ic13 ic14 ic10")]:
    for size, tag in zip(sizes, tags.split()):
        png = Path(sys.argv[1], f"icon_{size}x{size}{scale}.png").read_bytes()
        icons.append(chunk(tag, png))
Path(sys.argv[2]).write_bytes(chunk(b"icns", b"".join(icons)))
PYICON
cp "$stage/InkVoiceTemplate.png" "$stage/InkVoiceTemplate@2x.png" "$app/Contents/Resources/"

# Carry the speech libraries so Homebrew upgrades can't break the installed app.
brew=/opt/homebrew/opt
frameworks="$app/Contents/Frameworks"
cp -L "$brew/whisper.cpp/lib/libwhisper.1.dylib" "$brew/whisper.cpp/lib/libparakeet.1.dylib" \
    "$brew/ggml/lib/libggml.1.dylib" "$brew/ggml/lib/libggml-base.1.dylib" \
    "$brew/libomp/lib/libomp.dylib" "$brew"/ggml/libexec/libggml-*.so "$frameworks/"
chmod u+w "$frameworks"/*
/usr/bin/install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/InkVoice"
for file in "$app/Contents/MacOS/InkVoice" "$frameworks"/*; do
    /usr/bin/otool -L "$file" | awk '$1 ~ "^/opt/homebrew/" { print $1 }' | while read -r library; do
        /usr/bin/install_name_tool -change "$library" "@rpath/$(basename "$library")" "$file" 2>/dev/null
    done
done
for file in "$frameworks"/*; do
    case "$file" in *.dylib) /usr/bin/install_name_tool -id "@rpath/$(basename "$file")" "$file" 2>/dev/null ;; esac
    if /usr/bin/otool -L "$file" | grep -q '^[[:space:]]*/opt/homebrew/'; then
        echo "Could not make $(basename "$file") self-contained." >&2; exit 1
    fi
    /usr/bin/codesign --force --sign "$identity" "$file" 2>/dev/null
done
for file in "$app/Contents/MacOS/InkVoice" "$frameworks"/*; do
    if /usr/bin/otool -L "$file" | grep -q '^[[:space:]]*/opt/homebrew/'; then
        echo "External speech dependency in $file" >&2; exit 1
    fi
    /usr/bin/otool -L "$file" | awk '$1 ~ "^@rpath/" { sub("^@rpath/", "", $1); print $1 }' | while read -r name; do
        if [ -n "${UPDATE_SDK:-}" ] && [ "$name" = "Sparkle.framework/Versions/B/Sparkle" ]; then continue; fi
        [ -e "$frameworks/$name" ] || { echo "Missing bundled library: $name (needed by $(basename "$file"))" >&2; exit 1; }
    done || exit 1
done
for formula in whisper.cpp ggml libomp; do
    for license in "$brew/$formula"/LICENSE*; do
        [ ! -e "$license" ] || cp -L "$license" "$app/Contents/Resources/LICENSE-$formula.txt"
    done
done
cp LICENSE NOTICE.md "$app/Contents/Resources/"
cmp LICENSE "$app/Contents/Resources/LICENSE"
minimum=27.3
/usr/bin/plutil -replace LSMinimumSystemVersion -string "$minimum" "$app/Contents/Info.plist"
# The build number is the time of the newest source change, so an unchanged tree packages to an identical app
# and re-running the installer keeps the installed copy and its permissions.
newest=$(find Sources Resources Scripts Package.swift LICENSE NOTICE.md -type f -exec stat -f %m {} + | sort -n | tail -1)
/usr/bin/plutil -replace CFBundleVersion -string "$(date -r "$newest" +%Y%m%d.%H%M)" "$app/Contents/Info.plist"

if [ "$*" = --dmg ] && [ -n "${UPDATE_SDK:-}" ]; then
    plist="$app/Contents/Info.plist"
    cp -R "$UPDATE_SDK/Sparkle.framework" "$frameworks/"
    cp "$UPDATE_SDK/LICENSE" "$app/Contents/Resources/LICENSE-Sparkle.txt"
    plutil -insert SUFeedURL -string "$UPDATE_SITE/releases/latest/download/appcast.xml" "$plist"
    plutil -insert SUPublicEDKey -string "$UPDATE_KEY" "$plist"
    for key in SUVerifyUpdateBeforeExtraction SURequireSignedFeed SURequireFeedBundleIdentifier SUAllowsAutomaticUpdates; do
        plutil -insert "$key" -bool YES "$plist"
    done
    for key in SUEnableSystemProfiling SUEnableJavaScript SUAllowsPackageUpdates SUAutomaticallyUpdate SUEnableAutomaticChecks; do
        plutil -insert "$key" -bool NO "$plist"
    done
    plutil -extract CFBundleVersion raw "$plist" > "$UPDATE_OUTPUT/../build"
    otool -L "$app/Contents/MacOS/InkVoice" | grep -q '@rpath/Sparkle.framework/'
fi
python3 -I Scripts/models.py parakeet vad
mkdir "$app/Contents/Resources/models"
for name in ggml-parakeet-tdt-0.6b-v2-q8_0.bin ggml-silero-v6.2.0.bin; do
    cp -c ".local/models/$name" "$app/Contents/Resources/models/" 2>/dev/null ||
        cp ".local/models/$name" "$app/Contents/Resources/models/"
done
/usr/bin/codesign --force --sign "$identity" "$app"
/usr/bin/codesign --verify --strict --deep "$app"

if [ "$*" = --dmg ]; then
    for formula in whisper.cpp ggml libomp; do
        test -s "$app/Contents/Resources/LICENSE-$formula.txt"
    done
    for backend in metal cpu-apple_m1 blas; do
        test -s "$frameworks/libggml-$backend.so"
    done
    version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
    name="InkVoice-$version-AppleSilicon.dmg"
    mkdir "$stage/disk"
    mv "$app" "$stage/disk/"
    ln -s /Applications "$stage/disk/Applications"
    cp Scripts/Install.txt "$stage/disk/Install.txt"
    # Hybrid images can add Finder metadata that invalidates strict signature checks.
    hdiutil create -srcfolder "$stage/disk" -volname InkVoice -fs HFS+ -format UDZO -nospotlight "$stage/$name"
    hdiutil verify "$stage/$name"
    # Check the app as recipients will see it before signing the update.
    (
        mountpoint="$PWD/$stage/mounted"
        mkdir "$mountpoint"
        hdiutil attach "$stage/$name" -readonly -nobrowse -mountpoint "$mountpoint"
        trap 'hdiutil detach "$mountpoint" >/dev/null || exit 1' EXIT
        /usr/bin/codesign --verify --strict --deep "$mountpoint/InkVoice.app"
        diff -qr "$stage/disk/InkVoice.app" "$mountpoint/InkVoice.app"
    )
    (cd "$stage" && shasum -a 256 "$name" > "$name.sha256")
    output=${UPDATE_OUTPUT:-.local/releases}
    mkdir -p "$output"
    mv "$stage/$name" "$stage/$name.sha256" "$output/"
    echo "Created $output/$name"
    exit 0
fi

# Compare two versions in staging, even on a machine with no installed copy.
# Changing the embedded build number changes an ad hoc signature.
if [ "$*" = --check-signing ]; then
    requirement=$(requirement_for "$app")
    [ -n "$requirement" ] || { echo "No signing requirement found." >&2; exit 1; }
    plist="$app/Contents/Info.plist"
    version=$(/usr/bin/plutil -extract CFBundleVersion raw "$plist")
    /usr/bin/plutil -replace CFBundleVersion -string "$version.1" "$plist"
    /usr/bin/codesign --force --sign "$identity" "$app"
    /usr/bin/codesign --verify --strict "$app"
    if [ "$identity" = - ]; then
        echo "This machine is using ad hoc signing. Configure .local/signing-identity for repeat builds." >&2
    fi
    if ! /usr/bin/codesign --verify -R="$requirement" "$app" 2>/dev/null; then
        echo "The second test build does not match the first signing identity. Nothing installed." >&2
        exit 1
    fi
    echo "Both test builds match the signing requirement. Live permissions still need testing."
    exit 0
fi

# On the first migration, the development copy is the signing baseline.
baseline="$installed"
[ -e "$baseline" ] || baseline=.local/InkVoice.app
identity_changed=false
if [ -e "$baseline" ]; then
    codesign --verify --strict --deep "$baseline"
    requirement=$(requirement_for "$baseline")
    [ -n "$requirement" ] || { echo "Missing signing requirement" >&2; exit 1; }
    if ! codesign --verify -R="$requirement" "$app" 2>/dev/null; then
        identity_changed=true
        [ "$*" = --change-identity ] || { echo "Signing identity changed. Keeping the current app." >&2; exit 1; }
    fi
fi
if [ "$*" = --check ]; then
    echo "Verified release without installing."
    exit 0
fi
mkdir -p "$folder"
if [ -e "$installed" ]; then
    # Compare signed code directories, ignoring certificate signing timestamps.
    code_directory_hash() { codesign -dv --verbose=4 "$1" 2>&1 | sed -n 's/^CDHash=//p'; }
    candidate=$(code_directory_hash "$app")
    if [ -n "$candidate" ] && [ "$(code_directory_hash "$installed")" = "$candidate" ]; then
        echo "Unchanged release. Keeping $installed"
        exit 0
    fi
fi
# Quit only after a fully verified replacement exists.
if pgrep -u "$(id -u)" -x InkVoice >/dev/null; then
    "$app/Contents/MacOS/InkVoice" --quit
    tries=0
    while pgrep -u "$(id -u)" -x InkVoice >/dev/null; do
        tries=$((tries+1))
        [ "$tries" -lt 60 ] || { echo "Quit InkVoice after saving pending text." >&2; exit 1; }
        sleep 1
    done
fi
backup="$folder/.InkVoice-backup"
[ ! -e "$backup" ] || { echo "Check the previous backup before installing." >&2; exit 1; }
if [ -e "$installed" ]; then mv "$installed" "$backup"; fi
if ! mv "$app" "$installed"; then
    if [ -e "$backup" ]; then mv "$backup" "$installed"; fi
    exit 1
fi
if [ -e "$backup" ]; then mv "$backup" "$stage/previous"; fi
if [ "$identity_changed" = true ]; then
    echo "The signing identity changed. Review access in InkVoice → Permissions…"
fi
echo "Installed $installed"
