#!/usr/bin/env python3
"""Real Files + Photos test. Only use a fresh simulator named Still23-Review-*.
Run after building the Debug simulator app. See docs/Still-iPad-23.md.
The app creates the bookmark. No personal data or fixed container paths are bundled.
"""
import argparse, collections, json, os, shutil, subprocess as sp, threading, time, uuid
from pathlib import Path
from run import sim, checksum, album_assets, BUNDLE, PHOTOS, SAMPLES, files_root

if not __debug__:
    raise SystemExit('Run tests with assertions enabled')

here = Path(__file__).resolve().parent
app = here.parents[1]

def tests(device, work, name, cases, fixture=""):
    cmd = ["xcodebuild","-project","tools/ipad_io_ui/PadChecks.xcodeproj","-scheme","PadChecks",
           "-destination","id="+device,"-parallel-testing-enabled","NO","-derivedDataPath","build/PrintUI23" if name in ("print","recovered") else "build/PadUI23",
           "test", *["-only-testing:PadChecks/PadSmokeUITests/"+s for s in cases]]
    log = work/(name+".log")
    with log.open("w") as out:
        p = sp.run(cmd, cwd=app, stdout=out, stderr=sp.STDOUT,
                   env={**os.environ,"TEST_RUNNER_STILL_QUEUE_FIXTURE":fixture})
    if p.returncode or any(not any(case in l and "passed (" in l for l in log.read_text().splitlines()) for case in cases):
        raise SystemExit("Failed or skipped. Inspect "+str(log))
    print("PASS", ", ".join(cases), flush=True)

def capture(journal, template, stop):
    while not stop.wait(.02):
        try:
            raw = journal.read_bytes()
            if len(json.loads(raw)["rows"]) == 3:
                template.write_bytes(raw)
                return
        except (OSError,ValueError):
            pass

def album_delta(media, before, outputs):
    # Compare multisets: the fixture deliberately reuses three sources.
    deadline=time.monotonic()+25
    while True:
        after=set(album_assets(media))
        if collections.Counter(map(checksum,after-before)) == collections.Counter(map(checksum,outputs)):
            return
        if time.monotonic() > deadline:
            raise RuntimeError(f"Album has {len(after-before)} new items, expected {len(outputs)} matching files")
        time.sleep(1)

def raw_and_protection(device, work, root, source):
    def frames():
        rows = json.loads((root / "library.json").read_bytes())["frames"]
        return {r["id"]:r for r in rows}

    def run_one(case):
        tests(device, work, case, [case], "raw23")

    assert source.is_file() and source.suffix.lower() == ".nef"
    directory = files_root(device)/"Review23"
    directory.mkdir()
    shutil.copyfile(source, directory/"Review23.NEF")
    run_one("testStill23ImportNEF")
    before = frames()
    assert len(before) == 3 and not any(f["isRAW"] for f in before.values())
    run_one("testStill23QuoteDoesNotAdopt")
    after = frames()
    assert before.keys() == after.keys()
    assert all(before[k]["edit"] == after[k]["edit"] for k in before)
    run_one("testStill23FirstRAW")
    raw, = [f for f in frames().values() if f["isRAW"]]
    e = raw["edit"]
    assert e.get("rawExposureFacts") and e.get("filmOff") is None
    assert e["params"]["filmStock"] == "kodak_gold_200"
    record = json.loads((root/"StillStudio/works.json").read_bytes())
    assert len(record["undo"]) == 1 and not record["drafts"]
    assert checksum(directory/"Review23.NEF") == checksum(source)
    run_one("testStill23PickedThenEdited")
    saved = frames()
    picked, = [f for f in saved.values() if f["fileName"].startswith("plain_bund")]
    assert picked["edit"].get("filmOff") is None
    assert picked["edit"]["params"]["filmStock"] == "cinestill_800t"
    record = json.loads((root/"StillStudio/works.json").read_bytes())
    assert len(record["undo"]) == len(saved)-1
    assert picked["id"] not in {row["id"] for row in record["undo"]}
    print("PASS quote is read-only, real NEF first application and protection of a later manual edit.")

