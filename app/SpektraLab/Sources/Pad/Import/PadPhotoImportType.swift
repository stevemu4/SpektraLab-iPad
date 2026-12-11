#if !targetEnvironment(macCatalyst)
import Foundation
import UniformTypeIdentifiers

enum PadPhotoImportType {
    static func resolve(_ advertised: UTType, from url: URL) -> UTType {
        // Photos can deliver Nikon's original TIFF-based RAW bytes as a JPEG representation.
        // Confirm the maker and a RAW sensor IFD before overriding the provider's type.
        guard !advertised.conforms(to: .rawImage),
              let tiff = LensProfileReader.tiff(url), tiff.u16(2) == 42,
              tiff.make?.uppercased().hasPrefix("NIKON") == true,
              tiff.first(0xC612) == nil, // DNGVersion: a Nikon converted to DNG is still DNG.
              tiff.ifds.contains(where: { $0.entries[0x106].flatMap(tiff.uint) == 32803 }) // CFA
        else { return advertised }
        return UTType(filenameExtension: "nef") ?? advertised
    }
}
#endif
