#!/bin/bash
# run_ipad.sh -- everything before Xcode's Run for the personal iPad build (iPad mini 7).
#
#   app/SpektraLab/tools/run_ipad.sh <TEAM ID>
#
# 1. checks Xcode, the iPhoneOS SDK and the Metal toolchain;
# 2. builds the engine and the library SDK for the iPad (tools/build_engine_ios.sh);
# 3. writes the project, signed automatically with <TEAM ID>, its Run in Release;
# 4. opens it in Xcode: pick the iPad as the destination and press Run (⌘R).
#
# <TEAM ID> is the ten characters Xcode shows for your Apple ID (a free one is enough): Xcode ›
# Settings › Accounts, your Apple ID, the team "(Personal Team)"; or, once a project of yours is
# signed, Signing & Capabilities › Team. SPK_TEAM may hold it instead.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
team=${1:-${SPK_TEAM:-}}
if [[ -z "$team" ]]; then
  echo "usage: tools/run_ipad.sh <TEAM ID>   (Xcode › Settings › Accounts › your Apple ID's team)" >&2
  exit 2
fi

xcode-select -p >/dev/null 2>&1 || { echo "Xcode is not installed (App Store), or not selected: sudo xcode-select -s /Applications/Xcode.app" >&2; exit 1; }
xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1 || { echo "No iPhoneOS SDK: open Xcode once and let it install its components (Settings › Components › iOS)." >&2; exit 1; }
if ! xcrun -sdk iphoneos metal --version >/dev/null 2>&1; then
  echo "The Metal toolchain is missing. Installing it (Xcode 26 ships it separately)…"
  xcodebuild -downloadComponent MetalToolchain
fi

echo "== 1/2 engine and library for the iPad (a few minutes the first time)"
"$here/tools/build_engine_ios.sh"

echo "== 2/2 the Xcode project"
python3 "$here/gen_project.py" --team "$team" --run-config Release

open "$here/SpektraLab.xcodeproj"
cat <<'EOF'

Xcode is open. Then:
  1. Connect the iPad with its cable and unlock it; tap "Trust" if it asks.
  2. At the top of the Xcode window, choose the iPad as the destination (not "Any iOS Device").
  3. Press Run (⌘R). The first build takes several minutes.
  First time only:
  - the iPad asks for Developer Mode: Settings › Privacy & Security › Developer Mode, on, restart;
  - with a free Apple ID: Settings › General › VPN & Device Management › your Apple ID › Trust.
  A free Apple ID's install lasts 7 days: run this again (or just ⌘R in Xcode) to renew it.
EOF