def damage_and_check(device, work, root):
    # Only the just-created, disposable print may be used for fault injection.
    assert device in root.parts and root.name == BUNDLE
    assert any(d["udid"] == device and d["name"].startswith("Still23-Review-")
               for group in json.loads(sim("list","devices","-j"))["devices"].values() for d in group)
    studio = root/"StillStudio"
    index = studio/"works.json"
    assert index.is_file() and not index.is_symlink() and index.resolve().parent == studio
    original = index.read_bytes()
    edition, = json.loads(original)["versions"]
    folder = studio / str(uuid.UUID(edition["id"])).upper()
    assert folder.is_dir() and not folder.is_symlink()
    assert not (folder/"Pending").exists()
    assert edition["files"] == ["001.jpg", "002.jpg", "003.jpg"]
    assert json.loads((folder/"Edition.json").read_bytes()) == edition
    snapshots = {f.name:checksum(f) for f in folder.iterdir() if f.is_file()}
    assert {"Edits.json","Edition.json","Contact.jpg","Still.pdf",*edition["files"]} <= snapshots.keys()
    sp.run(["swift",here/"verify23.swift",folder],check=True)
    with (work/"index-before-test.json").open("xb") as f:
        f.write(original)
    # The test runner exits the application when done. Do not write to a live index.
    sp.run(["xcrun","simctl","terminate",device,BUNDLE],stdout=sp.DEVNULL,stderr=sp.DEVNULL)
    assert index.read_bytes() == original
    damaged = b'{"schema":1,"books":['
    partial = work/"index-truncated.json"
    partial.write_bytes(damaged)
    shutil.copyfile(partial,index)
    tests(device, work, "recovered", ["testStill23RebuiltPrint"], "corrupt23")
    recovered, = json.loads(index.read_bytes())["versions"]
    assert recovered == edition
    assert any(p.read_bytes()==damaged for p in studio.glob("works-corrupt-*.json"))
    assert all(checksum(folder/name) == digest for name,digest in snapshots.items())
    print("PASS corrupted bytes retained, edition rediscovered after launch; all print files identical.")

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("device")
    parser.add_argument("work",type=Path)
    parser.add_argument("--seed",type=Path,help="Install this .app and prepare three photos first")
    parser.add_argument("--raw",type=Path,help="Also test first decode with a local, disposable Nikon NEF sample")
    parser.add_argument("--print-test",action="store_true",help="Print three photos, then damage and recover the new test index. Requires --seed.")
    args=parser.parse_args()
    if args.print_test and not args.seed:
        parser.error("--print-test requires a new installation with --seed")
    work=args.work.resolve()
    work.mkdir(parents=True,exist_ok=True)
    device=args.device
    candidates=[d for group in json.loads(sim('list','devices','-j'))['devices'].values() for d in group
                if d['udid']==device and d['name'].startswith("Still23-Review-")]
    if len(candidates)!=1:
        raise SystemExit("Expected a disposable Still23-Review-* simulator UUID")
    if args.seed:
        if (work/'journal.json').exists():raise SystemExit("Use an empty results directory")
        if BUNDLE in sim("listapps",device):raise SystemExit("Test app already installed, use a fresh simulator")
        sim("install",device,args.seed.resolve())
        sim("addmedia",device,*[SAMPLES/p for p in PHOTOS.values()])
        for access in ["photos","photos-add"]:sim("privacy",device,"grant",access,BUNDLE)
    box=Path(sim("get_app_container",device,BUNDLE,"data")).resolve()
    if device not in box.parts: raise SystemExit("Unexpected simulator container")
    root=box/"Library/Application Support"/BUNDLE
    media=box.parents[3]/"Media"
    folder=box/"Documents/导出"
    journal=root/"ExportQueue.json"
    template=work/"journal.json"
    if args.seed:
        stop=threading.Event()
        watch=threading.Thread(target=capture,args=(journal,template,stop),daemon=True)
        before=set(album_assets(media))
        watch.start()
        try:
            tests(device, work, "initial", ["test1Photos","testStill22DraftRelaunch","testStill22ExportPhotos"])
        finally:stop.set();watch.join()
        files=list(folder.glob("*.jpg"))
        assert len(files)==3
        album_delta(media,before,files)
    job=json.loads(template.read_bytes())
    original=job["rows"]
    assert len(original)==3 and job.get("bookmark")
    ids={r['id'] for r in json.loads((root/"library.json").read_bytes())['frames']}
    assert all(r["id"] in ids for r in original) and not list(folder.glob("Still23-*.jpg"))
    if journal.exists():raise SystemExit("Refusing to overwrite an existing export")
    # Equivalent to a Build 22 journal with an original removed before resume.
    # Row one was renamed immediately before interruption, without a receipt.
    rows=[dict(id=original[i%3]['id'],name=f"Still23-{i+1:03d}.jpg",placed=False,photo="pending") for i in range(50)]
    rows[2]['id']=str(uuid.uuid4()).upper()
    first=folder/rows[0]['name']
    shutil.copyfile(folder/original[0]["name"],first)
    first_time=first.stat().st_mtime_ns
    rows[0].update(output=first.name,digest=checksum(first).hex())
    before=set(album_assets(media))
    job={key:job[key] for key in ["recipe","bookmark"]}
    job.update(id=str(uuid.uuid4()).upper(),rows=rows)
    with journal.open("x") as f:json.dump(job,f)
    tests(device,work,"missing23",["testStill23MissingExport"],"missing23")
    outputs=list(folder.glob("Still23-*.jpg"))
    assert sorted(p.name for p in outputs)==[r["name"] for i,r in enumerate(rows) if i!=2]
    assert first.stat().st_mtime_ns==first_time and all(p.stat().st_size>0 for p in outputs)
    album_delta(media,before,outputs)
    assert not journal.exists()
    print("PASS 49 files and 49 identical Photos resources. Row 1 retained, 3 skipped, 50 completed.")
    if args.raw:
        raw_and_protection(device, work, root, args.raw)
    if args.print_test:
        tests(device, work, "print", ["testStill23PrintThree"], "print23")
        damage_and_check(device,work,root)
if __name__=="__main__":main()
