#!/bin/bash
# Renders docs/demo.gif, docs/screenshot.png and docs/social-preview.png from scripts/make-demo.swift
# (only needed when the switcher's look changes).
set -euo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# The demo draws the app's real list rows, so it is compiled together with the files they need.
swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14" \
    scripts/make-demo.swift Sources/SwitcherView.swift Sources/Windows.swift Sources/Tabs.swift Sources/Private.swift \
    -o "$TMP/make-demo"
mkdir -p docs
"$TMP/make-demo" docs
