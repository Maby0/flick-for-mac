import Foundation
import FlickCore
import SQLite3

// macOS app-usage history readers (Screen Time stores). Mac-only by nature, so they live
// outside FlickCore; the span → switch conversion and preview stay in the core.

// MARK: - knowledgeC.db (older store, SQLite)

public enum KnowledgeCReader {
    public static let defaultURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Knowledge/knowledgeC.db")

    public static func read(_ url: URL = defaultURL) -> SourceResult {
        var result = SourceResult(name: "knowledgeC.db /app/inFocus")
        guard FileManager.default.fileExists(atPath: url.path) else {
            result.diagnostics.append("not found")
            return result
        }
        // Copy the database with its WAL so we read committed-but-unmerged rows
        // without touching (or locking) the live file.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("flick-kc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            for suffix in ["", "-wal", "-shm"] {
                let src = URL(fileURLWithPath: url.path + suffix)
                if FileManager.default.fileExists(atPath: src.path) {
                    try FileManager.default.copyItem(at: src, to: tmp.appendingPathComponent("k.db" + suffix))
                }
            }
        } catch {
            result.diagnostics.append("copy failed: \(Self.describe(error))")
            return result
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(tmp.appendingPathComponent("k.db").path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            result.diagnostics.append("open failed")
            return result
        }
        defer { sqlite3_close(db) }

        let hasDeviceID = columns(db, table: "ZSOURCE").contains("ZDEVICEID")
        let base = "SELECT o.ZVALUESTRING, o.ZSTARTDATE FROM ZOBJECT o"
        let stream = "o.ZSTREAMNAME = '/app/inFocus' AND o.ZVALUESTRING IS NOT NULL"
        // Screen Time sync can put other devices' rows in the same table; local rows
        // have no device ID. If that filter finds nothing, fall back and say so.
        if hasDeviceID {
            result.spans = query(db, "\(base) LEFT JOIN ZSOURCE s ON o.ZSOURCE = s.Z_PK WHERE \(stream) AND s.ZDEVICEID IS NULL")
            result.diagnostics.append("local-device filter: \(result.spans.count) rows")
        }
        if result.spans.isEmpty {
            result.spans = query(db, "\(base) WHERE \(stream)")
            result.diagnostics.append("unfiltered: \(result.spans.count) rows")
        }
        return result
    }

    static func columns(_ db: OpaquePointer?, table: String) -> Set<String> {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table))", -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: Set<String> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let name = sqlite3_column_text(stmt, 1) { out.insert(String(cString: name)) }
        }
        return out
    }

    static func query(_ db: OpaquePointer?, _ sql: String) -> [FocusSpan] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [FocusSpan] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let text = sqlite3_column_text(stmt, 0) else { continue }
            out.append(FocusSpan(bundleID: String(cString: text),
                                 start: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, 1))))
        }
        return out
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        return "\(ns.domain) \(ns.code)"
    }
}

// MARK: - Biome App.InFocus (current store, SEGB files of protobuf records)

/// Biome's SEGB container and the App.InFocus protobuf schema are undocumented and
/// change between macOS releases, so this reader doesn't assume a layout. It scans
/// for protobuf string fields holding a bundle ID and pairs each with the nearest
/// plausible timestamp double. The diagnostics report what it saw structurally.
public enum BiomeReader {
    public static let defaultDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Biome/streams/restricted/App.InFocus/local")

