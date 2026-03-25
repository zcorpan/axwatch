import Foundation
import AppKit
import ApplicationServices

final class FrontmostAXWatcher {
    private var observer: AXObserver?
    private var observedPID: pid_t?
    private var workspaceObserver: NSObjectProtocol?
    private var pollTimer: Timer?
    private var knownWindows: Set<String> = []

    private let ignoredBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp",
        "co.zeit.hyper",
        "net.kovidgoyal.kitty"
    ]

    private let notifications: [CFString] = [
        kAXApplicationActivatedNotification as CFString,
        kAXApplicationDeactivatedNotification as CFString,
        kAXApplicationHiddenNotification as CFString,
        kAXApplicationShownNotification as CFString,
        kAXMainWindowChangedNotification as CFString,
        kAXFocusedWindowChangedNotification as CFString,
        kAXFocusedUIElementChangedNotification as CFString,
        kAXWindowCreatedNotification as CFString,
        kAXCreatedNotification as CFString,
        kAXMovedNotification as CFString,
        kAXResizedNotification as CFString,
        kAXTitleChangedNotification as CFString,
        kAXUIElementDestroyedNotification as CFString,
        kAXValueChangedNotification as CFString,
        kAXSelectedChildrenChangedNotification as CFString,
        kAXSelectedTextChangedNotification as CFString,
        kAXRowCountChangedNotification as CFString,
        kAXSelectedRowsChangedNotification as CFString,
        kAXSelectedColumnsChangedNotification as CFString,
        kAXSelectedCellsChangedNotification as CFString,
        kAXUnitsChangedNotification as CFString,
        kAXSelectedChildrenMovedNotification as CFString,
        kAXAnnouncementRequestedNotification as CFString
    ]

    func start() {
        let options = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ] as CFDictionary

        guard AXIsProcessTrustedWithOptions(options) else {
            fputs("Accessibility permission not granted.\n", stderr)
            fputs("Enable it in System Settings > Privacy & Security > Accessibility, then re-run.\n", stderr)
            return
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.attachToFrontmostApp()
        }

        attachToFrontmostApp()
        RunLoop.current.run()
    }

    private func attachToFrontmostApp() {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            print("No frontmost app")
            return
        }

        let pid = app.processIdentifier
        guard observedPID != pid else { return }

        detachCurrentObserver()

        let bundleID = app.bundleIdentifier ?? "?"
        if ignoredBundleIDs.contains(bundleID) {
            print("Ignoring frontmost app: \(app.localizedName ?? "?") pid=\(pid) bundleID=\(bundleID)")
            return
        }

        observedPID = pid
        let appElement = AXUIElementCreateApplication(pid)

        let callback: AXObserverCallback = { _, element, notification, _ in
            logEvent(notification: notification as String, element: element)
        }

        var obs: AXObserver?
        let createErr = AXObserverCreate(pid, callback, &obs)
        guard createErr == .success, let obs else {
            print("AXObserverCreate failed for \(app.localizedName ?? "?") (\(pid)): \(createErr.rawValue)")
            startPolling(appElement: appElement)
            return
        }

        observer = obs
        CFRunLoopAddSource(
            CFRunLoopGetCurrent(),
            AXObserverGetRunLoopSource(obs),
            .defaultMode
        )

        print("Now observing frontmost app: \(app.localizedName ?? "?") pid=\(pid)")
        print("---- registering notifications ----")

        for notification in notifications {
            let err = AXObserverAddNotification(obs, appElement, notification, nil)
            let status = axErrorDescription(err)
            print("[register] \(notification): \(status)")
        }

        snapshotWindows(appElement: appElement, reason: "initial")
        startPolling(appElement: appElement)
    }

    private func detachCurrentObserver() {
        if let timer = pollTimer {
            timer.invalidate()
            pollTimer = nil
        }

        if let obs = observer {
            CFRunLoopRemoveSource(
                CFRunLoopGetCurrent(),
                AXObserverGetRunLoopSource(obs),
                .defaultMode
            )
        }

        observer = nil
        observedPID = nil
        knownWindows = []
    }

    private func startPolling(appElement: AXUIElement) {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.snapshotWindows(appElement: appElement, reason: "poll")
        }
    }

    private func snapshotWindows(appElement: AXUIElement, reason: String) {
        let windows = copyWindows(of: appElement)
        let fingerprints = Set(windows.map(windowFingerprint))

        let added = fingerprints.subtracting(knownWindows)
        let removed = knownWindows.subtracting(fingerprints)

        if !added.isEmpty || !removed.isEmpty {
            print("[window-diff][\(reason)] total=\(windows.count)")
            for item in added.sorted() {
                print("  + \(item)")
            }
            for item in removed.sorted() {
                print("  - \(item)")
            }
        }

        knownWindows = fingerprints
    }
}

private func copyWindows(of appElement: AXUIElement) -> [AXUIElement] {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
    guard err == .success, let arr = value as? [AXUIElement] else { return [] }
    return arr
}

