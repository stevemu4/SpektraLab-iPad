import Foundation
import UniformTypeIdentifiers

/// A little-endian TIFF with a Nikon Make field and a SubIFD, as in the
/// mislabeled NEF. Other cases vary the photometric tag or the DNG marker.
private func nikonTIFF(photometric: UInt16, dng: Bool = false) -> Data {
    var bytes = Data([0x49, 0x49, 0x2a, 0x00])
    func write16(_ value: UInt16) {
        withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
    }
    func write32(_ value: UInt32) {
        withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
    }
    func entry(tag: UInt16, type: UInt16, count: UInt32, value: UInt32) {
        write16(tag)
        write16(type)
        write32(count)
        write32(value)
    }

    let make = Data("NIKON CORPORATION\0".utf8)
    let rootCount: UInt16 = dng ? 3 : 2
    let makeOffset = UInt32(8 + 2 + Int(rootCount) * 12 + 4)
    write32(8)
    write16(rootCount)
    entry(tag: 0x10F, type: 2, count: UInt32(make.count), value: makeOffset)
    entry(tag: 0x14A, type: 4, count: 1, value: makeOffset + UInt32(make.count))
    if dng { entry(tag: 0xC612, type: 1, count: 4, value: 0x00000401) }
    write32(0)
    bytes.append(make)
    write16(1)
    entry(tag: 0x106, type: 3, count: 1, value: UInt32(photometric))
    write32(0)
    return bytes
}

@main
struct PadPhotoImportTypeSelftest {
    static func main() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("pad-photo-type-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }

        let nef = UTType(filenameExtension: "nef")!
        let dng = UTType(filenameExtension: "dng")!
        let jpeg = URL(fileURLWithPath: CommandLine.arguments[1])
        let source = folder.appendingPathComponent("provider.jpeg")
        var failures = 0
        func check(_ actual: UTType, _ expected: UTType, _ description: String) {
            guard actual == expected else {
                print("FAIL: \(description) (\(actual.identifier), expected \(expected.identifier))")
                failures += 1
                return
            }
        }

        try nikonTIFF(photometric: 32803).write(to: source)
        check(PadPhotoImportType.resolve(.jpeg, from: source), nef, "Nikon CFA RAW advertised as JPEG")
        check(PadPhotoImportType.resolve(.image, from: source), nef, "Nikon CFA RAW advertised as a generic image")
        check(PadPhotoImportType.resolve(nef, from: source), nef, "Nikon RAW already advertised correctly")
        try nikonTIFF(photometric: 32803, dng: true).write(to: source)
        check(PadPhotoImportType.resolve(dng, from: source), dng, "DNG with a Nikon CFA stays DNG")
        check(PadPhotoImportType.resolve(.tiff, from: source), .tiff, "DNG marker prevents guessing NEF")
        try nikonTIFF(photometric: 2).write(to: source)
        check(PadPhotoImportType.resolve(.tiff, from: source), .tiff, "ordinary Nikon RGB TIFF stays TIFF")
        try Data([0x49, 0x49, 0x2a, 0x00, 0xff, 0xff, 0xff, 0xff]).write(to: source)
        check(PadPhotoImportType.resolve(.jpeg, from: source), .jpeg, "truncated TIFF structure leaves type unchanged")
        check(PadPhotoImportType.resolve(.jpeg, from: jpeg), .jpeg, "real JPEG stays JPEG")
        print("Photos RAW type: \(8 - failures) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }
}
