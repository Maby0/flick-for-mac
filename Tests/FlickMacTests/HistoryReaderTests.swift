import FlickCore
import SQLite3
import XCTest
@testable import FlickMac

final class HistoryReaderTests: XCTestCase {
    // Synthetic records in the shape the scanner expects: a bundle-ID string field
    // followed by a timestamp double field. This tests the scanner, not Apple's real
    // format; the preview diagnostics are how we check the real one.
    func record(_ id: String, _ ts: Double) -> [UInt8] {
        var r: [UInt8] = [0x08, 0x01]                            // f1 varint
        r += [0x12, UInt8(id.utf8.count)] + Array(id.utf8)       // f2 string
        r += [0x19] + withUnsafeBytes(of: ts.bitPattern.littleEndian, Array.init) // f3 double
        return r
    }

    func testBiomeScannerFindsBundleIDsAndTimes() throws {
        var file: [UInt8] = Array("SEGB".utf8) + [UInt8](repeating: 0, count: 28)
        file += record("com.tinyspeck.slackmacgap", 7.8e8) + [0, 0, 0, 0]
        file += record("com.google.Chrome", 7.8e8 + 30) + [0, 0]
        file += [0x12, 0x05] + Array("hello".utf8)             // not a bundle ID
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("flick-biome-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(file).write(to: dir.appendingPathComponent("123456"))

        let r = BiomeReader.read(dir, now: Date(timeIntervalSinceReferenceDate: 8e8))
        XCTAssertEqual(r.spans.map(\.bundleID), ["com.tinyspeck.slackmacgap", "com.google.Chrome"])
        XCTAssertEqual(r.spans.last?.start, Date(timeIntervalSinceReferenceDate: 7.8e8 + 30))
        XCTAssertTrue(r.diagnostics.contains("container magic: SEGB@0×1"))
        XCTAssertTrue(r.diagnostics.contains { $0.contains("f2:bytes[25]") && !$0.contains("slack") })
    }

    func testKnowledgeCReadsLocalFocusRows() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("flick-kc-test-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("knowledgeC.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        let sql = """
        CREATE TABLE ZSOURCE (Z_PK INTEGER PRIMARY KEY, ZDEVICEID TEXT);
        CREATE TABLE ZOBJECT (Z_PK INTEGER PRIMARY KEY, ZSTREAMNAME TEXT, ZVALUESTRING TEXT, ZSTARTDATE REAL, ZSOURCE INTEGER);
        INSERT INTO ZSOURCE VALUES (1, NULL), (2, 'iphone');
        INSERT INTO ZOBJECT VALUES (1, '/app/inFocus', 'com.a', 780000000, 1);
        INSERT INTO ZOBJECT VALUES (2, '/app/inFocus', 'com.b', 780000060, 1);
        INSERT INTO ZOBJECT VALUES (3, '/app/inFocus', 'com.phone', 780000090, 2);
        INSERT INTO ZOBJECT VALUES (4, '/app/usage', 'com.c', 780000120, 1);
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let r = KnowledgeCReader.read(url)
        XCTAssertEqual(r.spans.map(\.bundleID), ["com.a", "com.b"])
    }

}
