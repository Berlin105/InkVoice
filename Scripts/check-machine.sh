#!/bin/sh
# Read-only report on whether this Mac can run InkVoice. Changes nothing, sends nothing.
#   sh Scripts/check-machine.sh            before installing
#   sh Scripts/check-machine.sh --live     while InkVoice runs: also samples memory and CPU for 30 s
cd "$(dirname "$0")/.." || exit 1
fails=0
ok()   { printf '  [ok]   %s\n' "$1"; }
warn() { printf '  [warn] %s\n' "$1"; }
bad()  { printf '  [FAIL] %s\n' "$1"; fails=$((fails + 1)); }

echo "InkVoice machine check  $(date '+%Y-%m-%d %H:%M')"
echo
echo "Machine"
model=$(sysctl -n hw.model 2>/dev/null)
chip=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
mem=$(( $(sysctl -n hw.memsize) / 1073741824 ))
cores=$(sysctl -n hw.ncpu)
echo "  model:  $model"
echo "  chip:   $chip ($cores cores)"
echo "  memory: ${mem} GB"
echo "  macOS:  $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
free=$(df -g / | awk 'NR==2 {print $4}')
echo "  free disk: ${free} GB"
echo "  battery: $(pmset -g batt | grep -o 'Battery Power\|AC Power' | head -1)"
echo "  low power mode: $(pmset -g | awk '/lowpowermode/ {print $2}')"
echo

echo "Requirements"
[ "$(uname -m)" = arm64 ] && ok "Apple silicon" || bad "Intel Mac: InkVoice needs Apple silicon"
version=$(sw_vers -productVersion)
[ "$(printf '%s\n27.3\n' "$version" | sort -V | head -1)" = "27.3" ] && ok "macOS 27.3 or newer" || bad "macOS 27.3 or newer is required"
[ "$mem" -ge 8 ] && ok "8 GB memory or more" || bad "less than 8 GB memory"
[ "$free" -ge 5 ] && ok "at least 5 GB free disk" || warn "less than 5 GB free disk"
xcrun --find swift >/dev/null 2>&1 && ok "command line tools ($(swift --version 2>&1 | head -1 | cut -c1-60))" \
    || warn "no command line tools: needed to build. Run xcode-select --install"
[ -x /opt/homebrew/bin/brew ] && ok "Homebrew" || warn "no Homebrew: needed to build"
/opt/homebrew/bin/brew list --versions whisper.cpp >/dev/null 2>&1 && ok "whisper.cpp installed" \
    || warn "whisper.cpp not installed (install.sh adds it)"
echo

echo "InkVoice"
app=/Applications/InkVoice.app
[ -d "$app" ] || app="$HOME/Applications/InkVoice.app"
if [ -d "$app" ]; then
    ok "installed at $app (version $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" 2>/dev/null), build $(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist" 2>/dev/null))"
    for file in ggml-parakeet-tdt-0.6b-v3-q8_0.bin ggml-silero-v6.2.0.bin; do
        [ -s "$app/Contents/Resources/models/$file" ] && ok "model $file" || bad "model $file missing"
    done
    codesign --verify "$app" >/dev/null 2>&1 && ok "signature valid" || warn "signature not valid: permissions may be asked again"
else
    warn "not installed"
fi
if pgrep -u "$(id -u)" -x InkVoice >/dev/null; then ok "running"; else warn "not running"; fi
log="$HOME/Library/Logs/InkVoice/debug.log"
if [ -f "$log" ]; then
    echo "  debug log present ($(wc -l < "$log" | tr -d ' ') lines). Paste insert times:"
    grep -c "pasteConfirmed" "$log" | sed 's/^/    pastes logged: /'
    awk '/ returnDuringSpeech| returnAfterInsertion| returnBeforeInsertion/ {start=$2}
        / returnPosted/ && start {n++; t+=$2-start; start=0}
        END {if(n) printf "    Return posted: %d times, average %.0f ms after the key\n", n, 1000*t/n}' "$log"
fi
echo

if [ "$1" = "--live" ]; then
    echo "Live sample (30 s). Dictate normally meanwhile."
    pid=$(pgrep -u "$(id -u)" -x InkVoice | head -1)
    if [ -z "$pid" ]; then
        bad "InkVoice is not running"
    else
        peak=0; cpu=0; n=0
        for _ in $(seq 1 30); do
            rss=$(( $(LC_ALL=C ps -o rss= -p "$pid" 2>/dev/null | tr -d ' ' | grep -E '^[0-9]+$' || echo 0) / 1024 ))
            c=$(LC_ALL=C ps -o %cpu= -p "$pid" 2>/dev/null | tr -d ' ' | tr ',' '.')
            [ "$rss" -gt "$peak" ] && peak=$rss
            cpu=$(echo "$cpu + ${c:-0}" | LC_ALL=C bc); n=$((n + 1))
            sleep 1
        done
        echo "  peak memory: ${peak} MB   average CPU: $(echo "scale=0; $cpu / $n" | bc)%"
        echo "  thermal: $(pmset -g therm | grep -i 'CPU_Speed_Limit' || echo 'no throttling reported')"
        echo "  memory pressure: $(memory_pressure 2>/dev/null | grep 'System-wide memory free percentage' || echo n/a)"
    fi
    echo
fi

if [ "$fails" -eq 0 ]; then echo "Result: ready (no failures)"; else echo "Result: $fails failure(s)"; fi
exit "$fails"
