# Old releases kept for the keeping checks

Four self-tests compare this tree with what an older SpektraLab release wrote or read. They used to take that
release's files with `git show <commit>:…`, but the commits they named (`99a82477`, `ba05fe00`, `88685135`,
`8e5ce17b`) were only ever in the original author's private history. Still's history starts at one commit, and the
original author's public repository (`JamesQiu2005/SpektraLab`) republished each release as a commit of its own under
another hash. So `git show` failed (rc 128) on every checkout of Still, and every `gate.py change` went red.

The files are now kept here, copied unchanged from the original author's public release tags, at the same paths
under `app/SpektraLab/`:

| Folder | Release tag (JamesQiu2005/SpektraLab) | Tag commit | Replaces | Read by |
| --- | --- | --- | --- | --- |
| `2.3.1/` | `spektralab-v2.3.1` | `0b5acfc4` "chore(release): 2.3.1" | `99a82477` | `layers_keep_check.sh` |
| `2.3.2/` | `spektralab-v2.3.2` | `1952c635` "chore(release): 2.3.2" | `88685135` | `found_mask_selftest.sh`, `variant_keep_old.sh` |
| `2.4.0/` | `spektralab-v2.4.0` | `87de3b6c` "chore(release): 2.4.0" | `8e5ce17b` | `watermark_base_selftest.sh` |
| `layers-base/` | none | none | `ba05fe00` | `layers_keep_check.sh` |

`ba05fe00` was the masks branch's base, the tree just before mask layers, and no public tag holds it (2.3.2 has no
`LensEdge.swift`, which it compiled; 2.4.0 already has layers). Its coder cannot be rebuilt, so what the check
needs from it is kept instead: the bytes it wrote for a new frame's edit and the two 2.1.4 fixtures, in
`layers-base/`. They are recorded once, on a Mac, by `tools/layers_keep_check.sh --record-base` from Still's first
commit (`b0967d3`), whose tree is the upstream 2.5.0 work that passed this check against `ba05fe00`. From then on
the check holds every later change to those bytes.

Do not edit these files: they are what those releases shipped. The code is GPL-3.0-or-later, as the rest of the tree.
