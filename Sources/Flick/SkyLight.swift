import AppKit
import ApplicationServices

// Private WindowServer (SkyLight / CGS) calls, as used by AltTab
// (github.com/lwouis/alt-tab-macos, src/macos/api-wrappers/SkyLight.framework.swift) and
// yabai. Public APIs can't see or focus windows on other Spaces, including full-screen
// ones: Accessibility only lists the current Space's windows.

typealias CGSConnectionID = UInt32
typealias CGSSpaceID = UInt64

@_silgen_name("CGSMainConnectionID")
func CGSMainConnectionID() -> CGSConnectionID

/// Space IDs a window is on. mask 7 = all Spaces.
@_silgen_name("CGSCopySpacesForWindows")
func CGSCopySpacesForWindows(_ cid: CGSConnectionID, _ mask: Int, _ wids: CFArray) -> CFArray?

/// Per display: "Current Space" and "Spaces" (each with "id64" and "type"; 4 = full screen).
@_silgen_name("CGSCopyManagedDisplaySpaces")
func CGSCopyManagedDisplaySpaces(_ cid: CGSConnectionID) -> CFArray

// These two live only in the private SkyLight framework, so they're looked up at run
// time instead of linked: if a future macOS drops them, Flick falls back to public
// activation rather than failing to launch.
private let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

private typealias SetFrontProcessFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
private typealias PostEventRecordFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError

private let setFrontProcess: SetFrontProcessFn? = dlsym(skyLight, "_SLPSSetFrontProcessWithOptions")
    .map { unsafeBitCast($0, to: SetFrontProcessFn.self) }
private let postEventRecord: PostEventRecordFn? = dlsym(skyLight, "SLPSPostEventRecordTo")
    .map { unsafeBitCast($0, to: PostEventRecordFn.self) }

@_silgen_name("GetProcessForPID") @discardableResult
func GetProcessForPID(_ pid: pid_t, _ psn: UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

@_silgen_name("_AXUIElementGetWindow") @discardableResult
func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

/// An AX element from a raw remote token (pid, magic "coco", element id). The only way
/// to reach windows an app leaves out of kAXWindows, i.e. those on other Spaces.
@_silgen_name("_AXUIElementCreateWithRemoteToken")
func _AXUIElementCreateWithRemoteToken(_ data: CFData) -> Unmanaged<AXUIElement>?

enum SkyLight {
    static let connection = CGSMainConnectionID()

    /// Whether cross-Space focusing is available on this macOS.
    static var canFocusAcrossSpaces: Bool { setFrontProcess != nil && postEventRecord != nil }

    enum SpaceKind { case current, otherDesktop, fullScreen }

    /// Space ID → kind, from the WindowServer's own list.
    static func spaces() -> [CGSSpaceID: SpaceKind] {
        var out: [CGSSpaceID: SpaceKind] = [:]
        guard let displays = CGSCopyManagedDisplaySpaces(connection) as? [[String: Any]] else { return out }
        for d in displays {
            let current = (d["Current Space"] as? [String: Any])?["id64"] as? CGSSpaceID
            for s in d["Spaces"] as? [[String: Any]] ?? [] {
                guard let id = s["id64"] as? CGSSpaceID else { continue }
                out[id] = id == current ? .current : ((s["type"] as? Int) == 4 ? .fullScreen : .otherDesktop)
            }
        }
        return out
    }

    static func currentSpaceIDs() -> Set<CGSSpaceID> {
        guard let displays = CGSCopyManagedDisplaySpaces(connection) as? [[String: Any]] else { return [] }
        return Set(displays.compactMap { ($0["Current Space"] as? [String: Any])?["id64"] as? CGSSpaceID })
    }

    /// AltTab's brute force: walk AX element ids for `pid` until one is the AXWindow with
    /// this CGWindowID, within `budget` seconds. Ids are sparse, so it can miss (then nil).
    static func axWindow(pid: pid_t, wid: CGWindowID, budget: TimeInterval = 0.2) -> AXUIElement? {
        guard let token = CFDataCreateMutable(kCFAllocatorDefault, 20) else { return nil }
        CFDataSetLength(token, 20)
        guard let bytes = CFDataGetMutableBytePtr(token) else { return nil }
        memset(bytes, 0, 20)
        var p = pid
        memcpy(bytes, &p, 4)
        var magic = Int32(0x636f636f) // "coco"
        memcpy(bytes + 8, &magic, 4)
        let deadline = Date().addingTimeInterval(budget)
        var id: UInt64 = 0
        while Date() < deadline {
            var i = id
            memcpy(bytes + 12, &i, 8)
            id += 1
            guard let el = _AXUIElementCreateWithRemoteToken(token)?.takeRetainedValue() else { continue }
            AXUIElementSetMessagingTimeout(el, 0.05)
            var found: CGWindowID = 0
            guard _AXUIElementGetWindow(el, &found) == .success, found == wid,
                  (AX.attribute(el, kAXRoleAttribute) as String?) == (kAXWindowRole as String) else { continue }
            Debug.log("ax brute force: found window at element id \(id - 1)")
            return el
        }
        Debug.log("ax brute force: not found in \(Int(budget * 1000)) ms (\(id) ids)")
        return nil
    }

    static func spaceIDs(of wid: CGWindowID) -> [CGSSpaceID] {
        (CGSCopySpacesForWindows(connection, 7, [wid] as CFArray) as? [CGSSpaceID]) ?? []
    }

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        var wid: CGWindowID = 0
        return _AXUIElementGetWindow(element, &wid) == .success && wid != 0 ? wid : nil
    }

    /// Brings a window forward by its CGWindowID, switching to its Space (full-screen
    /// ones included): front the process at that window, then make it key with a
    /// synthetic WindowServer event aimed far outside the window, so no content is
    /// clicked. Ported from AltTab's `applyFocus` / `makeKeyWindow`.
    /// Returns false if the private calls aren't available (caller falls back).
    @discardableResult
    static func focus(wid: CGWindowID, pid: pid_t) -> Bool {
        guard let setFrontProcess, postEventRecord != nil else { return false }
        var psn = ProcessSerialNumber()
        GetProcessForPID(pid, &psn)
        _ = setFrontProcess(&psn, wid, 0x200) // user-generated
        makeKeyWindow(&psn, wid)
        return true
    }

    private static func makeKeyWindow(_ psn: inout ProcessSerialNumber, _ wid: CGWindowID) {
        var bytes = [UInt8](repeating: 0, count: 0x100) // record is 0xf8; extra zeroed per AltTab/yabai
        bytes.withUnsafeMutableBytes { raw in
            raw[0x04] = 0xf8                                  // record length
            raw[0x08] = 0x01                                  // left mouse down (down only, never a click)
            raw[0x3a] = 0x10                                  // undocumented flag, as yabai/Hammerspoon
            var point = CGPoint(x: 300_000, y: 300_000)       // far past any window's bottom-right
            withUnsafeBytes(of: &point) { raw.baseAddress!.advanced(by: 0x20).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
            var w = wid                                       // delivered to this window by id
            withUnsafeBytes(of: &w) { raw.baseAddress!.advanced(by: 0x3c).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        }
        bytes.withUnsafeMutableBufferPointer { _ = postEventRecord?(&psn, $0.baseAddress!) }
    }
}
