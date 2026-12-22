#!/usr/bin/env bash
# Installs XcodeGen and ldid. On Intel runners Homebrew builds them from source (over 10 minutes),
# so the official release binaries are used there.
set -euo pipefail
if [ "$(uname -m)" = x86_64 ]; then
  dir="$HOME/planner-tools"; mkdir -p "$dir"
  curl -fsSL https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip -o "$dir/x.zip"
  unzip -qo "$dir/x.zip" -d "$dir"
  curl -fsSL https://github.com/ProcursusTeam/ldid/releases/latest/download/ldid_macosx_x86_64 -o "$dir/xcodegen/bin/ldid"
  chmod +x "$dir/xcodegen/bin/ldid"
  echo "$dir/xcodegen/bin" >> "$GITHUB_PATH"
else
  brew install xcodegen ldid
fi
