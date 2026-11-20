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
out="$here/build/engine-iphoneos"   # $PLATFORM_NAME of an iPad build
obj="$out/obj"
rm -rf "$out"; mkdir -p "$obj/engine" "$obj/spklib" "$out/air"

IOS_FLOOR=17.0
target=arm64-apple-ios$IOS_FLOOR
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
cxx=$(xcrun --sdk iphoneos --find clang++)
# Compile the sources "$2"… into the directory "$1", all at once as build_engine_mac.sh does, with the
# flags in the array CFLAGS_NOW. The objects are left in COMPILED. (macOS's /bin/bash is 3.2: no namerefs.)
compile_all() {
  local dir=$1; shift
  COMPILED=()
  local pids=() src o i failed=0
  for src in "$@"; do
    o="$dir/$(basename "${src%.*}").o"
    COMPILED+=("$o")
    "$cxx" "${CFLAGS_NOW[@]}" -c "$src" -o "$o" 2> "$o.log" &
    pids+=($!)
  done
  for i in "${!pids[@]}"; do
    if ! wait "${pids[$i]}"; then echo "FAIL ${COMPILED[$i]}"; cat "${COMPILED[$i]}.log"; failed=1; fi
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
xcrun --sdk iphoneos libtool -static -o "$out/libspektralab_engine.a" "${COMPILED[@]}" 2>/dev/null
echo "engine     -> $out/libspektralab_engine.a"

# ---- spklib, at the commit the Mac's prebuilt helper was built from -----------------------------
SPKLIB_REPO=https://github.com/JamesQiu2005/SpektraLab_library
SPKLIB_COMMIT=f4aced84f483434f67c479c430abe157ce7e8ba5   # vendor/spklib/macos/spklib-host: 0.4.0+f4aced84f483
spk="${SPKLIB_SRC:-$here/build/spklib-src}"
if [[ ! -d "$spk/.git" ]]; then
  rm -rf "$spk"
  git init -q "$spk"
  git -C "$spk" remote add origin "$SPKLIB_REPO"
fi
if [[ "$(git -C "$spk" rev-parse HEAD 2>/dev/null)" != "$SPKLIB_COMMIT" ]]; then
  git -C "$spk" fetch -q --depth 1 origin "$SPKLIB_COMMIT"
  git -C "$spk" checkout -q --detach "$SPKLIB_COMMIT"
fi
CFLAGS_NOW=(-target "$target" -isysroot "$sdk" -std=c++20 -O2 -DNDEBUG -Wall -Wextra -Wno-unused-parameter
            -I"$spk/include" -I"$spk/src" -I"$spk/third_party" -I"$here/Sources/Support"
            -DSPKLIB_VERSION="\"$(cat "$spk/VERSION")+${SPKLIB_COMMIT:0:12}\"")
compile_all "$obj/spklib" \
  "$spk/src/sqlite.cpp" "$spk/src/capture_one.cpp" "$spk/src/library.cpp" "$spk/src/api.cpp" \
  "$root/vendor/spklib/ios/spklib_serve.cpp"
xcrun --sdk iphoneos libtool -static -o "$out/libspklib.a" "${COMPILED[@]}" 2>/dev/null
echo "spklib     -> $out/libspklib.a ($(cat "$spk/VERSION")+${SPKLIB_COMMIT:0:12})"

# ---- the kernels, for iPadOS, safe math --------------------------------------------------------
airs=()
for m in "$eng"/src/shaders/*.metal; do
  a="$out/air/$(basename "$m" .metal).air"
  xcrun -sdk iphoneos metal -fmetal-math-mode=safe -fmetal-math-fp32-functions=precise \
    -mios-version-min=$IOS_FLOOR -Werror -c "$m" -o "$a"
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
xcrun -sdk iphoneos metallib "${airs[@]}" -o "$res/spektralab.metallib"
git -C "$root" log -1 --format='%h %cs' -- engine > "$res/ENGINE-COMMIT.txt"
echo "resources  -> $res ($(du -sh "$res" | cut -f1)), engine $(cat "$res/ENGINE-COMMIT.txt")"
