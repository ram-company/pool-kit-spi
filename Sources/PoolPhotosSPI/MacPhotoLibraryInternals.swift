public import CoreGraphics
public import Foundation
public import Photos
public import PoolPhotoLibraryInternals
public import PoolSources
internal import SQLite3
internal import SwiftMacros

/// What the Photos source reads through interfaces macOS does not document: Photos' own copies
/// inside its library package, the "Saved from" attribute on an original, and iCloud's copies.
public struct MacPhotoLibraryInternals: PhotoLibraryInternals {
    public init() {}

    /// Photos' own small copies on disk, when this process can read them. Located on first use,
    /// which the local lane makes only after `requireAccess()`.
    private static let copies = PhotoLibraryCopies.located()

    public func libraryCopy(for asset: PhotoRecord, side: CGFloat) -> LibraryCopy {
        guard let copies = Self.copies else { return .notHeld }
        if let image = copies.image(for: asset, side: side) { return .image(image) }
        return copies.only == nil ? .notHeld : .skipped
    }

    public var readsLibraryFiles: Bool { PhotoLibraryCopies.located(environment: [:]) != nil }

    public func creator(ofOriginalAt url: URL) -> CreatorRead {
        // Photos' own attribute for "Saved from …"; private, so the name stays out of the binary's strings.
        let name: String = #Obfuscate("com.apple.assetsd.creatorBundleID")
        return url.withUnsafeFileSystemRepresentation { path -> CreatorRead in
            guard let path else { return .unreadable }
            let size = getxattr(path, name, nil, 0, 0, 0)
            // Only a missing attribute means no creator; a file that went away is tried again.
            guard size > 0 else { return size == 0 || errno == ENOATTR ? .none : .unreadable }
            var bytes = [UInt8](repeating: 0, count: size)
            guard getxattr(path, name, &bytes, size, 0, 0) == size else { return .unreadable }
            let value = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            return value.isEmpty ? .none : .app(value)
        }
    }

    public func smallestServerCopy(of photo: PHAsset, shortSide: CGFloat) -> PHAssetResource? {
        let selector = NSSelectorFromString(#Obfuscate("assetResourcesForAsset:includeDerivatives:"))
        guard let method = class_getClassMethod(PHAssetResource.self, selector) else { return nil }
        typealias Lister = @convention(c) (AnyClass, Selector, PHAsset, Bool) -> NSArray?
        let all = unsafeBitCast(method_getImplementation(method), to: Lister.self)(PHAssetResource.self, selector, photo, true) as? [PHAssetResource] ?? []
        guard let kind = Self.serverCopyKind else { return nil }
        // 4 and 3 are iCloud's medium and large JPEG copies.
        let copies = all.filter { resource in
            guard let type = resource.value(forKey: kind) as? Int, type == 4 || type == 3 else { return false }
            return CGFloat(min(resource.pixelWidth, resource.pixelHeight)) >= shortSide
        }
        return copies.min { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }
    }

    public var readsPeopleDatabase: Bool { Self.readsPeopleDatabase(inLibrary: PhotoLibraryPackage.located) }

    public func namedFaces() -> [NamedFace]? { Self.namedFaces(inLibrary: PhotoLibraryPackage.located) }

    static func readsPeopleDatabase(inLibrary library: URL) -> Bool {
        let database = PhotoLibraryPackage.database(in: library)
        return FileManager.default.isReadableFile(atPath: database.path)
            && (try? FileHandle(forReadingFrom: database)).map { try? $0.close(); return true } ?? false
    }

    /// PhotoKit's person API answers only Apple's apps, so the names come from Photos' own database.
    static func namedFaces(inLibrary library: URL) -> [NamedFace]? {
        let path = PhotoLibraryPackage.database(in: library).path
        guard FileManager.default.isReadableFile(atPath: path) else { return [] }
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let database else { return nil }
        sqlite3_busy_timeout(database, 5_000)
        // Photos' private schema (Photos 10 and later): faces link assets to people.
        let sql: String = #Obfuscate("""
            SELECT person.ZPERSONUUID AS id, COALESCE(NULLIF(person.ZFULLNAME, ''), NULLIF(person.ZDISPLAYNAME, '')) AS name,
                   person.ZISMECONFIDENCE >= 1 AS isMe, asset.ZUUID AS asset,
                   face.ZCENTERX AS x, face.ZCENTERY AS y
            FROM ZDETECTEDFACE AS face
            JOIN ZPERSON AS person ON person.Z_PK = face.ZPERSONFORFACE
            JOIN ZASSET AS asset ON asset.Z_PK = face.ZASSETFORFACE
            WHERE COALESCE(face.ZHIDDEN, 0) = 0 AND asset.ZTRASHEDSTATE = 0
              AND (COALESCE(person.ZFULLNAME, '') != '' OR COALESCE(person.ZDISPLAYNAME, '') != '' OR person.ZISMECONFIDENCE >= 1)
            """)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return nil }
        var faces = [NamedFace]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let id = text(statement, 0), let asset = text(statement, 3) else { continue }
                faces.append(NamedFace(
                    person: id, name: text(statement, 1) ?? "me", isOwner: number(statement, 2).map { $0 != 0 } ?? false,
                    photo: asset + "/L0/001", x: number(statement, 4) ?? 0.5, y: number(statement, 5) ?? 0.5))
            case SQLITE_DONE:
                return faces
            default:
                return nil
            }
        }
    }

    /// A value by its byte count, so a NUL inside it does not end it.
    private static func text(_ statement: OpaquePointer, _ column: Int32) -> String? {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_TEXT:
            // Asked for as text before its count, SQLite hands over UTF-8 whatever the database is encoded in.
            let text = sqlite3_column_text(statement, column)
            return String(decoding: UnsafeBufferPointer(start: text, count: Int(sqlite3_column_bytes(statement, column))), as: UTF8.self)
        case SQLITE_BLOB:
            let bytes = UnsafeRawBufferPointer(start: sqlite3_column_blob(statement, column), count: Int(sqlite3_column_bytes(statement, column)))
            return String(bytes: bytes, encoding: .utf8)
        default:
            return nil
        }
    }

    private static func number(_ statement: OpaquePointer, _ column: Int32) -> Double? {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_INTEGER, SQLITE_FLOAT: sqlite3_column_double(statement, column)
        default: nil
        }
    }

    /// The key that tells iCloud's copies apart, or nil where this macOS has none: reading a key a
    /// class does not have raises an exception Swift cannot catch.
    private static let serverCopyKind: String? = {
        let kind: String = #Obfuscate("cplResourceType")
        return PHAssetResource.instancesRespond(to: NSSelectorFromString(kind)) ? kind : nil
    }()
}
