import Foundation
import SQLite3
import FlickCore

/// WhatsApp for Mac keeps every chat in a local SQLite database (ChatStorage.sqlite in its
/// group container). Reading it needs Full Disk Access (Flick has it for the history import).
enum WhatsAppDB {
    static var url: URL? {
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Group Containers")
        let candidates = ["group.net.whatsapp.WhatsApp.shared", "group.net.whatsapp.WhatsAppSMB.shared"]
        return candidates.map { base.appendingPathComponent($0).appendingPathComponent("ChatStorage.sqlite") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    struct Chat {
        let name: String
        /// Digits of the phone number for one-to-one chats with a phone id (opens via
        /// whatsapp://send?phone=); nil for groups and private "@lid" ids.
        let phone: String?
        let isGroup: Bool
        let lastMessage: Date?
    }

    /// Opens the live database read-only for one short read, then closes it. SQLite is
    /// built for concurrent readers alongside a writer (WhatsApp), so nothing is copied:
    /// the file is 140+ MB, too big to copy on every refresh.
    static func read<T>(_ body: (OpaquePointer?) -> T) -> T? {
        guard let url else { return nil }
        var db: OpaquePointer?
        let uri = "file:\(url.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? url.path)?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            Debug.log("whatsapp db: open failed")
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)
        return body(db)
    }

    /// Last change to the database (file or its write-ahead log), to skip unchanged reads.
    static var modified: Date? {
        guard let url else { return nil }
        let dates = ["", "-wal"].compactMap {
            try? FileManager.default.attributesOfItem(atPath: url.path + $0)[.modificationDate] as? Date
        }
        return dates.max()
    }

    /// All chats with a name: one-to-one and groups, newest first. Names, ids and dates only.
    static func chats() -> [Chat] {
        read { db -> [Chat] in
            var stmt: OpaquePointer?
            let sql = """
                SELECT ZPARTNERNAME, ZCONTACTJID, ZSESSIONTYPE, ZLASTMESSAGEDATE FROM ZWACHATSESSION
                WHERE ZPARTNERNAME IS NOT NULL AND ZPARTNERNAME != '' AND ZHIDDEN = 0 AND ZREMOVED = 0
                  AND ZSESSIONTYPE IN (0, 1)
                ORDER BY ZLASTMESSAGEDATE DESC
                """
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            var out: [Chat] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let n = sqlite3_column_text(stmt, 0) else { continue }
                let jid = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                let phone = jid.hasSuffix("@s.whatsapp.net") ? String(jid.prefix { $0.isNumber }) : nil
                let date = sqlite3_column_type(stmt, 3) == SQLITE_NULL ? nil
                    : Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, 3))
                out.append(Chat(name: String(cString: n).trimmingCharacters(in: .whitespacesAndNewlines),
                                phone: phone?.isEmpty == false ? phone : nil,
                                isGroup: sqlite3_column_int(stmt, 2) == 1, lastMessage: date))
            }
            return out
        } ?? []
    }

    /// Your own WhatsApp ids (phone digits / private "lid"), to spot @-mentions of you.
    /// Best source: the group-member rows your own messages point to. Fallback: the member
    /// present in the most groups. Cached; only counts are ever logged.
    private static var cachedOwnIDs: [String]?
    static func ownIDs(_ db: OpaquePointer?) -> [String] {
        if let cachedOwnIDs { return cachedOwnIDs }
        func column(_ sql: String) -> [(String, Int)] {
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(st) }
            var out: [(String, Int)] = []
            while sqlite3_step(st) == SQLITE_ROW {
                if let t = sqlite3_column_text(st, 0) { out.append((String(cString: t), Int(sqlite3_column_int(st, 1)))) }
            }
            return out
        }
        var jids = column("""
            SELECT gm.ZMEMBERJID, COUNT(*) FROM ZWAMESSAGE m JOIN ZWAGROUPMEMBER gm ON m.ZGROUPMEMBER = gm.Z_PK
            WHERE m.ZISFROMME = 1 AND gm.ZMEMBERJID IS NOT NULL GROUP BY 1 ORDER BY 2 DESC LIMIT 3
            """).map(\.0)
        var how = "own messages"
        if jids.isEmpty {
            let top = column("""
                SELECT ZMEMBERJID, COUNT(DISTINCT ZCHATSESSION) FROM ZWAGROUPMEMBER WHERE ZMEMBERJID IS NOT NULL
                GROUP BY 1 ORDER BY 2 DESC LIMIT 3
                """)
            let best = top.first?.1 ?? 0
            jids = top.filter { $0.1 >= max(10, best * 6 / 10) }.map(\.0)
            how = "most groups"
        }
        let ids = jids.map { String($0.prefix { $0 != "@" }) }.filter { !$0.isEmpty }
        Debug.log("whatsapp: \(ids.count) own id(s) found via \(how)")
        cachedOwnIDs = ids
        return ids
    }

    /// Groups where an unread message from the last week mentions you (by @-mention or your
    /// first name). The mentioning message is analysed on the Mac only.
    static func groupMentions(_ db: OpaquePointer?, now: Date) -> [FlickCore.Suggestions.Conversation] {
        let ids = ownIDs(db)
        let firstName = NSFullUserName().split(separator: " ").first.map(String.init)
        var groups: [(pk: Int64, name: String, unread: Int)] = []
        var st: OpaquePointer?
        let sql = """
            SELECT Z_PK, ZPARTNERNAME, ZUNREADCOUNT FROM ZWACHATSESSION
            WHERE ZSESSIONTYPE = 1 AND ZHIDDEN = 0 AND ZREMOVED = 0 AND ZARCHIVED = 0 AND ZUNREADCOUNT > 0
              AND ZPARTNERNAME IS NOT NULL AND ZPARTNERNAME != '' AND ZLASTMESSAGEDATE > ?
            ORDER BY ZLASTMESSAGEDATE DESC LIMIT 30
            """
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_double(st, 1, now.addingTimeInterval(-FlickCore.Suggestions.unreadWindow).timeIntervalSinceReferenceDate)
        while sqlite3_step(st) == SQLITE_ROW {
            groups.append((sqlite3_column_int64(st, 0), String(cString: sqlite3_column_text(st, 1)), Int(sqlite3_column_int(st, 2))))
        }
        sqlite3_finalize(st)
        var out: [FlickCore.Suggestions.Conversation] = []
        for g in groups {
            // Only the unread messages (the newest `unread` incoming ones), newest first.
            var m: OpaquePointer?
            guard sqlite3_prepare_v2(db, """
                SELECT ZMESSAGEDATE, ZTEXT FROM ZWAMESSAGE WHERE ZCHATSESSION = ? AND ZISFROMME = 0
                ORDER BY ZMESSAGEDATE DESC LIMIT ?
                """, -1, &m, nil) == SQLITE_OK else { continue }
            sqlite3_bind_int64(m, 1, g.pk)
            sqlite3_bind_int(m, 2, Int32(min(g.unread, 100)))
            while sqlite3_step(m) == SQLITE_ROW {
                let text = sqlite3_column_text(m, 1).map { String(cString: $0) } ?? ""
                guard FlickCore.Suggestions.mentions(text, ids: ids, firstName: firstName) else { continue }
                var c = FlickCore.Suggestions.Conversation(
                    name: g.name.trimmingCharacters(in: .whitespacesAndNewlines), phone: nil, appName: "WhatsApp",
                    appID: WhatsAppDriver.bundleID, lastFromMe: false, lastIncomingText: text,
                    lastAt: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(m, 0)),
                    messagesLast30Days: 0, medianReplyMinutes: nil, unread: g.unread)
                c.isGroup = true
                out.append(c)
                break
            }
            sqlite3_finalize(m)
        }
        return out
    }

    /// One-to-one chats with a message in the last `window`, for "Reply to …" suggestions:
    /// who spoke last, the last incoming text (analysed on the Mac, never sent anywhere),
    /// how often you talk and how fast you usually reply. At most 30 chats.
    static func recentConversations(now: Date, window: TimeInterval) -> [FlickCore.Suggestions.Conversation] {
        read { db -> [FlickCore.Suggestions.Conversation] in
            func query(_ sql: String, _ bind: (OpaquePointer?) -> Void, _ row: (OpaquePointer?) -> Void) {
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
                defer { sqlite3_finalize(stmt) }
                bind(stmt)
                while sqlite3_step(stmt) == SQLITE_ROW { row(stmt) }
            }
            // Recent chats (reply window), plus chats with unread messages from the past week.
            var sessions: [(pk: Int64, name: String, jid: String, unread: Int)] = []
            query("""
                SELECT Z_PK, ZPARTNERNAME, ZCONTACTJID, ZUNREADCOUNT FROM ZWACHATSESSION
                WHERE ZSESSIONTYPE = 0 AND ZHIDDEN = 0 AND ZREMOVED = 0 AND ZARCHIVED = 0
                  AND ZPARTNERNAME IS NOT NULL AND ZPARTNERNAME != ''
                  AND (ZLASTMESSAGEDATE > ? OR (ZUNREADCOUNT > 0 AND ZLASTMESSAGEDATE > ?))
                ORDER BY ZLASTMESSAGEDATE DESC LIMIT 40
                """, {
                    sqlite3_bind_double($0, 1, now.addingTimeInterval(-window).timeIntervalSinceReferenceDate)
                    sqlite3_bind_double($0, 2, now.addingTimeInterval(-FlickCore.Suggestions.unreadWindow).timeIntervalSinceReferenceDate)
                }) {
                sessions.append((sqlite3_column_int64($0, 0), String(cString: sqlite3_column_text($0, 1)),
                                 sqlite3_column_text($0, 2).map { String(cString: $0) } ?? "",
                                 Int(max(0, sqlite3_column_int($0, 3)))))
            }
            var out: [FlickCore.Suggestions.Conversation] = []
            for s in sessions {
                var messages: [(fromMe: Bool, at: Date, text: String)] = []
                query("""
                    SELECT ZISFROMME, ZMESSAGEDATE, ZTEXT FROM ZWAMESSAGE
                    WHERE ZCHATSESSION = ? AND ZMESSAGEDATE > ? ORDER BY ZMESSAGEDATE DESC LIMIT 600
                    """, {
                        sqlite3_bind_int64($0, 1, s.pk)
                        sqlite3_bind_double($0, 2, now.addingTimeInterval(-30 * 86400).timeIntervalSinceReferenceDate)
                    }) {
                    messages.append((sqlite3_column_int($0, 0) == 1,
                                     Date(timeIntervalSinceReferenceDate: sqlite3_column_double($0, 1)),
                                     sqlite3_column_text($0, 2).map { String(cString: $0) } ?? ""))
                }
                // Fetched newest first (a busy chat has more than the cap in 30 days, and
                // oldest-first dropped exactly the newest messages: Alex's unread ones).
                messages.reverse()
                guard let last = messages.last else { continue }
                // How long you usually take: first unanswered incoming → your next message.
                var delays: [Double] = []
                var waitingSince: Date?
                for m in messages {
                    if !m.fromMe { waitingSince = waitingSince ?? m.at }
                    else if let w = waitingSince { delays.append(m.at.timeIntervalSince(w) / 60); waitingSince = nil }
                }
                delays.sort()
                let median = delays.isEmpty ? nil : delays[delays.count / 2]
                // The last incoming run's text (they may have sent several in a row).
                let incomingRun = messages.reversed().prefix { !$0.fromMe }.reversed().map(\.text).joined(separator: "\n")
                let phone = s.jid.hasSuffix("@s.whatsapp.net") ? String(s.jid.prefix { $0.isNumber }) : nil
                out.append(FlickCore.Suggestions.Conversation(
                    name: s.name.trimmingCharacters(in: .whitespacesAndNewlines), phone: phone?.isEmpty == false ? phone : nil,
                    appName: "WhatsApp", appID: WhatsAppDriver.bundleID, lastFromMe: last.fromMe,
                    lastIncomingText: incomingRun, lastAt: last.at, messagesLast30Days: messages.count,
                    medianReplyMinutes: median, unread: s.unread))
            }
            return out + groupMentions(db, now: now)
        } ?? []
    }
}
