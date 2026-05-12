#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
    echo "==> Installing xcodegen via Homebrew"
    if ! command -v brew >/dev/null 2>&1; then
        echo "Homebrew is required. Install from https://brew.sh first."
        exit 1
    fi
    brew install xcodegen
fi

echo "==> Generating Xcode project"
xcodegen generate

echo
echo "✅ Done. Opening Trackphone.xcodeproj"
echo
echo "Next steps:"
echo "  1. In Xcode, choose your Personal Team for code signing on both targets"
echo "     (Targets → Signing & Capabilities)."
echo "  2. Build & Run TrackphoneMac (Cmd+R on the macOS scheme)."
echo "     Grant Accessibility permission when prompted."
echo "  3. Connect your iPhone via USB or enable wireless debugging."
echo "  4. Switch scheme to TrackphoneIOS → choose your iPhone → Run."
echo "  5. iPhone discovers your Mac via Bonjour. Tap it. Swipe away."
echo

open Trackphone.xcodeproj
