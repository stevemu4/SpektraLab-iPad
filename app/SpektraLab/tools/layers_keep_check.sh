#!/bin/bash
# layers_keep_check.sh -- PRD-E's keeping against a 2.3.x build (RFC-052 §8.1): this tree writes a library whose
# frames have mask layers (tools/layers_keep_check.swift: library.json without them, layers.json beside it, and a
# copy with the layers left inside the edit); 2.3.1's own FrameEdit coder, compiled apart from `git show
# spektralab-v2.3.1` (tools/layers_keep_old.swift), reads both, changes every frame and writes them back; this tree
# reads the library again and must find every layer, and the inside copy must have lost them (the red case).
#
#   tools/layers_keep_check.sh
#   tools/layers_keep_check.sh --record-base    writes tools/old_releases/layers-base/ from this tree (once; see there)
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
out="$here/build/layers-keep"
rm -rf "$out"; mkdir -p "$out/old" "$out/library"
src="$here/Sources"
# 2.3.1's own files, kept in this tree (tools/old_releases/README.md): Still's history does not hold the release
# commit this check used to `git show` (99a82477), so `git show` failed (rc 128) on every checkout of Still.
tag=2.3.1
old_release="$here/tools/old_releases/$tag"
for f in Model/Format Model/Localization Model/FeatureFlags Model/FilmParams Model/FrameEdit Model/Adjustments Model/CurveMath \
         Model/Geometry Model/FilmEdge Model/Stock; do
  cp "$old_release/Sources/$f.swift" "$out/old/$(basename $f).swift"
done
cp "$old_release/tools/selftest_theme_shim.swift" "$out/old/shim.swift"
swiftc -O -parse-as-library "$out"/old/*.swift "$here/tools/layers_keep_old.swift" -o "$out/layers_keep_old" 2> "$out/old-build.log" \
  || { grep -E "error" "$out/old-build.log" | head -20; exit 1; }
swiftc -O -parse-as-library -o "$out/layers_keep_check" \
  "$src/Model/Format.swift" "$src/Model/Localization.swift" "$src/Model/FeatureFlags.swift" "$src/Model/FilmParams.swift" "$src/Model/PrintChemistry.swift" "$src/Model/FrameEdit.swift" "$src/Model/LocalLayers.swift" "$src/Model/Watermark.swift" \
  "$src/Model/Adjustments.swift" "$src/Model/CurveMath.swift" "$src/Model/Geometry.swift" "$src/Model/FilmEdge.swift" "$src/Model/LensEdge.swift" "$src/Model/Stock.swift" \
  "$src/Services/LibraryShelf.swift" "$src/Services/LayerShelf.swift" "$here/tools/selftest_theme_shim.swift" \
  "$here/tools/layers_keep_check.swift" 2> "$out/new-build.log" || { grep -E "error" "$out/new-build.log" | head -20; exit 1; }
# An edit with no layer is the bytes the tree before layers wrote for it: a new frame's, and 2.1.4's fixtures (every
# field set; the default). That tree (ba05fe00, the masks branch's base) is in no public history, Still's or upstream's,
# so its bytes are kept instead of its coder: tools/old_releases/layers-base/, recorded once with --record-base from
# the tree Still was cut from, which passed this check against ba05fe00 (tools/old_releases/README.md).
base="the tree before layers (ba05fe00)"
golden="$here/tools/old_releases/layers-base"
if [ "${1:-}" = "--record-base" ]; then
  mkdir -p "$golden"
  for e in - "$here/tools/persisted_2.1.4/frame-edit.json" "$here/tools/persisted_2.1.4/frame-edit-default.json"; do
    name=$([ "$e" = - ] && echo new-frame.json || basename -- "$e")
    "$out/layers_keep_check" --bytes "$e" "$golden/$name"
    echo "recorded $golden/$name ($(wc -c < "$golden/$name" | tr -d ' ') bytes)"
  done
  exit 0
fi
for e in - "$here/tools/persisted_2.1.4/frame-edit.json" "$here/tools/persisted_2.1.4/frame-edit-default.json"; do
  name=$([ "$e" = - ] && echo new-frame.json || basename -- "$e")
  [ -f "$golden/$name" ] || { echo "FAIL  no layers: $golden/$name is missing; record it once with tools/layers_keep_check.sh --record-base"; exit 1; }
  cp "$golden/$name" "$out/before.json"
  "$out/layers_keep_check" --bytes "$e" "$out/now.json"
  if cmp -s "$out/before.json" "$out/now.json"; then echo "ok    no layers: $(basename -- "$e") is written as $base wrote it, byte for byte ($(wc -c < "$out/now.json" | tr -d ' ') bytes)"
  else echo "FAIL  no layers: $(basename -- "$e") is written differently from $base"; cmp "$out/before.json" "$out/now.json" || true; exit 1; fi
done
"$out/layers_keep_check" write "$out/library"
"$out/layers_keep_old" "$out/library/library.json"
"$out/layers_keep_old" "$out/library/library-inline.json"
"$out/layers_keep_check" verify "$out/library"
