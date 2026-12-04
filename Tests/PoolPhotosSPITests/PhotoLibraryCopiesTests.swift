import CoreGraphics
import Foundation
import ImageIO
import PoolPhotoLibraryInternals
@testable import PoolPhotosSPI
import PoolSources
import Testing
import UniformTypeIdentifiers

/// A made-up library package in the temp folder; nothing here reads Photos.
@Suite struct PhotoLibraryCopiesTests {
    let library = temporaryURL("library")
    let id = "0A1B2C3D-4E5F-4A6B-8C7D-9E0F1A2B3C4D/L0/001"
    let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1), blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1)

    private func copies(only kind: PhotoLibraryCopies.Kind? = nil) throws -> PhotoLibraryCopies {
        // The layout's names come from the type under test, so no test spells them.
        try FileManager.default.createDirectory(at: PhotoLibraryCopies.folder(in: library), withIntermediateDirectories: true)
        return try #require(PhotoLibraryCopies(library: library, only: kind))
    }

    private func photo(width: Int = 4032, height: Int = 3024, editedAt: Date? = nil, kind: PhotoKind = .photo) -> PhotoRecord {
        PhotoRecord(
            id: id, source: "photos", contentSignature: PhotoLibrarySignature.make(width: width, height: height, editDate: editedAt),
            creationDate: nil, modificationDate: nil, location: nil, kind: kind, isScreenshot: false, isFavorite: false,
            pixelWidth: width, pixelHeight: height, duration: .zero,
        )
    }

    /// `orientation` is the EXIF tag the file carries; 6 and 8 show the stored pixels a quarter turn round.
    private func write(
        _ kind: PhotoLibraryCopies.Kind, in copies: PhotoLibraryCopies, width: Int, height: Int, color: CGColor? = nil, written: Date? = nil,
        orientation: Int? = nil,
    ) throws {
        let url = try #require(copies.url(for: id, kind))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue,
        ))
        context.setFillColor(color ?? red)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        let properties = orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), properties)
        #expect(CGImageDestinationFinalize(destination))
        if let written { try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: url.path) }
    }

    /// Whether the middle pixel is mostly blue, to tell which copy an image came from.
    private func isBlue(_ image: CGImage) throws -> Bool {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue,
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel[2] > 200 && pixel[0] < 60
    }

    @Test func aPhotoIDMapsToOneFilePerKindInsideTheLibrary() throws {
        let copies = try copies()
        let large = try #require(copies.url(for: id, .large)), small = try #require(copies.url(for: id, .small))
        for url in [large, small] {
            #expect(url.path.hasPrefix(copies.folder.path + "/"))
            #expect(url.lastPathComponent.hasPrefix("0A1B2C3D-4E5F-4A6B-8C7D-9E0F1A2B3C4D_"))
            // Shelved by the first character of the id.
            #expect(url.deletingLastPathComponent().lastPathComponent == "0")
        }
        #expect(large != small)
        #expect(small.pathComponents.count == large.pathComponents.count + 1)
    }

    @Test(arguments: ["", "/Users/me/Pictures/a.jpg", "../../../etc/passwd/L0/001", "0A1B2C3D-4E5F-4A6B-8C7D/L0/001", "not-a-photo"])
    func onlyAPhotosIdentifierBecomesAPath(id: String) throws {
        let copies = try copies()
        #expect(copies.url(for: id, .large) == nil)
        #expect(copies.url(for: id, .small) == nil)
    }

    @Test func theSmallCopyIsReadWhenBothHoldTheModelImage() throws {
        let copies = try copies()
        try write(.large, in: copies, width: 1024, height: 768, color: blue)
        try write(.small, in: copies, width: 360, height: 270, color: red)
        let image = try #require(copies.image(for: photo(), side: 224))
        #expect(image.width == 299 && image.height == 224)
        #expect(try !isBlue(image))
    }

    @Test func theLargeCopyIsReadWhenTheSmallOneIsMissingOrTooSmall() throws {
        let copies = try copies()
        try write(.large, in: copies, width: 1024, height: 768, color: blue)
        #expect(try isBlue(try #require(copies.image(for: photo(), side: 224))))
        // A model with a larger image outgrows the small copy and keeps the large one.
        try write(.small, in: copies, width: 360, height: 270, color: red)
        let image = try #require(copies.image(for: photo(), side: 384))
        #expect(image.width == 512 && image.height == 384)
        #expect(try isBlue(image))
    }

    @Test func aCopySmallerThanTheModelImageIsNotRead() throws {
        let copies = try copies()
        try write(.small, in: copies, width: 240, height: 180)
        #expect(copies.image(for: photo(), side: 224) == nil)
        // A larger model asks for more than the same copy that served a smaller one.
        try write(.small, in: copies, width: 360, height: 270)
        #expect(copies.image(for: photo(), side: 224) != nil)
        #expect(copies.image(for: photo(), side: 384) == nil)
    }

    @Test func aPhotoSmallerThanTheModelImageIsReadAtItsOwnSize() throws {
        let copies = try copies()
        try write(.small, in: copies, width: 120, height: 90)
        let image = try #require(copies.image(for: photo(width: 120, height: 90), side: 224))
        #expect(image.width == 120 && image.height == 90)
    }

    @Test func aLongPhotoNeedsOnlyTheCappedLongSide() throws {
        let copies = try copies()
        // 8000 by 1000 goes to the model at 672 by 84: three times the side on the long edge.
        let panorama = photo(width: 8000, height: 1000)
        try write(.small, in: copies, width: 360, height: 45)
        #expect(copies.image(for: panorama, side: 224) == nil)
        try write(.large, in: copies, width: 1024, height: 128, color: blue)
        let image = try #require(copies.image(for: panorama, side: 224))
        #expect(image.width == 672 && image.height == 84)
    }

    @Test func aCopyOfAnotherShapeIsNotRead() throws {
        let copies = try copies()
        // Left from before a crop: the photo is 4 by 3 now.
        try write(.large, in: copies, width: 1024, height: 1024)
        #expect(copies.image(for: photo(), side: 224) == nil)
    }

    @Test func aCopyTurnedAQuarterFromThePhotoIsNotRead() throws {
        let copies = try copies()
        // Stored 1024 by 768 and tagged to show as portrait: left from before the photo was turned back.
        try write(.small, in: copies, width: 1024, height: 768, orientation: 6)
        #expect(copies.image(for: photo(), side: 224) == nil)
        // The same file is a portrait photo's own copy, and comes back upright.
        let image = try #require(copies.image(for: photo(width: 3024, height: 4032), side: 224))
        #expect(image.width == 224 && image.height == 299)
        // The next copy serves the landscape photo.
        try write(.large, in: copies, width: 1024, height: 768, color: blue)
        #expect(try isBlue(try #require(copies.image(for: photo(), side: 224))))
    }

    @Test func aCopyWhoseShapeIsAPixelOffStillFillsTheModelImage() throws {
        let copies = try copies()
        // 8000 by 1000 goes to the model at 672 by 84; scaled by its long side alone this copy would give 83.
        try write(.large, in: copies, width: 1024, height: 126)
        let image = try #require(copies.image(for: photo(width: 8000, height: 1000), side: 224))
        #expect(image.width >= 672 && image.height == 84)
    }

    @Test func aCopyWrittenInTheSecondOfTheEditIsNotRead() throws {
        let copies = try copies()
        // The signature keeps the edit to the second: 12:00:00.8 is recorded as 12:00:00.
        let edit = Date(timeIntervalSince1970: 1_700_000_000.8)
        let asset = photo(editedAt: edit)
        // Written at .2, before the edit, yet after the recorded second.
        try write(.small, in: copies, width: 360, height: 270, written: Date(timeIntervalSince1970: 1_700_000_000.2))
        #expect(copies.image(for: asset, side: 224) == nil)
        try write(.small, in: copies, width: 360, height: 270, written: Date(timeIntervalSince1970: 1_700_000_000.9))
        #expect(copies.image(for: asset, side: 224) == nil)
        try write(.small, in: copies, width: 360, height: 270, written: Date(timeIntervalSince1970: 1_700_000_001))
        #expect(copies.image(for: asset, side: 224) != nil)
    }

    @Test func aCopyWrittenBeforeTheLastEditIsNotRead() throws {
        let copies = try copies()
        let edit = Date(timeIntervalSince1970: 1_700_000_000)
        try write(.large, in: copies, width: 1024, height: 768, written: edit.addingTimeInterval(-60))
        #expect(copies.image(for: photo(editedAt: edit), side: 224) == nil)
        // The same file serves the photo as it was before the edit, and after Photos rewrites it.
        #expect(copies.image(for: photo(), side: 224) != nil)
        try write(.large, in: copies, width: 1024, height: 768, written: edit.addingTimeInterval(60))
        #expect(copies.image(for: photo(editedAt: edit), side: 224) != nil)
    }

    @Test func measuringOneKindReadsNoOther() throws {
        let copies = try copies(only: .small)
        try write(.large, in: copies, width: 1024, height: 768, color: blue)
        #expect(copies.image(for: photo(), side: 224) == nil)
        try write(.small, in: copies, width: 360, height: 270, color: red)
        #expect(try !isBlue(try #require(copies.image(for: photo(), side: 224))))
    }

    @Test func whatCannotBeReadAnswersNothingSoPhotoKitLoadsIt() throws {
        // No folder of copies at all: no Full Disk Access, or a layout this does not know.
        #expect(PhotoLibraryCopies(library: temporaryURL("empty")) == nil)
        let copies = try copies()
        // No file for this photo.
        #expect(copies.image(for: photo(), side: 224) == nil)
        // A file that is not an image.
        let url = try #require(copies.url(for: id, .large))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not a picture".utf8).write(to: url)
        #expect(copies.image(for: photo(), side: 224) == nil)
        // A photo Photos lists without a size.
        #expect(copies.image(for: photo(width: 0, height: 0), side: 224) == nil)
    }
}
