import Foundation
internal import Photos
internal import SwiftMacros

/// Where Photos' library package is on disk, for everything here that reads files inside it.
enum PhotoLibraryPackage {
    /// PhotoKit's own answer where this macOS gives one, else the default place. Asks PhotoKit, so
    /// call it only with Photos access.
    static var located: URL {
        let key: String = #Obfuscate("photoLibraryURL")
        let library = PHPhotoLibrary.shared()
        if library.responds(to: NSSelectorFromString(key)), let url = library.value(forKey: key) as? URL { return url }
        return URL.homeDirectory.appending(path: "Pictures/Photos Library.photoslibrary")
    }

    /// Photos' own database, which holds the people.
    static func database(in library: URL) -> URL {
        library.appending(path: #Obfuscate("database/Photos.sqlite"))
    }
}
