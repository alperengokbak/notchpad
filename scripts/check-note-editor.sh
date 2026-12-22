#!/bin/bash
# Checks typing in the Quick note widget: the cursor must stay where he types, and no letter may get lost.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
swiftc -swift-version 5 scripts/note-editor-check/main.swift Notchpad/Views/QuickNoteView.swift -o "$OUT/check"
"$OUT/check"
