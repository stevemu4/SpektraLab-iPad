#!/usr/bin/env python3
"""Run the iPad I/O acceptance tests on a fresh mini simulator.

python3 tools/ipad_io_ui/run.py SIMULATOR_UDID /path/to/Debug-iphonesimulator/SpektraLab.app /tmp/still-io-results
The tests use the three repository sample photographs and a multi-batch roll to exercise Stop between batches.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import sqlite3
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
SAMPLES = HERE.parents[1] / "SampleSources"
BUNDLE = "com.spektralab.mac.local"
PHOTOS = {"bund.jpg": "overscan/plain_bund.jpg", "feed.jpg": "scene_raw_srgb.jpg", "street.jpg": "overscan/plain_street.jpg"}


def sim(*args):
    return subprocess.check_output(["xcrun", "simctl", *map(str, args)], text=True).strip()


def checksum(path):
    return hashlib.sha256(path.read_bytes()).digest()


def files_root(device):
    listing = sim("get_app_container", device, "com.apple.DocumentsApp", "groups")
    groups = dict(line.split("\t", 1) for line in listing.splitlines())
    return Path(groups["group.com.apple.FileProvider.LocalStorage"]) / "File Provider Storage"


def prepare(device, documents, work, files):
    if any(documents.glob("*.spkcatalog")) or any((files / name).exists() for name in ("Field Notes", "Long Roll")):
        raise SystemExit("Use a fresh test simulator. This application already has a catalog or test folders.")
    media = work / "media"
    media.mkdir()
    for name, source in PHOTOS.items():
        shutil.copyfile(SAMPLES / source, media / name)
    sim("addmedia", device, *sorted(media.iterdir()))
    for access in ("photos", "photos-add"):
        sim("privacy", device, "grant", access, BUNDLE)
    # Exercise Files through its On My iPad provider, outside the app catalog.
    field = files / "Field Notes"
    roll = files / "Long Roll"
    field.mkdir()
    roll.mkdir()
    for i in range(1, 7):
        shutil.copyfile(SAMPLES / "thumbs" / f"t{i}.jpg", field / f"Frame {i:02}.jpg")
    # Real full-size JPEGs keep the importer busy long enough to tap Stop on fast simulator disks.
    # Hard-link the throwaway inputs so preparing several thousand names costs only three files.
    copies = sorted(media.iterdir())
    for i in range(3201):
        target = roll / f"Roll-{i:04}.jpg"
        source = copies[i % len(copies)]
        try:
            os.link(source, target)
        except OSError:
            shutil.copyfile(source, target)


def album_assets(root):
    # Read the throwaway simulator's Photos database without changing it. The join table's
    # Core Data entity numbers vary by OS; locate its album and asset foreign keys by shape.
    uri = (root / "PhotoData/Photos.sqlite").as_uri() + "?mode=ro"
    with sqlite3.connect(uri, uri=True) as db:
        tables = [name for (name,) in db.execute("SELECT name FROM sqlite_master WHERE type='table'")]
        for table in tables:
            if not re.fullmatch(r"Z_\d+ASSETS", table):
                continue
            cols = [row[1] for row in db.execute(f"PRAGMA table_info({table})")]
            assets = next((c for c in cols if re.fullmatch(r"Z_\d+ASSETS", c)), None)
            albums = next((c for c in cols if re.fullmatch(r"Z_\d+ALBUMS", c)), None)
            if assets and albums:
                sql = f"""SELECT a.ZDIRECTORY, a.ZFILENAME FROM ZASSET a
                          JOIN {table} j ON j.{assets}=a.Z_PK
                          JOIN ZGENERICALBUM g ON g.Z_PK=j.{albums} WHERE g.ZTITLE=?"""
                for folder, filename in db.execute(sql, ("Still",)):
                    yield root / folder / filename


def verify_single(device, documents):
    originals = [p for p in documents.glob("*.spkcatalog/Originals/**/*") if p.is_file()]
    assert len(originals) == 3, f"Expected three catalog originals, found {len(originals)}"
    assert {checksum(p) for p in originals} == {checksum(SAMPLES / name) for name in PHOTOS.values()}
    files = [p for p in (documents / "导出").iterdir() if p.is_file() and not p.name.startswith(".")]
    assert len(files) == 1, f"Expected one file export, found {files}"
    devices = json.loads(sim("list", "devices", "-j"))["devices"]
    info = next(d for group in devices.values() for d in group if d["udid"] == device)
    matches = [p for p in album_assets(Path(info["dataPath"]) / "Media") if p.is_file() and checksum(p) == checksum(files[0])]
    assert len(matches) == 1, "The file must also exist, byte for byte, in the Still Photos album"
    print(f"Photos import: 3 originals. File and album export: {files[0].name}, SHA-256 {checksum(files[0]).hex()}.", flush=True)


def verify_stop(documents, files):
    kept = list(documents.glob("*.spkcatalog/Originals/**/Roll-*.jpg"))
    total = sum(1 for _ in (files / "Long Roll").glob("Roll-*.jpg"))
    assert 0 < len(kept) < total, f"Stop retained {len(kept)} of {total}"
    for photo in kept:
        assert checksum(photo) == checksum(files / "Long Roll" / photo.name)
    print(f"Stop retained {len(kept)} of {total} catalog originals with their original bytes.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("device")
    parser.add_argument("built_app", type=Path)
    parser.add_argument("results", type=Path)
    args = parser.parse_args()
    work = args.results.resolve()
    work.mkdir(parents=True, exist_ok=False)
    sim("bootstatus", args.device, "-b")
    sim("install", args.device, args.built_app)
    docs = Path(sim("get_app_container", args.device, BUNDLE, "data")) / "Documents"
    files = files_root(args.device)
    prepare(args.device, docs, work, files)
    sim("ui", args.device, "appearance", "light")
    sim("ui", args.device, "content_size", "large")
    sim("status_bar", args.device, "override", "--time", "9:41", "--batteryState", "charged", "--batteryLevel", "100")
    common = ["xcodebuild", "-project", str(HERE / "PadChecks.xcodeproj"), "-scheme", "PadChecks",
              "-destination", f"id={args.device}", "-parallel-testing-enabled", "NO", "-derivedDataPath", str(work / "Build")]
    subprocess.run([*common, "build-for-testing"], check=True)

    def test(name, *methods):
        selectors = ["-only-testing:PadChecks/PadSmokeUITests/" + m for m in methods]
        subprocess.run([*common, "test-without-building", *selectors, "-resultBundlePath", str(work / (name + ".xcresult"))], check=True)

    try:
        test("single", "test1Photos", "test2Export", "testGreyFilmCardStartsVisiblePreviews")
        verify_single(args.device, docs)
        test("panels", "test2bBatch", "test3Files")
        test("touch", "testChooseFilmWithoutSwitch", "testLibraryPopoverAndEditTools", "testTouchMaskToolsAndHistogramBounds", "testPairExposureKeepsItsTarget", "testCompositeWhiteBalanceOpensSelectedLayer")
        test("stop", "test5Stop")
        verify_stop(docs, files)
        test("progress", "test6Progress")
        sim("ui", args.device, "content_size", "extra-extra-large")
        test("large", "test4Large")
    finally:
        sim("ui", args.device, "content_size", "large")
        sim("status_bar", args.device, "clear")


if __name__ == "__main__":
    main()
