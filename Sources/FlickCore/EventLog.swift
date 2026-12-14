import Foundation

/// Log timestamps with milliseconds (the 2 s undo rule needs better than whole seconds);
/// reading also accepts the older whole-second format.
public enum LogTime {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let whole = ISO8601DateFormatter()

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(fractional.string(from: date))
        }
        e.outputFormatting = [.sortedKeys]
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let date = fractional.date(from: s) ?? whole.date(from: s) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "bad date \(s)"))
        }
        return d
    }
}

/// Append-only JSONL log of every switch. Replayed at launch to rebuild the habit
/// model, and read by `Stats` to score predictions.
public final class EventLog: @unchecked Sendable {
    public let url: URL
    private let queue = DispatchQueue(label: "flick.eventlog")
    private let encoder = LogTime.encoder()

    public init(url: URL) {
        self.url = url
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
    }

    public func append(_ event: SwitchEvent) {
        guard var encoded = try? encoder.encode(event) else { return }
        encoded.append(0x0A)
        let line = encoded
        queue.async { [url] in
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(line)
                try? handle.close()
            } else {
                try? line.write(to: url)
            }
        }
    }

    /// Atomically rewrites the whole log (used for imported history, which is
    /// regenerated on each import rather than appended to).
    public func replaceAll(_ events: [SwitchEvent]) {
        var data = Data()
        for e in events {
            guard let line = try? encoder.encode(e) else { continue }
            data.append(line)
            data.append(0x0A)
        }
        queue.sync { [url] in try? data.write(to: url, options: .atomic) }
    }

    public func readAll() -> [SwitchEvent] {
        queue.sync {
            guard let data = try? Data(contentsOf: url) else { return [] }
            return Self.decode(data)
        }
    }

    static func decode(_ data: Data) -> [SwitchEvent] {
        let decoder = LogTime.decoder()
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(SwitchEvent.self, from: $0) }
    }
}

/// How well predictions are doing, against the Cmd-Tab (recency) baseline.
public struct Stats: Equatable, Sendable {
    /// Every logged switch, however it happened, where a prediction existed.
    public var scored = 0
    public var predictedTopHits = 0
    public var recencyTopHits = 0
    /// Switches made through our panel.
    public var switcherPicks = 0
    public var switcherTopPicks = 0
    /// Top picks followed by another switch within `undoWindow`: the guess was wrong.
    public var undoneTopPicks = 0

    /// A switch undone this fast means the destination was wrong (not a real visit).
    public static let undoWindow: TimeInterval = 2

    public init() {}

    public var predictedAccuracy: Double { scored == 0 ? 0 : Double(predictedTopHits) / Double(scored) }
    public var recencyAccuracy: Double { scored == 0 ? 0 : Double(recencyTopHits) / Double(scored) }

    public static func compute(_ events: [SwitchEvent]) -> Stats {
        var s = Stats()
        for (e, next) in zip(events, events.dropFirst()) where e.via == .switcher && e.rankOfPick == 0 {
            if next.time.timeIntervalSince(e.time) < undoWindow { s.undoneTopPicks += 1 }
        }
        for e in events {
            if let top = e.predictedTop {
                s.scored += 1
                if top == e.to { s.predictedTopHits += 1 }
                if e.recencyTop == e.to { s.recencyTopHits += 1 }
            }
            if e.via == .switcher {
                s.switcherPicks += 1
                if e.rankOfPick == 0 { s.switcherTopPicks += 1 }
            }
        }
        return s
    }
}

/// Append-only JSON-lines file for any Codable record, written off the main thread.
public final class JSONLWriter<T: Codable>: @unchecked Sendable {
    public let url: URL
    private let queue = DispatchQueue(label: "flick.jsonl")
    private let encoder = LogTime.encoder()

    public init(url: URL) {
        self.url = url
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    public func append(_ record: T) {
        guard var encoded = try? encoder.encode(record) else { return }
        encoded.append(0x0A)
        let line = encoded
        queue.async { [url] in
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(line)
                try? h.close()
            } else {
                try? line.write(to: url)
            }
        }
    }

    public static func readAll(_ url: URL) -> [T] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let d = LogTime.decoder()
        return data.split(separator: 0x0A).compactMap { try? d.decode(T.self, from: $0) }
    }
}
