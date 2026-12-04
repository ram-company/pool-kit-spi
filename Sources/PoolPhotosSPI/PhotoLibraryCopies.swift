internal import CoreGraphics
import Foundation
internal import ImageIO
import PoolPhotoLibraryInternals
@_spi(PoolCLI) import PoolSources
internal import SwiftMacros

/// The small copies Photos keeps of every photo inside its library package, read as files.
///
/// PhotoKit hands thumbnails over at the pace of Photos' daemons, 150 to 900 a second measured;
/// the files decode at about 2,200. The layout is Photos' private format, so this only ever reads,
/// takes a copy only when it is the photo's current picture at the size the model is given, and
/// answers nil for anything else: the PhotoKit stages then load the photo as before.
struct PhotoLibraryCopies: Sendable {
    /// Smaller first, and the first copy that holds the model's image is the one read. The small
    /// copy is a plain JPEG and gives the vectors closest to PhotoKit's; the large one is HEIF with
    /// auxiliary images, whose metadata ImageIO parses behind one lock for the whole process.
    enum Kind: String, Sendable, CaseIterable {
        case small, large
    }

    /// The folder inside the library package that holds the copies.
    let folder: URL
    /// Set to measure one kind on its own: a photo without that copy is then not read at all.
    let only: Kind?

    /// The copies of the library this process reads through PhotoKit, or nil when they cannot be
    /// read. Asks PhotoKit where the library is, so call it only with Photos access.
    ///
    /// `POOL_LIBRARY_COPIES=off` reads every photo through PhotoKit; `large` or `small` reads only
    /// that copy and nothing else, which is how `.docs/pool-cli.md` compares them.
    static func located(environment: [String: String] = ProcessInfo.processInfo.environment) -> Self? {
        let choice = environment["POOL_LIBRARY_COPIES"]
        return choice == "off" ? nil : Self(library: PhotoLibraryPackage.located, only: choice.flatMap(Kind.init(rawValue:)))
    }

    /// Nil when the package's folder of copies cannot be listed: no Full Disk Access, or another layout.
    init?(library: URL, only: Kind? = nil) {
        folder = Self.folder(in: library)
        self.only = only
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil else { return nil }
    }

    static func folder(in library: URL) -> URL {
        library.appending(path: #Obfuscate("resources/derivatives"))
    }

    /// Where a photo's copy of one kind would be, or nil when `id` is not a Photos identifier
    /// (`<UUID>/L0/001`). Only a UUID ever becomes part of a path.
    func url(for id: String, _ kind: Kind) -> URL? {
        let name = id.prefix { $0 != "/" }
        guard UUID(uuidString: String(name)) != nil, let shelf = name.first else { return nil }
        return switch kind {
        case .large: folder.appending(path: "\(shelf)/\(name)" + #Obfuscate("_1_105_c.jpeg"))
        case .small: folder.appending(path: #Obfuscate("masters") + "/\(shelf)/\(name)" + #Obfuscate("_4_5005_c.jpeg"))
        }
    }

    /// The image the model is given, from the smallest copy that holds it; nil when none does.
    func image(for asset: PhotoRecord, side: CGFloat) -> CGImage? {
        let target = AssetSources.indexingTargetSize(width: asset.pixelWidth, height: asset.pixelHeight, side: side)
        guard target.width > 0 else { return nil }
        let editDate = PhotoLibrarySignature.editDate(in: asset.contentSignature)
        for kind in only.map({ [$0] }) ?? Kind.allCases {
            guard let url = url(for: asset.id, kind), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  var width = properties[kCGImagePropertyPixelWidth] as? Int, var height = properties[kCGImagePropertyPixelHeight] as? Int else { continue }
            // EXIF orientations 5 to 8 are rotated a quarter turn.
            if let orientation = properties[kCGImagePropertyOrientation] as? Int, orientation >= 5 { swap(&width, &height) }
            let written = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            guard Self.holds(target, of: asset, width: width, height: height, written: written, editDate: editDate) else { continue }
            // A copy's shape is the photo's only to a pixel: scaled by the side that needs more, neither comes out short.
            let wide = Int(target.width), high = Int(target.height)
            let longSide = wide * height >= high * width
                ? max(wide, (height * wide + width - 1) / width)
                : max(high, (width * high + height - 1) / height)
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: longSide,
                // Decoded here, on the loading worker, not later inside the encoder's batch.
                kCGImageSourceShouldCacheImmediately: true,
            ]
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
               image.width >= wide, image.height >= high { return image }
        }
        return nil
    }

    /// Whether a copy that is `width` by `height` pixels once turned upright is the photo's current
    /// picture at `target` or larger: no smaller than the model's image on either side, the photo's
    /// own shape the same way up (a copy made before a crop or a turn has another), and written
    /// after the photo's last edit.
    ///
    /// A signature keeps the edit time in whole seconds, so a copy counts as later only from the next
    /// second on: one written in the same second may be the picture from before the edit.
    static func holds(_ target: CGSize, of asset: PhotoRecord, width: Int, height: Int, written: Date?, editDate: Date?) -> Bool {
        guard CGFloat(width) >= target.width, CGFloat(height) >= target.height, asset.pixelHeight > 0 else { return false }
        let shape = CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)
        // Rounding to whole pixels moves a copy's shape by under half a percent at the model's size.
        guard abs(CGFloat(width) / CGFloat(height) - shape) <= shape * 0.02 else { return false }
        guard let editDate else { return true }
        return written.map { $0 >= editDate.addingTimeInterval(1) } ?? false
    }
}
