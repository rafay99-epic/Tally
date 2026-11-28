#!/bin/zsh
# Builds the current branch as "Tally Dev" and runs it from build/. Stable Tally is never touched.
# Usage: ./dev.sh
set -euo pipefail
cd "$(dirname "$0")"

TALLY_CHANNEL=dev ./build.sh
osascript -e 'tell application id "com.syntaxlabtechnology.tally.dev" to quit' 2>/dev/null || true
open "build/Tally Dev.app"
echo "Launched Tally Dev, $(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
