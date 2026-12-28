#!/bin/sh
# Build the app, signed update feed and disk image without installing anything.
set -eu
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
case "${1-}" in
    --rehearse|--release) ;;
    *) echo "Use --rehearse for a disposable test or --release with a Keychain key." >&2; exit 2 ;;
esac
mkdir -p .local
stage=$(mktemp -d .local/.release.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
archive=.local/Sparkle-2.11.1.tar.xz
if [ ! -f "$archive" ]; then
    curl -fsSL --proto '=https' --proto-redir '=https' -o "$stage/download" \
      https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-2.11.1.tar.xz
    mv "$stage/download" "$archive"
fi
echo "d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  $archive" | shasum -a 256 -c -
mkdir "$stage/sdk"
tar -xf "$archive" -C "$stage/sdk" Sparkle.framework LICENSE bin/sign_update bin/generate_keys
export UPDATE_SDK="$PWD/$stage/sdk"
codesign --verify --deep --strict "$UPDATE_SDK/Sparkle.framework"
account=Berlin105-InkVoice
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
if [ "$1" = --rehearse ]; then
    destination=.local/rehearsal
    UPDATE_SITE=https://example.invalid/InkVoice
    umask 077
    swift -e 'import Foundation; import CryptoKit
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print(key.publicKey.rawRepresentation.base64EncodedString())' "$stage/test-key" > "$stage/public"
    umask 022
    UPDATE_KEY=$(cat "$stage/public")
    sign() { "$UPDATE_SDK/bin/sign_update" --ed-key-file "$stage/test-key" "$@"; }
else
    destination=.local/releases/v$version
    owner=Berlin105
    UPDATE_SITE="https://github.com/$owner/InkVoice"
    UPDATE_KEY=$("$UPDATE_SDK/bin/generate_keys" --account "$account" -p)
    test -n "$UPDATE_KEY" && test "$UPDATE_KEY" = "$(cat .local/update-public-key)" || {
        echo "Confirm the release public key before building." >&2; exit 1;
    }
    sign() { "$UPDATE_SDK/bin/sign_update" --account "$account" "$@"; }
fi
export UPDATE_SITE UPDATE_KEY
export UPDATE_OUTPUT="$PWD/$stage/files"
mkdir "$UPDATE_OUTPUT"
sh Scripts/package.sh --dmg
name="InkVoice-$version-AppleSilicon.dmg"
image="$UPDATE_OUTPUT/$name"
signature=$(sign -p "$image")
sign --verify "$image" "$signature"
feed="$UPDATE_OUTPUT/appcast.xml"
build=$(cat "$stage/build")
cat > "$feed" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel>
<title>InkVoice</title>
<sparkle:bundleIdentifier>local.inkvoice.prototype</sparkle:bundleIdentifier>
<item>
<title>InkVoice $version</title>
<sparkle:version>$build</sparkle:version>
<sparkle:shortVersionString>$version</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>27.3</sparkle:minimumSystemVersion>
<enclosure url="$UPDATE_SITE/releases/download/v$version/$name" length="$(stat -f %z "$image")" type="application/octet-stream" sparkle:edSignature="$signature"/>
</item>
</channel>
</rss>
XML
sign "$feed"
sign --verify "$feed"
mkdir -p "$destination"
for f in "$image" "$image.sha256" "$feed"; do
    mv "$f" "$destination/"
done
echo "Verified $destination"
