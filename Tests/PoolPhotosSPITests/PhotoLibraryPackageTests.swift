import Foundation
@testable import PoolPhotosSPI
import PoolSources
import SQLite3
import SwiftMacros
import Testing

/// A made-up library package in the temp folder, not in Pictures; nothing here reads Photos.
@Suite struct PhotoLibraryPackageTests {
    let library = temporaryURL("Elsewhere").appending(path: "Other Name.photoslibrary")

    @Test func theDatabaseIsInsideTheLibraryPackageWhereverThePackageIs() {
        let database = PhotoLibraryPackage.database(in: library)
        #expect(database.path.hasPrefix(library.path + "/"))
        #expect(database.pathExtension == "sqlite")
    }

    @Test(arguments: ["UTF-8", "UTF-16"])
    func thePeopleNamedInALibraryOutsidePicturesAreRead(encoding: String) throws {
        try writeDatabase(encoding: encoding)

        #expect(MacPhotoLibraryInternals.readsPeopleDatabase(inLibrary: library))
        let faces = try #require(MacPhotoLibraryInternals.namedFaces(inLibrary: library))
        #expect(Set(faces) == [
            NamedFace(person: "person-named", name: "Named Person", isOwner: false, photo: "asset-1/L0/001", x: 0.25, y: 0.75),
            NamedFace(person: "person-owner", name: "me", isOwner: true, photo: "asset-1/L0/001", x: 0.5, y: 0.5),
            NamedFace(person: "person-nul", name: "Split\u{0}Name", isOwner: false, photo: "asset-1/L0/001", x: 0.6, y: 0.6),
        ])
    }

    @Test func aLibraryWithoutADatabaseHasNoPeople() throws {
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)

        #expect(!MacPhotoLibraryInternals.readsPeopleDatabase(inLibrary: library))
        #expect(MacPhotoLibraryInternals.namedFaces(inLibrary: library) == [])
    }

    /// The three tables the read joins, with only the columns it reads: a named person, the owner, a
    /// person nobody named, one whose name holds a NUL, a hidden face and a face on a photo in the trash.
    private func writeDatabase(encoding: String) throws {
        let url = PhotoLibraryPackage.database(in: library)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        try #require(sqlite3_open(url.path, &database) == SQLITE_OK)
        try #require(sqlite3_exec(database, "PRAGMA encoding = '\(encoding)'", nil, nil, nil) == SQLITE_OK)
        // Photos' private schema, kept out of the test binary's strings as the reader keeps it.
        let schema: String = #Obfuscate("""
            CREATE TABLE ZPERSON (Z_PK INTEGER PRIMARY KEY, ZPERSONUUID TEXT, ZFULLNAME TEXT, ZDISPLAYNAME TEXT, ZISMECONFIDENCE REAL);
            CREATE TABLE ZASSET (Z_PK INTEGER PRIMARY KEY, ZUUID TEXT, ZTRASHEDSTATE INTEGER);
            CREATE TABLE ZDETECTEDFACE (
                Z_PK INTEGER PRIMARY KEY, ZPERSONFORFACE INTEGER, ZASSETFORFACE INTEGER, ZHIDDEN INTEGER, ZCENTERX REAL, ZCENTERY REAL);
            INSERT INTO ZPERSON VALUES (1, 'person-named', 'Named Person', NULL, 0), (2, 'person-owner', '', '', 1), (3, 'person-unnamed', NULL, '', 0),
                (4, 'person-nul', 'Split' || char(0) || 'Name', NULL, 0);
            INSERT INTO ZASSET VALUES (1, 'asset-1', 0), (2, 'asset-trashed', 1);
            INSERT INTO ZDETECTEDFACE VALUES
                (1, 1, 1, 0, 0.25, 0.75), (2, 2, 1, NULL, 0.5, 0.5), (3, 3, 1, 0, 0.1, 0.1), (4, 1, 1, 1, 0.9, 0.9), (5, 1, 2, 0, 0.4, 0.4), (6, 4, 1, 0, 0.6, 0.6);
            """)
        try #require(sqlite3_exec(database, schema, nil, nil, nil) == SQLITE_OK)
    }
}
