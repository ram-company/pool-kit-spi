import Foundation

func temporaryURL(_ name: String) -> URL {
    FileManager.default.temporaryDirectory.appending(path: "pool-\(name)-\(UUID().uuidString)")
}