    public static func read(_ dir: URL = defaultDir, now: Date = Date()) -> SourceResult {
        var result = SourceResult(name: "Biome App.InFocus")
        let fm = FileManager.default
        let files: [URL]
        do {
            files = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey])
                .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                .filter { !$0.lastPathComponent.hasPrefix(".") }
        } catch {
            result.diagnostics.append("list failed: \(KnowledgeCReader.describe(error))")
            return result
        }
        result.diagnostics.append("files: \(files.count)")

        var magics: [String: Int] = [:]
        var hits = 0, timed = 0
        var sampleStructure: String?
        for file in files {
            guard let data = try? Data(contentsOf: file) else { continue }
            magics[magic(data), default: 0] += 1
            let scan = scan(data, now: now)
            hits += scan.bundleHits
            timed += scan.spans.count
            result.spans += scan.spans
            if sampleStructure == nil, let s = scan.sampleStructure { sampleStructure = s }
        }
        result.diagnostics.append("container magic: " + magics.map { "\($0.key)×\($0.value)" }.sorted().joined(separator: ", "))
        result.diagnostics.append("bundle-ID string fields: \(hits), with a timestamp: \(timed)")
        if let sampleStructure { result.diagnostics.append("sample record fields: \(sampleStructure)") }
        return result
    }

    static func magic(_ data: Data) -> String {
        let segb = Data("SEGB".utf8)
        if data.count >= 4, data.prefix(4) == segb { return "SEGB@0" }
        if data.count >= 56, data.subdata(in: 52..<56) == segb { return "SEGB@52" }
        return data.isEmpty ? "empty" : "unknown"
    }

    struct Scan {
        var spans: [FocusSpan] = []
        var bundleHits = 0
        var sampleStructure: String?
    }

    /// Timestamps are Core Data (2001 epoch) seconds; accept 2015 → now + 1 day.
    static func plausibleDate(_ v: Double, now: Date) -> Date? {
        let lo = 4.5e8, hi = now.timeIntervalSinceReferenceDate + 86_400
        return (v >= lo && v <= hi) ? Date(timeIntervalSinceReferenceDate: v) : nil
    }

    static func scan(_ data: Data, now: Date) -> Scan {
        let bytes = [UInt8](data)
        var out = Scan()
        var seen: Set<String> = []
        var i = 0
        while i + 2 < bytes.count {
            // Protobuf length-delimited field with a 1-byte tag: (field << 3) | 2.
            guard bytes[i] & 0x07 == 2, bytes[i] >> 3 >= 1 else { i += 1; continue }
            let len = Int(bytes[i + 1])
            let start = i + 2
            guard len >= 5, len < 128, start + len <= bytes.count,
                  let id = bundleID(bytes[start..<start + len]) else { i += 1; continue }
            out.bundleHits += 1
            if let (date, _) = nearestDate(bytes, around: i, end: start + len, now: now) {
                let key = "\(id)|\(date.timeIntervalSinceReferenceDate)"
                if seen.insert(key).inserted { out.spans.append(FocusSpan(bundleID: id, start: date)) }
                if out.sampleStructure == nil { out.sampleStructure = structure(bytes, from: max(0, i - 24), to: min(bytes.count, start + len + 48)) }
            }
            i = start + len
        }
        return out
    }

    static func bundleID(_ slice: ArraySlice<UInt8>) -> String? {
        guard let first = slice.first, (65...90).contains(first) || (97...122).contains(first),
              slice.last != UInt8(ascii: "."),
              slice.contains(UInt8(ascii: ".")),
              slice.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                  || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") })
        else { return nil }
        return String(decoding: slice, as: UTF8.self)
    }

    /// Nearest little-endian double within 48 bytes of the field that is a plausible
    /// timestamp; ties prefer the one after the string (same record).
    static func nearestDate(_ b: [UInt8], around fieldStart: Int, end: Int, now: Date) -> (Date, Int)? {
        var best: (Date, Int)?
        func consider(_ o: Int) {
            guard o >= 0, o + 8 <= b.count else { return }
            var raw: UInt64 = 0
            for k in 0..<8 { raw |= UInt64(b[o + k]) << (8 * UInt64(k)) }
            guard let d = plausibleDate(Double(bitPattern: raw), now: now) else { return }
            let dist = o >= end ? o - end : fieldStart - o
            if best == nil || dist < best!.1 { best = (d, dist) }
        }
        for o in end..<min(b.count, end + 48) { consider(o) }
        for o in stride(from: fieldStart - 8, through: max(0, fieldStart - 48), by: -1) { consider(o) }
        return best
    }

    /// Field tags and wire types around a hit, with string contents replaced by
    /// their length, for diagnostics.
    static func structure(_ b: [UInt8], from: Int, to: Int) -> String {
        var parts: [String] = []
        var i = from
        while i < to, parts.count < 40 {
            let tag = b[i], field = tag >> 3, wire = tag & 0x07
            if tag == 0 {
                var j = i
                while j < to, b[j] == 0 { j += 1 }
                parts.append("00×\(j - i)"); i = j
                continue
            }
            switch wire {
            case 0 where field > 0:
                var j = i + 1
                while j < to, b[j] & 0x80 != 0 { j += 1 }
                parts.append("f\(field):varint"); i = j + 1
            case 1 where field > 0 && i + 9 <= to:
                parts.append("f\(field):fixed64"); i += 9
            case 2 where field > 0 && i + 1 < to && i + 2 + Int(b[i + 1]) <= to:
                parts.append("f\(field):bytes[\(b[i + 1])]"); i += 2 + Int(b[i + 1])
            case 5 where field > 0 && i + 5 <= to:
                parts.append("f\(field):fixed32"); i += 5
            default:
                parts.append(String(format: "%02x", tag)); i += 1
            }
        }
        return parts.joined(separator: " ")
    }
}
