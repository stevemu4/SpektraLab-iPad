#!/bin/bash
# build_engine_ios.sh -- the SpektraLab engine and the library SDK for the iPad build
# (a personal build for an iPad mini 7, A17 Pro; any iPad with iPadOS 17 or later runs it).
#
#   app/SpektraLab/tools/build_engine_ios.sh
#
# Leaves build/engine-iphoneos/{libspektralab_engine.a, libspklib.a, EngineResources/}, which
# gen_project.py links and copies into the app for an iPad (`sdk=iphoneos`) build.
#
# Differences from build_engine_mac.sh, and why:
#   * the target is arm64-apple-ios$IOS_FLOOR on the iPhoneOS SDK, one architecture;
#   * the kernels are compiled for iPadOS (-sdk iphoneos, -mios-version-min), safe math as on the Mac;
#   * no native Metal archive: it is baked for the GPU of the machine that builds it, so the
#     iPad compiles the kernels itself on first use (a few seconds, once);
#   * spklib, the library helper's SDK, is built as a static library with the helper's stdio
#     loop as a function (vendor/spklib/ios/spklib_serve.cpp): iPadOS starts no child process,
#     so the app runs that loop on a thread (Sources/Mac/Library/HelperProcess.swift);
#   * no LibRaw helper, for the same reason: RAW files are decoded by Core Image, the default.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
root=$(cd "$here/../.." && pwd)
eng="$root/engine"
build="$here/build"
platform=${1:-iphoneos}
IOS_FLOOR=17.0
case "$platform" in
  iphoneos) target="arm64-apple-ios$IOS_FLOOR"; metal_floor="-mios-version-min=$IOS_FLOOR" ;;
  iphonesimulator) target="arm64-apple-ios$IOS_FLOOR-simulator"; metal_floor="-mios-simulator-version-min=$IOS_FLOOR" ;;
  *) echo "Usage: $0 [iphoneos|iphonesimulator]" >&2; exit 2 ;;
