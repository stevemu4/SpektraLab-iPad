#!/bin/bash
# Build an iPad release without a signing account, or prepare Xcode for a personal device.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mode=${1:-${SPK_TEAM:---check}}
case "$mode" in
  --help|-h) echo "Usage: $0 [--check | --simulator | TEAM_ID]"; exit 0 ;;
  --check) platform=iphoneos; destination='generic/platform=iOS' ;;
  --simulator) platform=iphonesimulator; destination='generic/platform=iOS Simulator' ;;
  *) if [[ ! "$mode" =~ ^[A-Z0-9]{10}$ ]]; then echo "Expected --check, --simulator or a 10-character Apple team ID." >&2; exit 2; fi
     platform=iphoneos; destination='generic/platform=iOS' ;;
esac
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
if ! xcodebuild -version >/dev/null 2>&1 || ! xcrun --sdk "$platform" --show-sdk-path >/dev/null; then
  echo "请安装完整 Xcode 并完成首次启动。其他位置的 Xcode 可通过 DEVELOPER_DIR 指定。" >&2
  exit 1
fi
if ! xcrun --sdk "$platform" metal --version >/dev/null 2>&1; then
  xcodebuild -downloadComponent MetalToolchain
fi
"$here/tools/build_engine_ios.sh" "$platform"
if [[ "$mode" != --* ]]; then
  python3 "$here/gen_project.py" --team "$mode" --run-config Release
  open "$here/SpektraLab.xcodeproj"
  echo "在 Xcode 中选中你的 iPad，按 ⌘R 完成签名和安装。"
  exit 0
fi
python3 "$here/gen_project.py" --run-config Release
derived="$here/build/DerivedData-$platform"
xcodebuild -project "$here/SpektraLab.xcodeproj" -scheme SpektraLab -configuration Release \
  -destination "$destination" -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO build
bundle="$derived/Build/Products/Release-$platform/SpektraLab.app"
python3 "$here/tools/verify_ipad_app.py" "$bundle" "$platform"
