"""Run with python3 tools/review23_darkroom.py on macOS, with no simulator or live library."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
src = root / "Sources"
# The view must never bypass the store's read-only preview by adopting a cell.
studio = src/"Pad/Studio"
for name in ("PadProofRender", "PadProofStudio", "PadProofStory", "PadProofCanvas"):
    view = (studio/f"{name}.swift").read_text()
    assert "lab.resolve(" not in view and "lab.countAvailable(" not in view, name
steps = json.loads((root / "tools/selftests.json").read_text())["steps"]
deps = next(s["build"] for s in steps if s["id"] == "history_store_selftest")
deps = deps[:deps.index("$src/Model/DevelopRevision.swift")+1]
files = [p.replace("$src", str(src)).replace("$here", str(root)) for p in deps if p.endswith(".swift")]
with tempfile.TemporaryDirectory(prefix="still-proof-") as folder:
    scratch = Path(folder)
    shutil.copy(root/"Resources/StockCatalog.json", scratch)
    for name in ("PadStockMap", "PadProofModel", "PadProofStore"):
        swift = (src/f"Pad/Studio/{name}.swift").read_text().strip()
        assert swift.startswith("#if os(iOS) && !targetEnvironment(macCatalyst)") and swift.endswith("#endif")
        dest = scratch/f"{name}.swift"
        dest.write_text(swift.split("\n",1)[1].rsplit("#endif",1)[0])
        files.append(str(dest))
    binary = scratch/"review"
    subprocess.run(["swiftc", "-module-cache-path", str(scratch/"modules"), "-parse-as-library",
                    *files, str(root/"tools/review23_darkroom.swift"), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], cwd=scratch, check=True)