esac
final="$build/engine-$platform"
sdk=$(xcrun --sdk "$platform" --show-sdk-path)
cxx=$(xcrun --sdk "$platform" --find clang++)
mkdir -p "$build"
stage=$(mktemp -d "$build/.ipad-engine.XXXXXXXX")
out="$stage/new"
obj="$out/obj"
cleanup() {
  if [[ -d "$stage/previous" && ! -e "$final" ]]; then
    mv "$stage/previous" "$final" || return 1
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p "$obj/engine" "$obj/spklib" "$out/air"

# The included archive is a git archive of JamesQiu2005/SpektraLab_library at this revision,
# including its MIT license. An explicitly supplied checkout is only read.
SPKLIB_COMMIT=f4aced84f483434f67c479c430abe157ce7e8ba5
if [[ -n "${SPKLIB_SRC:-}" ]]; then
  spk="$SPKLIB_SRC"
  if [[ "$(git -C "$spk" rev-parse --verify HEAD 2>/dev/null)" != "$SPKLIB_COMMIT" ]]; then
    echo "SPKLIB_SRC must point to a checkout of $SPKLIB_COMMIT: $spk" >&2
    exit 1
  fi
else
  archive="$root/vendor/spklib/ios/spklib-f4aced84f483.tar.gz"
  expected=9fc4f5835485a18ff8b4b195c84c499e7e8d08b9e66461ec22e8cfe63b8122ab
  if [[ "$(shasum -a 256 "$archive" | cut -d ' ' -f 1)" != "$expected" ]]; then
    echo "The bundled spklib source archive is missing or damaged: $archive" >&2
    exit 1
  fi
  tar -xzf "$archive" -C "$stage"
  spk="$stage/spklib"
fi

# Bash 3.2 is supplied with macOS. Keep up to four compiler processes active at a time.
compile_all() {
  local dir=$1; shift
  COMPILED=()
  local pids=() logs=() src o i failed=0
  while [[ $# -gt 0 ]]; do
    src=$1
    shift
    o="$dir/$(basename "${src%.*}").o"
    COMPILED+=("$o")
    "$cxx" "${CFLAGS_NOW[@]}" -c "$src" -o "$o" 2> "$o.log" &
    pids+=($!)
    logs+=("$o.log")
    if [[ ${#pids[@]} -eq 4 || $# -eq 0 ]]; then
      for i in "${!pids[@]}"; do
        if ! wait "${pids[$i]}"; then cat "${logs[$i]}" >&2; failed=1; fi
      done
      pids=()
      logs=()
    fi
  done
  [[ $failed == 0 ]] || exit 1
}

# ---- the engine --------------------------------------------------------------------------------
CFLAGS_NOW=(-target "$target" -isysroot "$sdk" -std=c++20 -O2 -Wall -Wextra
            -I"$eng/include" -I"$eng/src" -I"$eng/src/core" -I"$eng/third_party/metal-cpp")
shopt -s nullglob
engine_sources=("$eng"/src/core/*.cpp "$eng"/src/gpu/*.cpp "$eng"/src/pipeline/*.cpp)
shopt -u nullglob
compile_all "$obj/engine" "${engine_sources[@]}"
xcrun --sdk "$platform" libtool -static -o "$out/libspektralab_engine.a" "${COMPILED[@]}"
echo "engine     -> $out/libspektralab_engine.a"

CFLAGS_NOW=(-target "$target" -isysroot "$sdk" -std=c++20 -O2 -DNDEBUG -Wall -Wextra -Wno-unused-parameter
            -I"$spk/include" -I"$spk/src" -I"$spk/third_party" -I"$here/Sources/Support"
            -DSPKLIB_VERSION="\"$(cat "$spk/VERSION")+${SPKLIB_COMMIT:0:12}\"")
compile_all "$obj/spklib" \
  "$spk/src/sqlite.cpp" "$spk/src/capture_one.cpp" "$spk/src/library.cpp" "$spk/src/api.cpp" \
  "$root/vendor/spklib/ios/spklib_serve.cpp"
xcrun --sdk "$platform" libtool -static -o "$out/libspklib.a" "${COMPILED[@]}"
echo "spklib     -> $out/libspklib.a ($(cat "$spk/VERSION")+${SPKLIB_COMMIT:0:12})"

# ---- the kernels, for iPadOS, safe math --------------------------------------------------------
airs=()
for m in "$eng"/src/shaders/*.metal; do
  a="$out/air/$(basename "$m" .metal).air"
  xcrun --sdk "$platform" metal -fmetal-math-mode=safe -fmetal-math-fp32-functions=precise \
    "$metal_floor" -Werror -c "$m" -o "$a"
  airs+=("$a")
done

# ---- the resources, as build_engine_mac.sh lays them, without the archive and the helpers --------
res="$out/EngineResources"
mkdir -p "$res"
rsync -a --exclude '*.metallib' --exclude '*.metalar' "$eng/resources/" "$res/"
if [[ -d "$eng/resources_product/profiles" ]]; then
  cp "$eng/resources_product/profiles/"*.json "$res/profiles/"
  cp "$eng/resources_product/NOTICE.md" "$res/PRODUCT_PROFILES_NOTICE.md"
  cp "$eng/resources_product/neutral_print_filters_colour.json" "$res/"
fi
cp "$root/license/SPEKTRAFILM_LICENSE.txt" "$res/LICENSE-PROFILES.txt"
cp "$spk/LICENSE" "$res/LICENSE-spklib.txt"
cp "$spk/third_party/nlohmann/LICENSE.MIT" "$res/LICENSE-nlohmann-json.txt"
xcrun --sdk "$platform" metallib "${airs[@]}" -o "$res/spektralab.metallib"
if revision=$(git -C "$root" log -1 --format='%h %cs' -- engine 2>/dev/null) && [[ -n "$revision" ]]; then
  echo "$revision" > "$res/ENGINE-COMMIT.txt"
else
  echo "SpektraLab 2.4.2 source snapshot" > "$res/ENGINE-COMMIT.txt"
fi
# Keep the last working engine until all libraries, shaders and resources have been built.
if [[ -e "$final" ]]; then mv "$final" "$stage/previous"; fi
mv "$out" "$final"
echo "iPad engine and resources -> $final"
