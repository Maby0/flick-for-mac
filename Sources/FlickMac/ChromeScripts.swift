import Foundation
import FlickCore

/// AppleScript for Chrome's tabs (macOS only; on Windows a browser extension
/// replaces this). Tab parsing and matching stay in FlickCore (`WebApps`).
public enum ChromeScripts {
    /// AppleScript condition on `u` with the same meaning as `hostMatches`: Chrome
    /// always shows a "/" after the host, so "://host/" or ".host/" pins the host
    /// exactly (not sponsorcx.com, not x.com.example.org).
    static func hostTest(_ hosts: [String]) -> String {
        hosts.flatMap { h in
            ["u contains \(string("://\(h)/"))", "u contains \(string(".\(h)/"))"]
        }.joined(separator: " or ")
    }

    /// Chrome script listing only tabs whose URL matches one of `hosts`, so unrelated
    /// tab titles never leave Chrome. Returns "" if Chrome isn't running (it must not
    /// be launched by a poll).
    public static func list(hosts: [String]) -> String {
        let test = hostTest(hosts)
        return """
        if application id "com.google.Chrome" is not running then return ""
        tell application id "com.google.Chrome"
            set RS to character id 30
            set US to character id 31
            set out to ""
            set wids to id of every window
            set allURLs to URL of every tab of every window
            set allTitles to title of every tab of every window
            set actives to active tab index of every window
            set visibles to visible of every window
            set allBounds to bounds of every window
            repeat with wi from 1 to count of wids
                set b to item wi of allBounds
                if item wi of visibles then
                    set wv to "1"
                else
                    set wv to "0"
                end if
                set out to out & "W" & US & ((item wi of wids) as text) & US & (wi as text) & US & wv & US & ((item 1 of b) as text) & "," & ((item 2 of b) as text) & "," & ((item 3 of b) as text) & "," & ((item 4 of b) as text) & RS
                set urls to item wi of allURLs
                set titles to item wi of allTitles
                set act to item wi of actives
                if item wi of visibles then
                    set vis to "1"
                else
                    set vis to "0"
                end if
                repeat with ti from 1 to count of urls
                    set u to item ti of urls
                    if \(test) then
                        if ti is act then
                            set isAct to "1"
                        else
                            set isAct to "0"
                        end if
                        set out to out & ((item wi of wids) as text) & US & (ti as text) & US & isAct & US & (wi as text) & US & vis & US & u & US & (item ti of titles) & RS
                    end if
                end repeat
            end repeat
            return out
        end tell
        """
    }

    /// Note Chrome's window `id` is *text* in its scripting dictionary: comparing it to a
    /// number never matched, so every jump fell through to "any tab on the host" (the
    /// same tab every time with two YouTube tabs; found 2026-09-25).
    ///
    /// Chrome script that brings the tab forward: the exact URL in the same window if
    /// it's still there (tabs may have moved since the last poll), else any tab on the
    /// same host.
    public static func activate(_ tab: WebAppTab) -> String {
        let url = string(tab.tab.url)
        let hosts = tab.rule.path.map { path in
            tab.rule.hosts.flatMap { h in
                ["u contains \(string("://\(h)\(path)"))", "u contains \(string(".\(h)\(path)"))"]
            }.joined(separator: " or ")
        } ?? hostTest(tab.rule.hosts)
        return """
        tell application id "com.google.Chrome"
            repeat with w in windows
                if ((id of w) as text) is \(string(String(tab.tab.windowID))) then
                    set urls to URL of every tab of w
                    repeat with i from 1 to count of urls
                        if item i of urls is \(url) then
                            if not (visible of w) then set visible of w to true
                            set active tab index of w to i
                            set index of w to 1
                            activate
                            return "exact"
                        end if
                    end repeat
                end if
            end repeat
            repeat with w in windows
                set urls to URL of every tab of w
                repeat with i from 1 to count of urls
                    set u to item i of urls
                    if \(hosts) then
                        if not (visible of w) then set visible of w to true
                        set active tab index of w to i
                        set index of w to 1
                        activate
                        return "host"
                    end if
                end repeat
            end repeat
            return "missing"
        end tell
        """
    }

    static func string(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
