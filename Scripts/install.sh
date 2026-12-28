#!/bin/sh
# Install or update InkVoice on this machine. Safe to run again.
set -eu
cd "$(dirname "$0")/.."
step() { printf '\n==> %s\n' "$1"; }
stop() { echo "$1" >&2; exit 1; }

[ "$(uname -m)" = arm64 ] || stop "InkVoice needs an Apple Silicon machine."
[ "$(id -u)" -ne 0 ] || stop "Run this without sudo."
[ "$(printf '%s\n27.3\n' "$(sw_vers -productVersion)" | sort -V | head -1)" = 27.3 ] ||
    stop "InkVoice needs macOS 27.3 or newer."
xcrun --find swift >/dev/null 2>&1 ||
    stop "Install Apple's command line tools with: xcode-select --install. Then run this again."
[ -x /opt/homebrew/bin/brew ] || stop "Install Homebrew from https://brew.sh. Then run this again."

if [ ! -e .local/signing-identity ] && [ ! -L .local/signing-identity ]; then
    echo "Using ad hoc signing. Changed builds may need fresh permissions."
fi
xcrun --find python3 >/dev/null 2>&1 || stop "Install Python 3."
step "Speech runtime"
if /opt/homebrew/bin/brew list --versions whisper.cpp; then :; else
    /opt/homebrew/bin/brew install whisper.cpp
fi

step "Building InkVoice (about a minute)"
mkdir -p .local
if ! sh Scripts/package.sh > .local/install.log 2>&1; then
    tail -20 .local/install.log >&2
    stop "The build failed. Details are in .local/install.log."
fi
tail -1 .local/install.log

step "Starting InkVoice"
app=/Applications/InkVoice.app
[ -d "$app" ] || app="$HOME/Applications/InkVoice.app"
open "$app"
echo "Use the InkVoice menu for Permissions and Open at login."
echo "If you can't see the quill in the menu bar, click « to show hidden items."
