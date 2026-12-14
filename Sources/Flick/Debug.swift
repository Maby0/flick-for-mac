import AppKit
import ApplicationServices

/// Plain-text debug trail in ~/Library/Application Support/Flick/debug.log. For
/// diagnosing input problems (shortcut, tap, activation) on a real machine, where the
/// unified log isn't reliably readable.
enum Debug {
    static let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Flick/debug.log")
    private static let queue = DispatchQueue(label: "flick.debug")
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func log(_ message: String) {
        let line = "\(formatter.string(from: Date())) \(message)\n"
        queue.async {
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(Data(line.utf8))
                try? h.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }

    static func permissions() -> String {
        "AX=\(AXIsProcessTrusted()) listen=\(CGPreflightListenEventAccess()) post=\(CGPreflightPostEventAccess())"
    }
}
