#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation

/// iPadOS can assign a new UUID to the app's data container after an update or restore.
enum PadContainerPath {
    static func restored(_ url: URL) -> URL {
        guard url.isFileURL else { return url }
        let components = url.standardizedFileURL.pathComponents
        guard let index = components.indices.first(where: { index in
            index >= 2 && index + 2 < components.count
                && components[index - 2 ... index].elementsEqual(["Containers", "Data", "Application"])
                && UUID(uuidString: components[index + 1]) != nil
                && ["Documents", "Library"].contains(components[index + 2])
        }) else { return url }
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let candidate = components.dropFirst(index + 2).reduce(home) { $0.appendingPathComponent($1) }
        guard candidate.path != url.path,
              !FileManager.default.fileExists(atPath: url.path),
              FileManager.default.fileExists(atPath: candidate.path) else { return url }
        return candidate
    }
}
#endif