private func windowFingerprint(_ element: AXUIElement) -> String {
    let title = copyStringAttribute(element, kAXTitleAttribute) ?? "-"
    let role = copyStringAttribute(element, kAXRoleAttribute) ?? "-"
    let subrole = copyStringAttribute(element, kAXSubroleAttribute) ?? "-"
    let pos = copyCGPointAttribute(element, kAXPositionAttribute).map { "{\($0.x),\($0.y)}" } ?? "{?,?}"
    let size = copyCGSizeAttribute(element, kAXSizeAttribute).map { "{\($0.width)x\($0.height)}" } ?? "{?x?}"
    return "role=\(role) subrole=\(subrole) title=\(title) pos=\(pos) size=\(size)"
}

private func logEvent(notification: String, element: AXUIElement) {
    let role = copyStringAttribute(element, kAXRoleAttribute) ?? "-"
    let subrole = copyStringAttribute(element, kAXSubroleAttribute) ?? "-"
    let title = copyStringAttribute(element, kAXTitleAttribute) ?? "-"
    let desc = copyStringAttribute(element, kAXDescriptionAttribute) ?? "-"
    let identifier = copyStringAttribute(element, kAXIdentifierAttribute) ?? "-"
    let value = copyAnyAttribute(element, kAXValueAttribute).map(stringify) ?? "-"
    let position = copyCGPointAttribute(element, kAXPositionAttribute).map { "{\($0.x), \($0.y)}" } ?? "-"
    let size = copyCGSizeAttribute(element, kAXSizeAttribute).map { "{\($0.width), \($0.height)}" } ?? "-"

    let ts = ISO8601DateFormatter().string(from: Date())

    print("""
    [\(ts)] AX notification: \(notification)
      role=\(role)
      subrole=\(subrole)
      title=\(title)
      description=\(desc)
      identifier=\(identifier)
      value=\(value)
      position=\(position)
      size=\(size)
    """)
}

private func copyStringAttribute(_ element: AXUIElement, _ attr: String) -> String? {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
    guard err == .success else { return nil }
    return value as? String
}

private func copyAnyAttribute(_ element: AXUIElement, _ attr: String) -> Any? {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
    guard err == .success else { return nil }
    return value
}

private func copyCGPointAttribute(_ element: AXUIElement, _ attr: String) -> CGPoint? {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
    guard err == .success, let axValue = value else { return nil }
    guard CFGetTypeID(axValue) == AXValueGetTypeID() else { return nil }

    let ax = unsafeBitCast(axValue, to: AXValue.self)
    guard AXValueGetType(ax) == .cgPoint else { return nil }

    var point = CGPoint.zero
    return AXValueGetValue(ax, .cgPoint, &point) ? point : nil
}

private func copyCGSizeAttribute(_ element: AXUIElement, _ attr: String) -> CGSize? {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
    guard err == .success, let axValue = value else { return nil }
    guard CFGetTypeID(axValue) == AXValueGetTypeID() else { return nil }

    let ax = unsafeBitCast(axValue, to: AXValue.self)
    guard AXValueGetType(ax) == .cgSize else { return nil }

    var size = CGSize.zero
    return AXValueGetValue(ax, .cgSize, &size) ? size : nil
}

private func stringify(_ value: Any) -> String {
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    if CFGetTypeID(value as CFTypeRef) == AXValueGetTypeID() {
        return "<AXValue>"
    }
    return String(describing: value)
}


private func setupLogging() {
    let fm = FileManager.default
    let logsDir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs", isDirectory: true)
    let logURL = logsDir.appendingPathComponent("axwatch.log")

    do {
        try fm.createDirectory(at: logsDir, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: logURL.path) {
            fm.createFile(atPath: logURL.path, contents: nil)
        }
        freopen(logURL.path, "a", stdout)
        freopen(logURL.path, "a", stderr)
        print("")
        print("==== axwatch started \(ISO8601DateFormatter().string(from: Date())) ====")
        fflush(stdout)
    } catch {
        fputs("Failed to set up log file at \(logURL.path): \(error)\n", stderr)
    }
}


private func axErrorDescription(_ err: AXError) -> String {
    switch err {
    case .success: return "success"
    case .failure: return "failure"
    case .illegalArgument: return "illegalArgument"
    case .invalidUIElement: return "invalidUIElement"
    case .invalidUIElementObserver: return "invalidUIElementObserver"
    case .cannotComplete: return "cannotComplete"
    case .attributeUnsupported: return "attributeUnsupported"
    case .actionUnsupported: return "actionUnsupported"
    case .notificationUnsupported: return "notificationUnsupported"
    case .notImplemented: return "notImplemented"
    case .notificationAlreadyRegistered: return "notificationAlreadyRegistered"
    case .notificationNotRegistered: return "notificationNotRegistered"
    case .apiDisabled: return "apiDisabled"
    case .noValue: return "noValue"
    case .parameterizedAttributeUnsupported: return "parameterizedAttributeUnsupported"
    case .notEnoughPrecision: return "notEnoughPrecision"
    @unknown default: return "unknown(\(err.rawValue))"
    }
}

setupLogging()
let watcher = FrontmostAXWatcher()
watcher.start()
