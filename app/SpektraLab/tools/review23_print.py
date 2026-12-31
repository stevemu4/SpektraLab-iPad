"""Run the iPad print queue on a disposable directory with native ImageIO + PDF.
The library, render service, idle timer and UIKit contact-sheet drawing are doubles.
"""
from pathlib import Path
import subprocess
import tempfile
import sys

tools = Path(__file__).resolve().parent
studio = tools.parent / 'Sources/Pad/Studio'

def part(name, start, end='#endif'):
    text = (studio / (name + '.swift')).read_text()
    i = text.index(start)
    return text[i:text.index(end, i)]

def print_models():
    # Keep persistence types, excluding the draft comparator and confirmation
    # plan whose real edit dependencies are exercised by review23_darkroom.
    return (part('PadProofModel','enum StudioLayout','struct StudioSource:') +
            part('PadProofModel','struct StudioDraft:','struct StudioPlan:') +
            part('PadProofModel','struct StudioWrite:'))

def check_ui(tmp):
    # Compile only the affected controls against the simulator SDK. This
    # exercises SwiftUI and UIKit, while the actual project build stays separate.
    harness = (tools / 'review23_print.swift').read_text().split('@main struct ReviewPrint')[0]
    harness = harness[:harness.index('extension StudioArchive')] + harness[harness.index('@MainActor final class PadStudioStore'):]
    harness = harness.replace('@MainActor final class PadStudioStore', '@MainActor @Observable final class PadStudioStore')
    ui = Path(tmp) / 'UI.swift'
    ui.write_text('import SwiftUI\nimport UIKit\n' + harness +
                  print_models() +
                  part('PadProofStory', 'struct StudioSpread', 'struct StudioStory') +
                  part('PadProofStore', 'enum StudioRoute', '@MainActor @Observable') +
                  part('PadProofRender', 'enum StudioArchive') +
                  part('PadProofSheets', 'struct StudioAlbums', 'struct StudioScenes'))
    sdk = subprocess.check_output(['xcrun','--sdk','iphonesimulator','--show-sdk-path'],text=True).strip()
    subprocess.run(['swiftc','-typecheck','-swift-version','5','-sdk',sdk,
                    '-target','arm64-apple-ios26.0-simulator',ui,studio / 'PadPrintQueue.swift',
                    studio / 'PadPrintArchive.swift',studio / '../../Still/EditArchive.swift'],check=True)
    print('PASS: iPad SwiftUI type check with isolated dependencies')


with tempfile.TemporaryDirectory(prefix='Still-Print-') as tmp:
    files = [tools / 'review23_print.swift', studio / '../../Still/EditArchive.swift']
    source = Path(tmp) / 'Queue.swift'
    source.write_text('import Foundation\nimport ImageIO\nimport CoreGraphics\n' +
        print_models() +
        part('PadProofStory', 'struct StudioSpread', 'struct StudioStory') +
        part('PadProofStore', 'enum StudioRoute', '@MainActor @Observable') +
        part('PadProofRender', 'enum StudioArchive', '// A contact sheet') + '}\n' +
        part('PadProofRender', 'extension PadStudioStore {\n    func directory') +
        part('PadPrintQueue', 'struct StudioPrint:', 'struct StudioPrintPrompts') +
        part('PadPrintQueue', 'extension PadStudioStore {'))
    files.append(source)
    disk = Path(tmp) / 'Disk.swift'
    # Instrument only the disposable test copy. The child dies at entry to
    # recursive deletion, after the real code has handled all individual files.
    archive = part('PadPrintArchive', 'import Foundation')
    start = archive.index('func deletePending(')
    stop = archive.index('try fm.removeItem(at:dir)', start, archive.index('func deleteVersion(',start))
    fault = 'if CommandLine.arguments.dropFirst(2).first == "before-directory" { kill(getpid(),SIGKILL) }\n        '
    disk.write_text(archive[:stop] + fault + archive[stop:])
    files.append(disk)
    binary = Path(tmp) / 'test'
    subprocess.run(['swiftc','-swift-version','5','-parse-as-library',*files,'-o',binary],check=True)
    subprocess.run([binary, tmp],check=True)
    if '--typecheck-ipad' in sys.argv:
        check_ui(tmp)
