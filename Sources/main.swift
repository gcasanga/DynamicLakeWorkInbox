import AppKit
import ApplicationServices
import Foundation

// MARK: - Localization (EN / ES auto-detected from macOS locale)

enum L10n {
    static let isSpanish: Bool = {
        (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("es")
    }()

    static var inboxTitle: String { isSpanish ? "Bandeja" : "Inbox" }
    static var allCaughtUp: String { isSpanish ? "Sin mensajes pendientes" : "All caught up" }
    static var unread: String { isSpanish ? "sin leer" : "unread" }
    static var privacyOn: String { isSpanish ? "Privacidad activa" : "Privacy Lock On" }
    static var privacyOff: String { isSpanish ? "Vista previa activa" : "Hover Preview On" }
    static var clearPreviews: String { isSpanish ? "Borrar vista previa" : "Clear Previews" }
    static var open: String { isSpanish ? "Abrir" : "Open" }
    static var needsAccessibility: String {
        isSpanish
            ? "Activa Accesibilidad para DynamicLake en Ajustes"
            : "Enable Accessibility for DynamicLake in Settings"
    }
    static var newActivity: String { isSpanish ? "Nuevo aviso" : "New notification" }
}

// MARK: - Sources & State Models

enum InboxSource: String, CaseIterable {
    case outlook
    case teams
    case messages
    case gmail

    var displayName: String {
        switch self {
        case .outlook: return "Outlook"
        case .teams: return "Teams"
        case .messages: return L10n.isSpanish ? "Mensajes" : "Messages"
        case .gmail: return "Gmail"
        }
    }

    var systemImage: String {
        switch self {
        case .outlook: return "envelope.fill"
        case .teams: return "bubble.left.and.bubble.right.fill"
        case .messages: return "message.fill"
        case .gmail: return "envelope.badge.fill"
        }
    }

    var tint: String {
        switch self {
        case .outlook: return "blue"
        case .teams: return "indigo"
        case .messages: return "green"
        case .gmail: return "red"
        }
    }

    var bundleIdentifiers: [String] {
        switch self {
        case .outlook: return ["com.microsoft.Outlook"]
        case .teams: return ["com.microsoft.teams2", "com.microsoft.teams"]
        case .messages: return ["com.apple.MobileSMS"]
        case .gmail: return ["com.google.Chrome"]
        }
    }

    var dockNames: [String] {
        switch self {
        case .outlook: return ["Microsoft Outlook", "Outlook"]
        case .teams: return ["Microsoft Teams", "Microsoft Teams (work or school)", "Teams"]
        case .messages: return ["Messages", "Mensajes"]
        case .gmail: return ["Gmail"]
        }
    }
}

/// Strictly in-memory preview snippet captured from a live Notification Center banner.
/// Never written to disk, never logged, cleared automatically when unread count drops to 0.
struct InMemoryPreview: Equatable {
    let source: InboxSource
    let sender: String
    let subject: String
    let capturedAt: Date

    var formattedLine: String {
        let s = sender.trimmingCharacters(in: .whitespacesAndNewlines)
        let sub = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let joined: String
        if !s.isEmpty && !sub.isEmpty {
            joined = "\(s) — \(sub)"
        } else if !s.isEmpty {
            joined = s
        } else {
            joined = sub
        }
        if joined.count > 68 {
            return String(joined.prefix(65)) + "..."
        }
        return joined
    }
}

struct SourceStatus: Equatable {
    let source: InboxSource
    let unreadCount: Int
    let preview: InMemoryPreview?
}

struct InboxSnapshot: Equatable {
    let statuses: [SourceStatus]
    let latestSource: InboxSource?
    let accessibilityGranted: Bool
    let privacyLocked: Bool

    var totalUnread: Int {
        statuses.reduce(0) { $0 + $1.unreadCount }
    }

    var activeStatuses: [SourceStatus] {
        statuses.filter { $0.unreadCount > 0 }
    }

    var primaryStatus: SourceStatus? {
        if let latest = latestSource,
           let match = activeStatuses.first(where: { $0.source == latest }) {
            return match
        }
        return activeStatuses.first
    }
}

// MARK: - Settings

struct PluginSettings: Equatable {
    var enableOutlook: Bool = true
    var enableTeams: Bool = true
    var enableMessages: Bool = true
    var enableGmail: Bool = true
    var privacyMode: String = "Hover Preview"
    var sneakPeekOnNew: Bool = false
    var priority: String = "Normal"

    var isStrictPrivacy: Bool {
        let lower = privacyMode.lowercased()
        return lower.contains("strict") || lower.contains("solo contadores")
    }

    var apiPriority: String {
        let lower = priority.lowercased()
        return (lower == "low" || lower == "baja") ? "low" : "normal"
    }

    func isEnabled(_ source: InboxSource) -> Bool {
        switch source {
        case .outlook: return enableOutlook
        case .teams: return enableTeams
        case .messages: return enableMessages
        case .gmail: return enableGmail
        }
    }
}

final class SettingsStore {
    private let settingsPath: String?
    private var lastMtime: Date?
    private(set) var current: PluginSettings

    init() {
        self.settingsPath = ProcessInfo.processInfo.environment["DYNAMICLAKE_PLUGIN_SETTINGS_PATH"]
        self.current = SettingsStore.readFromEnv()
        _ = reloadIfChanged()
    }

    private static func boolEnv(_ env: [String: String], _ key: String, default def: Bool) -> Bool {
        guard let v = env[key] else { return def }
        return v == "1" || v.lowercased() == "true"
    }

    private static func readFromEnv() -> PluginSettings {
        let env = ProcessInfo.processInfo.environment
        var s = PluginSettings()
        s.enableOutlook = boolEnv(env, "DYNAMICLAKE_SETTING_ENABLE_OUTLOOK", default: true)
        s.enableTeams = boolEnv(env, "DYNAMICLAKE_SETTING_ENABLE_TEAMS", default: true)
        s.enableMessages = boolEnv(env, "DYNAMICLAKE_SETTING_ENABLE_MESSAGES", default: true)
        s.enableGmail = boolEnv(env, "DYNAMICLAKE_SETTING_ENABLE_GMAIL", default: true)
        if let pm = env["DYNAMICLAKE_SETTING_PRIVACY_MODE"], !pm.isEmpty { s.privacyMode = pm }
        s.sneakPeekOnNew = boolEnv(env, "DYNAMICLAKE_SETTING_SNEAK_PEEK_ON_NEW", default: false)
        if let p = env["DYNAMICLAKE_SETTING_PRIORITY"], !p.isEmpty { s.priority = p }
        return s
    }

    @discardableResult
    func reloadIfChanged() -> Bool {
        guard let path = settingsPath, !path.isEmpty else { return false }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mtime = attrs[.modificationDate] as? Date else { return false }
        if let last = lastMtime, last == mtime { return false }
        lastMtime = mtime

        guard let data = FileManager.default.contents(atPath: path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let values = root["values"] as? [String: Any] else { return false }

        var updated = current
        if let v = values["enableOutlook"] as? Bool { updated.enableOutlook = v }
        if let v = values["enableTeams"] as? Bool { updated.enableTeams = v }
        if let v = values["enableMessages"] as? Bool { updated.enableMessages = v }
        if let v = values["enableGmail"] as? Bool { updated.enableGmail = v }
        if let v = values["privacyMode"] as? String { updated.privacyMode = v }
        if let v = values["sneakPeekOnNew"] as? Bool { updated.sneakPeekOnNew = v }
        if let v = values["priority"] as? String { updated.priority = v }

        if updated != current {
            current = updated
            return true
        }
        return false
    }
}

// MARK: - Accessibility Readers (Dock Badges + Live Notification Banner Previews)

enum AXHelpers {
    static func copyAttribute(_ element: AXUIElement, _ attr: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
        guard err == .success else { return nil }
        return value
    }

    static func stringAttribute(_ element: AXUIElement, _ attr: String) -> String? {
        return copyAttribute(element, attr) as? String
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        return (copyAttribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }
}

enum DockBadgeReader {
    /// Reads unread badge counts from the macOS Dock via Accessibility (AXStatusLabel).
    /// Never accesses private databases, emails, or credentials.
    static func readBadges() -> [InboxSource: Int] {
        var result: [InboxSource: Int] = [:]
        guard AXIsProcessTrusted() else { return result }

        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return result
        }

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        let topChildren = AXHelpers.children(dockElement)
        for child in topChildren {
            guard AXHelpers.stringAttribute(child, kAXRoleAttribute) == kAXListRole else { continue }
            for item in AXHelpers.children(child) {
                guard let title = AXHelpers.stringAttribute(item, kAXTitleAttribute) else { continue }
                guard let statusLabel = AXHelpers.stringAttribute(item, "AXStatusLabel"),
                      !statusLabel.isEmpty else { continue }

                let count = parseBadgeCount(statusLabel)
                guard count > 0 else { continue }

                let lowerTitle = title.lowercased()
                for source in InboxSource.allCases {
                    if source.dockNames.contains(where: { lowerTitle == $0.lowercased() || lowerTitle.contains($0.lowercased()) }) {
                        result[source] = max(result[source] ?? 0, count)
                    }
                }
            }
        }
        return result
    }

    private static func parseBadgeCount(_ label: String) -> Int {
        // Handles "3", "12", "99+", "•" (treats dot/non-empty indicator as 1)
        let digits = label.filter { $0.isNumber }
        if let n = Int(digits), n > 0 {
            return n
        }
        return label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : 1
    }
}

enum ChromeGmailReader {
    /// Reads Gmail unread count from Google Chrome via Accessibility (window titles + tab titles),
    /// requiring NO AppleScript Automation prompt, NO credentials, NO network, and NO disk access.
    static func readUnreadCount() -> Int {
        guard AXIsProcessTrusted() else { return 0 }
        guard let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").first else {
            return 0
        }

        let appEl = AXUIElementCreateApplication(chrome.processIdentifier)
        guard let windows = AXHelpers.copyAttribute(appEl, kAXWindowsAttribute) as? [AXUIElement] else {
            return 0
        }

        var maxCount = 0
        for win in windows {
            if let winTitle = AXHelpers.stringAttribute(win, kAXTitleAttribute),
               isGmailTitle(winTitle) {
                maxCount = max(maxCount, parseGmailTabTitle(winTitle))
            }
            var tabTitles: [String] = []
            collectTabTitles(from: win, depth: 0, maxDepth: 6, into: &tabTitles)
            for t in tabTitles where isGmailTitle(t) {
                maxCount = max(maxCount, parseGmailTabTitle(t))
            }
        }
        return maxCount
    }

    private static func isGmailTitle(_ title: String) -> Bool {
        let lower = title.lowercased()
        return lower.contains("gmail") || lower.contains("mail.google.com")
    }

    private static func collectTabTitles(from el: AXUIElement, depth: Int, maxDepth: Int, into titles: inout [String]) {
        guard depth <= maxDepth else { return }
        let role = AXHelpers.stringAttribute(el, kAXRoleAttribute) ?? ""
        if role == "AXRadioButton" || role == "AXTabButton" {
            if let title = AXHelpers.stringAttribute(el, kAXTitleAttribute), !title.isEmpty {
                titles.append(title)
            }
            return
        }
        for child in AXHelpers.children(el) {
            collectTabTitles(from: child, depth: depth + 1, maxDepth: maxDepth, into: &titles)
        }
    }

    static func parseGmailTabTitle(_ title: String) -> Int {
        // Matches patterns like: "Inbox (4) - user@gmail.com - Gmail", "Recibidos (12) - ... - Gmail", "(3) Gmail"
        guard let regex = try? NSRegularExpression(pattern: #"\((\d[\d,\.]*)\)"#) else { return 0 }
        let range = NSRange(title.startIndex..<title.endIndex, in: title)
        if let match = regex.firstMatch(in: title, range: range),
           let numRange = Range(match.range(at: 1), in: title) {
            let digits = title[numRange].filter { $0.isNumber }
            return Int(digits) ?? 0
        }
        return 0
    }

    static func openOrFocusGmail() {
        // Activate Chrome and open/focus Gmail cleanly without blocking the plugin queue
        if let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").first {
            chrome.activate()
        }
        if let url = URL(string: "https://mail.google.com"),
           let chromeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([url], withApplicationAt: chromeURL, configuration: config)
        } else if let url = URL(string: "https://mail.google.com") {
            NSWorkspace.shared.open(url)
        }
    }
}

enum NotificationBannerSniffer {
    /// Inspects ONLY currently visible macOS Notification Center banners via Accessibility
    /// to capture transient sender/subject previews strictly in RAM for hover Sneak Peek.
    /// Never reads any database and never stores anything on disk.
    static func scanVisibleBanner() -> InMemoryPreview? {
        guard AXIsProcessTrusted() else { return nil }
        guard let ncApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else {
            return nil
        }

        let appEl = AXUIElementCreateApplication(ncApp.processIdentifier)
        guard let windows = AXHelpers.copyAttribute(appEl, kAXWindowsAttribute) as? [AXUIElement],
              !windows.isEmpty else {
            return nil
        }

        var collectedTexts: [String] = []
        var bannerAppHint = ""

        for win in windows {
            collectTexts(from: win, depth: 0, maxDepth: 8, texts: &collectedTexts, appHint: &bannerAppHint)
        }

        guard !collectedTexts.isEmpty else { return nil }

        let combinedLower = (bannerAppHint + " " + collectedTexts.joined(separator: " ")).lowercased()
        let matchedSource: InboxSource?
        if combinedLower.contains("microsoft teams") || combinedLower.contains("teams") {
            matchedSource = .teams
        } else if combinedLower.contains("microsoft outlook") || combinedLower.contains("outlook") {
            matchedSource = .outlook
        } else if combinedLower.contains("messages") || combinedLower.contains("mensajes") || combinedLower.contains("imessage") {
            matchedSource = .messages
        } else if combinedLower.contains("gmail") || combinedLower.contains("mail.google.com") {
            matchedSource = .gmail
        } else {
            matchedSource = nil
        }

        guard let source = matchedSource else { return nil }

        // Filter out generic app-name labels to extract sender and subject/first line
        let appLabels: Set<String> = [
            "microsoft outlook", "outlook", "microsoft teams", "teams",
            "messages", "mensajes", "google chrome", "gmail", "mail.google.com", "now", "ahora"
        ]
        let meaningful = collectedTexts.filter { txt in
            let t = txt.trimmingCharacters(in: .whitespacesAndNewlines)
            return !t.isEmpty && !appLabels.contains(t.lowercased())
        }

        guard let first = meaningful.first else { return nil }
        let second = meaningful.count > 1 ? meaningful[1] : ""

        return InMemoryPreview(
            source: source,
            sender: first,
            subject: second,
            capturedAt: Date()
        )
    }

    private static func collectTexts(
        from el: AXUIElement,
        depth: Int,
        maxDepth: Int,
        texts: inout [String],
        appHint: inout String
    ) {
        guard depth <= maxDepth else { return }

        if let desc = AXHelpers.stringAttribute(el, kAXDescriptionAttribute), !desc.isEmpty {
            appHint += " " + desc
        }
        if let help = AXHelpers.stringAttribute(el, kAXHelpAttribute), !help.isEmpty {
            appHint += " " + help
        }

        let role = AXHelpers.stringAttribute(el, kAXRoleAttribute) ?? ""
        if role == kAXStaticTextRole {
            if let val = AXHelpers.stringAttribute(el, kAXValueAttribute), !val.isEmpty {
                if !texts.contains(val) { texts.append(val) }
            } else if let title = AXHelpers.stringAttribute(el, kAXTitleAttribute), !title.isEmpty {
                if !texts.contains(title) { texts.append(title) }
            }
        } else if let title = AXHelpers.stringAttribute(el, kAXTitleAttribute), !title.isEmpty {
            appHint += " " + title
        }

        for child in AXHelpers.children(el) {
            collectTexts(from: child, depth: depth + 1, maxDepth: maxDepth, texts: &texts, appHint: &appHint)
        }
    }
}

// MARK: - App Launcher

enum AppLauncher {
    static func open(_ source: InboxSource) {
        if source == .gmail {
            // Check if a standalone Gmail PWA exists first, otherwise focus Chrome Gmail tab
            if let pwa = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome.app.fmgjjmmmlfnkbppncabfkddbjimcfncm").first {
                pwa.activate()
                return
            }
            ChromeGmailReader.openOrFocusGmail()
            return
        }

        for bid in source.bundleIdentifiers {
            if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first {
                running.activate()
                return
            }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                let config = NSWorkspace.OpenConfiguration()
                NSWorkspace.shared.openApplication(at: url, configuration: config)
                return
            }
        }
    }
}

// MARK: - DynamicLake Framed Socket Client

final class DynamicLakeSocketClient {
    private let socketPath: String
    private var fd: Int32 = -1
    private let writeLock = NSLock()
    private let readQueue = DispatchQueue(label: "com.gcasanga.work-inbox.reader")

    var onMessage: (([String: Any]) -> Void)?
    var onDisconnect: (() -> Void)?

    init(socketPath: String) {
        self.socketPath = socketPath
    }

    deinit { closeSocket() }

    var isConnected: Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        return fd >= 0
    }

    func connect() -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }

        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }

        let newFD = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard newFD >= 0 else { return false }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = socketPath.utf8CString
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            Darwin.close(newFD)
            return false
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { rawBuf in
            for i in 0..<pathBytes.count {
                rawBuf[i] = UInt8(bitPattern: pathBytes[i])
            }
        }

        let addrLen = socklen_t(MemoryLayout<sa_family_t>.size + pathBytes.count)
        let res = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(newFD, sockPtr, addrLen)
            }
        }
        if res != 0 {
            Darwin.close(newFD)
            return false
        }

        fd = newFD
        startReadLoop(for: newFD)
        return true
    }

    func closeSocket() {
        writeLock.lock()
        let oldFD = fd
        fd = -1
        writeLock.unlock()
        if oldFD >= 0 {
            Darwin.shutdown(oldFD, SHUT_RDWR)
            Darwin.close(oldFD)
        }
    }

    @discardableResult
    func send(_ payload: [String: Any]) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            return false
        }
        var lengthBE = UInt32(data.count).bigEndian
        var frame = Data(bytes: &lengthBE, count: 4)
        frame.append(data)

        writeLock.lock()
        let currentFD = fd
        writeLock.unlock()
        guard currentFD >= 0 else { return false }

        return frame.withUnsafeBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress else { return false }
            var totalSent = 0
            while totalSent < frame.count {
                let sent = Darwin.send(currentFD, base.advanced(by: totalSent), frame.count - totalSent, 0)
                if sent <= 0 {
                    if errno == EINTR { continue }
                    closeSocket()
                    return false
                }
                totalSent += sent
            }
            return true
        }
    }

    private func startReadLoop(for readFD: Int32) {
        readQueue.async { [weak self] in
            var header = [UInt8](repeating: 0, count: 4)
            while true {
                guard self?.readExact(fd: readFD, into: &header, count: 4) == true else { break }
                let length = Int(UInt32(header[0]) << 24 | UInt32(header[1]) << 16 | UInt32(header[2]) << 8 | UInt32(header[3]))
                if length <= 0 || length > 512 * 1024 { break }
                var body = [UInt8](repeating: 0, count: length)
                guard self?.readExact(fd: readFD, into: &body, count: length) == true else { break }
                if let obj = try? JSONSerialization.jsonObject(with: Data(body)) as? [String: Any] {
                    self?.onMessage?(obj)
                }
            }
            if let self = self {
                self.writeLock.lock()
                let same = (self.fd == readFD)
                if same {
                    Darwin.close(readFD)
                    self.fd = -1
                }
                self.writeLock.unlock()
                if same { self.onDisconnect?() }
            }
        }
    }

    private func readExact(fd: Int32, into buffer: inout [UInt8], count: Int) -> Bool {
        var offset = 0
        while offset < count {
            let n = buffer.withUnsafeMutableBytes { rawBuf -> Int in
                guard let base = rawBuf.baseAddress else { return -1 }
                return Darwin.recv(fd, base.advanced(by: offset), count - offset, 0)
            }
            if n < 0 {
                if errno == EINTR { continue }
                return false
            }
            if n == 0 { return false }
            offset += n
        }
        return true
    }
}

// MARK: - Protocol Capabilities & Payload Builder

struct ProtocolCapabilities {
    let supportsNumericText: Bool
    let supportsPresentSneakPeek: Bool
    let supportsPermissions: Bool
    let supportsLake: Bool
    let supportsLakeLayout: Bool

    static func fromEnvironment() -> ProtocolCapabilities {
        let raw = ProcessInfo.processInfo.environment["DYNAMICLAKE_PLUGIN_FEATURES"] ?? ""
        let set = Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        return ProtocolCapabilities(
            supportsNumericText: set.contains("numericText"),
            supportsPresentSneakPeek: set.contains("presentSneakPeek"),
            supportsPermissions: set.contains("permissions"),
            supportsLake: set.contains("lake"),
            supportsLakeLayout: set.contains("lakeLayout")
        )
    }
}

enum PayloadBuilder {
    static let activityID = "work-inbox"

    static func summaryCountsText(snapshot: InboxSnapshot) -> String {
        let parts = snapshot.activeStatuses.map { "\($0.source.displayName): \($0.unreadCount)" }
        return parts.isEmpty ? L10n.allCaughtUp : parts.joined(separator: " · ")
    }

    static func buildSurfaces(
        snapshot: InboxSnapshot,
        settings: PluginSettings,
        caps: ProtocolCapabilities
    ) -> [String: Any] {
        let primary = snapshot.primaryStatus
        let primarySource = primary?.source ?? .outlook
        let total = snapshot.totalUnread

        let compactLeft: [String: Any] = [
            "type": "image",
            "source": "sfSymbol",
            "systemImage": primarySource.systemImage,
            "tint": primarySource.tint
        ]

        let compactRight: [String: Any]
        if caps.supportsNumericText {
            compactRight = [
                "type": "text",
                "id": "unread-total",
                "text": "\(total)",
                "style": "numeric",
                "tint": primarySource.tint
            ]
        } else {
            compactRight = [
                "type": "status",
                "status": "warning",
                "tint": primarySource.tint
            ]
        }

        // Sneak Peek (Hover): respects Privacy Lock & Strict Privacy setting
        let showPreview = !snapshot.privacyLocked && !settings.isStrictPrivacy
        let centerText: String
        if showPreview, let preview = primary?.preview {
            centerText = "\(primarySource.displayName) · \(preview.formattedLine)"
        } else {
            centerText = summaryCountsText(snapshot: snapshot)
        }

        let sneakLeft: [String: Any] = [
            "type": "image",
            "source": "sfSymbol",
            "systemImage": primarySource.systemImage,
            "tint": primarySource.tint
        ]

        let sneakCenter: [String: Any] = [
            "type": "text",
            "text": centerText,
            "style": centerText.count > 26 ? "marquee" : "compact",
            "tint": "white"
        ]

        let sneakRight: [String: Any] = [
            "type": "button",
            "id": "open-primary",
            "systemImage": "arrow.up.forward.app.fill",
            "tint": primarySource.tint,
            "actionID": "open-\(primarySource.rawValue)",
            "shape": "circle"
        ]

        let extraLeft: [String: Any] = [
            "type": "image",
            "source": "sfSymbol",
            "systemImage": primarySource.systemImage,
            "tint": primarySource.tint
        ]

        return [
            "compactLiveActivity": [
                "leftSlot": compactLeft,
                "rightSlot": compactRight
            ],
            "sneakPeek": [
                "leftSlot": sneakLeft,
                "center": sneakCenter,
                "rightSlot": sneakRight
            ],
            "extraLiveActivity": [
                "leftSlot": extraLeft
            ]
        ]
    }

    static func createCommand(
        requestID: String,
        snapshot: InboxSnapshot,
        settings: PluginSettings,
        caps: ProtocolCapabilities,
        presentSneakPeek: Bool
    ) -> [String: Any] {
        var cmd: [String: Any] = [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "create",
            "activityID": activityID,
            "title": L10n.inboxTitle,
            "priority": settings.apiPriority,
            "size": "small",
            "surfaces": buildSurfaces(snapshot: snapshot, settings: settings, caps: caps)
        ]
        if presentSneakPeek && settings.sneakPeekOnNew && caps.supportsPresentSneakPeek {
            cmd["presentSneakPeek"] = 3
        }
        return cmd
    }

    static func updateCommand(
        requestID: String,
        snapshot: InboxSnapshot,
        settings: PluginSettings,
        caps: ProtocolCapabilities,
        presentSneakPeek: Bool,
        priorityChanged: Bool
    ) -> [String: Any] {
        var cmd: [String: Any] = [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "update",
            "activityID": activityID,
            "surfaces": buildSurfaces(snapshot: snapshot, settings: settings, caps: caps)
        ]
        if priorityChanged {
            cmd["priority"] = settings.apiPriority
        }
        if presentSneakPeek && settings.sneakPeekOnNew && caps.supportsPresentSneakPeek {
            cmd["presentSneakPeek"] = 3
        }
        return cmd
    }

    static func dismissCommand(requestID: String) -> [String: Any] {
        return [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "dismiss",
            "activityID": activityID
        ]
    }

    static func lakeCommand(
        requestID: String,
        snapshot: InboxSnapshot,
        settings: PluginSettings,
        caps: ProtocolCapabilities
    ) -> [String: Any] {
        let isPrivate = snapshot.privacyLocked || settings.isStrictPrivacy
        let total = snapshot.totalUnread

        if !caps.supportsLakeLayout {
            return [
                "schemaVersion": 1,
                "requestID": requestID,
                "type": "lake",
                "lake": [
                    "leftSlot": [
                        "type": "image",
                        "source": "sfSymbol",
                        "systemImage": "tray.full.fill",
                        "tint": "blue"
                    ],
                    "title": [
                        "type": "text",
                        "text": "\(L10n.inboxTitle) · \(total) \(L10n.unread)"
                    ],
                    "subtitle": [
                        "type": "text",
                        "text": summaryCountsText(snapshot: snapshot)
                    ]
                ]
            ]
        }

        var rows: [[String: Any]] = []

        // Header controls row inside lake
        let headerRow: [String: Any] = [
            "type": "hstack",
            "spacing": 8,
            "children": [
                [
                    "type": "image",
                    "source": "sfSymbol",
                    "systemImage": isPrivate ? "eye.slash.fill" : "tray.full.fill",
                    "tint": isPrivate ? "yellow" : "blue",
                    "size": 20
                ],
                [
                    "type": "text",
                    "text": total > 0 ? "\(L10n.inboxTitle) (\(total))" : L10n.allCaughtUp,
                    "weight": "bold"
                ],
                ["type": "spacer"],
                [
                    "type": "button",
                    "id": "privacy-toggle",
                    "systemImage": isPrivate ? "eye.slash.fill" : "eye.fill",
                    "tint": isPrivate ? "yellow" : "gray",
                    "actionID": "toggle-privacy",
                    "shape": "circle",
                    "size": 24
                ],
                [
                    "type": "button",
                    "id": "clear-previews",
                    "systemImage": "trash",
                    "tint": "gray",
                    "actionID": "clear-previews",
                    "shape": "circle",
                    "size": 24
                ]
            ]
        ]
        rows.append(headerRow)

        if !snapshot.accessibilityGranted {
            rows.append([
                "type": "text",
                "text": L10n.needsAccessibility,
                "style": "compact",
                "tint": "yellow"
            ])
        }

        let visibleList = snapshot.activeStatuses.isEmpty ? snapshot.statuses : snapshot.activeStatuses
        for st in visibleList {
            let subText: String
            if st.unreadCount == 0 {
                subText = "0 \(L10n.unread)"
            } else if !isPrivate, let p = st.preview {
                subText = p.formattedLine
            } else {
                subText = "\(st.unreadCount) \(L10n.unread)"
            }

            let row: [String: Any] = [
                "type": "hstack",
                "spacing": 10,
                "children": [
                    [
                        "type": "image",
                        "source": "sfSymbol",
                        "systemImage": st.source.systemImage,
                        "tint": st.unreadCount > 0 ? st.source.tint : "gray",
                        "size": 22
                    ],
                    [
                        "type": "vstack",
                        "spacing": 1,
                        "alignment": "leading",
                        "children": [
                            [
                                "type": "text",
                                "text": st.unreadCount > 0 ? "\(st.source.displayName) · \(st.unreadCount)" : st.source.displayName,
                                "weight": "semibold",
                                "tint": st.unreadCount > 0 ? "white" : "gray"
                            ],
                            [
                                "type": "text",
                                "text": subText,
                                "style": "compact",
                                "tint": "gray"
                            ]
                        ]
                    ],
                    ["type": "spacer"],
                    [
                        "type": "button",
                        "id": "btn-\(st.source.rawValue)",
                        "title": L10n.open,
                        "tint": st.source.tint,
                        "actionID": "open-\(st.source.rawValue)",
                        "shape": "roundedRect",
                        "size": 24
                    ]
                ]
            ]
            rows.append(row)
        }

        return [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "lake",
            "lake": [
                "hideHeader": true,
                "content": rows
            ]
        ]
    }
}

// MARK: - Controller

final class WorkInboxController {
    private let client: DynamicLakeSocketClient
    private let settingsStore = SettingsStore()
    private let caps = ProtocolCapabilities.fromEnvironment()
    private let queue = DispatchQueue(label: "com.gcasanga.work-inbox.controller")

    private var requestCounter = 0
    private var isActivityActive = false
    private var isLakeVisible = false
    private var isStopping = false
    private var permissionRequested = false

    private var privacyLocked = false
    private var previewsInRAM: [InboxSource: InMemoryPreview] = [:]
    private var previousCounts: [InboxSource: Int] = [:]
    private var latestSource: InboxSource? = nil
    private var lastSnapshot: InboxSnapshot? = nil
    private var lastSettings: PluginSettings? = nil

    init(socketPath: String) {
        self.client = DynamicLakeSocketClient(socketPath: socketPath)
        self.client.onMessage = { [weak self] msg in self?.handleIncoming(msg) }
        self.client.onDisconnect = { [weak self] in self?.handleDisconnect() }
    }

    private func nextID(_ prefix: String) -> String {
        requestCounter += 1
        return "\(prefix)-\(requestCounter)"
    }

    func start() {
        queue.async {
            self.ensureConnectedAndSync(force: true)
        }
    }

    func pollTick() {
        queue.async {
            let settingsChanged = self.settingsStore.reloadIfChanged()
            self.sync(force: settingsChanged)
        }
    }

    func bannerScanTick() {
        queue.async {
            guard !self.isStopping else { return }
            let settings = self.settingsStore.current
            guard !self.privacyLocked && !settings.isStrictPrivacy else { return }
            if let banner = NotificationBannerSniffer.scanVisibleBanner(),
               settings.isEnabled(banner.source) {
                let existing = self.previewsInRAM[banner.source]
                if existing?.sender != banner.sender || existing?.subject != banner.subject {
                    self.previewsInRAM[banner.source] = banner
                    self.latestSource = banner.source
                    self.sync(force: true)
                }
            }
        }
    }

    func activeAppChanged(bundleID: String?) {
        guard let bid = bundleID else { return }
        queue.async {
            // Wipe in-memory preview when user opens the app (privacy hygiene)
            for source in InboxSource.allCases where source.bundleIdentifiers.contains(bid) {
                if source != .gmail { // Chrome might be open on non-Gmail tab; clear Gmail on count=0
                    self.previewsInRAM.removeValue(forKey: source)
                }
            }
            self.sync(force: false)
        }
    }

    func shutdown() {
        queue.sync {
            isStopping = true
            previewsInRAM.removeAll()
            if isActivityActive && client.isConnected {
                _ = client.send(PayloadBuilder.dismissCommand(requestID: nextID("dismiss")))
                isActivityActive = false
            }
            client.closeSocket()
        }
    }

    private func handleIncoming(_ msg: [String: Any]) {
        guard let type = msg["type"] as? String else { return }

        if type == "lakeOpened" {
            queue.async {
                self.isLakeVisible = true
                if self.caps.supportsLake, let snap = self.lastSnapshot {
                    _ = self.client.send(PayloadBuilder.lakeCommand(
                        requestID: self.nextID("lake"),
                        snapshot: snap,
                        settings: self.settingsStore.current,
                        caps: self.caps
                    ))
                }
            }
        } else if type == "lakeClosed" {
            queue.async { self.isLakeVisible = false }
        } else if type == "action", let actionID = msg["actionID"] as? String {
            handleAction(actionID)
        }
    }

    private func handleAction(_ actionID: String) {
        queue.async {
            if actionID == "toggle-privacy" {
                self.privacyLocked.toggle()
                self.sync(force: true)
            } else if actionID == "clear-previews" {
                self.previewsInRAM.removeAll()
                self.sync(force: true)
            } else if actionID.hasPrefix("open-") {
                let raw = String(actionID.dropFirst("open-".count))
                if let source = InboxSource(rawValue: raw) {
                    DispatchQueue.main.async {
                        AppLauncher.open(source)
                    }
                    if self.caps.supportsLakeLayout {
                        _ = self.client.send([
                            "schemaVersion": 1,
                            "requestID": self.nextID("close"),
                            "type": "closeLake"
                        ])
                    }
                }
            }
        }
    }

    private func handleDisconnect() {
        queue.async { [weak self] in
            guard let self = self, !self.isStopping else { return }
            self.isActivityActive = false
            self.lastSnapshot = nil
            self.queue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.ensureConnectedAndSync(force: true)
            }
        }
    }

    private func ensureConnectedAndSync(force: Bool) {
        guard !isStopping else { return }
        if !client.isConnected {
            if !client.connect() {
                queue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    self?.ensureConnectedAndSync(force: true)
                }
                return
            }
            if caps.supportsPermissions && !permissionRequested {
                permissionRequested = true
                _ = client.send([
                    "schemaVersion": 1,
                    "requestID": nextID("perm"),
                    "type": "requestPermission",
                    "permission": "accessibility"
                ])
            }
        }
        sync(force: force)
    }

    private func buildSnapshot(settings: PluginSettings) -> (InboxSnapshot, Bool) {
        let axTrusted = AXIsProcessTrusted()
        var badges = DockBadgeReader.readBadges()

        if settings.enableGmail {
            let chromeGmailCount = ChromeGmailReader.readUnreadCount()
            if chromeGmailCount > 0 {
                badges[.gmail] = max(badges[.gmail] ?? 0, chromeGmailCount)
            }
        }

        var didIncrease = false
        var statuses: [SourceStatus] = []

        for source in InboxSource.allCases {
            guard settings.isEnabled(source) else {
                previewsInRAM.removeValue(forKey: source)
                previousCounts[source] = 0
                continue
            }
            let count = badges[source] ?? 0
            let prev = previousCounts[source] ?? 0
            if count > prev {
                didIncrease = true
                latestSource = source
            }
            if count == 0 {
                // Privacy hygiene: wipe any in-memory preview once unread count drops to 0
                previewsInRAM.removeValue(forKey: source)
            }
            previousCounts[source] = count

            let preview = (privacyLocked || settings.isStrictPrivacy) ? nil : previewsInRAM[source]
            statuses.append(SourceStatus(source: source, unreadCount: count, preview: preview))
        }

        let snap = InboxSnapshot(
            statuses: statuses,
            latestSource: latestSource,
            accessibilityGranted: axTrusted,
            privacyLocked: privacyLocked
        )
        return (snap, didIncrease)
    }

    private func sync(force: Bool) {
        guard !isStopping else { return }
        if !client.isConnected {
            ensureConnectedAndSync(force: true)
            return
        }

        let settings = settingsStore.current
        let priorityChanged = (lastSettings != nil && lastSettings?.apiPriority != settings.apiPriority)
        let (snapshot, didIncrease) = buildSnapshot(settings: settings)

        if snapshot.totalUnread > 0 {
            if !isActivityActive {
                let cmd = PayloadBuilder.createCommand(
                    requestID: nextID("create"),
                    snapshot: snapshot,
                    settings: settings,
                    caps: caps,
                    presentSneakPeek: didIncrease
                )
                if client.send(cmd) {
                    isActivityActive = true
                    lastSnapshot = snapshot
                    lastSettings = settings
                    if caps.supportsLake {
                        _ = client.send(PayloadBuilder.lakeCommand(requestID: nextID("lake"), snapshot: snapshot, settings: settings, caps: caps))
                    }
                }
            } else if force || priorityChanged || lastSnapshot != snapshot {
                let cmd = PayloadBuilder.updateCommand(
                    requestID: nextID("update"),
                    snapshot: snapshot,
                    settings: settings,
                    caps: caps,
                    presentSneakPeek: didIncrease,
                    priorityChanged: priorityChanged
                )
                if client.send(cmd) {
                    lastSnapshot = snapshot
                    lastSettings = settings
                    if caps.supportsLake && (isLakeVisible || force || didIncrease) {
                        _ = client.send(PayloadBuilder.lakeCommand(requestID: nextID("lake"), snapshot: snapshot, settings: settings, caps: caps))
                    }
                }
            }
        } else {
            if isActivityActive {
                _ = client.send(PayloadBuilder.dismissCommand(requestID: nextID("dismiss")))
                isActivityActive = false
            }
            if caps.supportsLake && isLakeVisible && lastSnapshot != snapshot {
                _ = client.send(PayloadBuilder.lakeCommand(requestID: nextID("lake"), snapshot: snapshot, settings: settings, caps: caps))
            }
            lastSnapshot = snapshot
            lastSettings = settings
        }
    }
}

// MARK: - CLI Entry Point

signal(SIGPIPE, SIG_IGN)

let args = CommandLine.arguments
if args.contains("--status") {
    let ax = AXIsProcessTrusted()
    let badges = DockBadgeReader.readBadges()
    let chromeGmail = ChromeGmailReader.readUnreadCount()
    let out: [String: Any] = [
        "accessibilityTrusted": ax,
        "outlook": badges[.outlook] ?? 0,
        "teams": badges[.teams] ?? 0,
        "messages": badges[.messages] ?? 0,
        "gmail": max(badges[.gmail] ?? 0, chromeGmail)
    ]
    if let data = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]),
       let str = String(data: data, encoding: .utf8) {
        print(str)
    }
    exit(0)
}

guard let socketPath = ProcessInfo.processInfo.environment["DYNAMICLAKE_JSON_SOCKET"], !socketPath.isEmpty else {
    fputs("Error: DYNAMICLAKE_JSON_SOCKET is not set. Run this plugin from DynamicLake or pass --status.\n", stderr)
    exit(1)
}

let controller = WorkInboxController(socketPath: socketPath)

let sigTerm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
signal(SIGTERM, SIG_IGN)
sigTerm.setEventHandler { controller.shutdown(); exit(0) }
sigTerm.resume()

let sigInt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
signal(SIGINT, SIG_IGN)
sigInt.setEventHandler { controller.shutdown(); exit(0) }
sigInt.resume()

NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didActivateApplicationNotification,
    object: nil,
    queue: .main
) { note in
    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    controller.activeAppChanged(bundleID: app?.bundleIdentifier)
}

// Poll Dock badges + Chrome Gmail tab every 4 seconds
let badgeTimer = Timer(timeInterval: 4.0, repeats: true) { _ in
    controller.pollTick()
}
RunLoop.main.add(badgeTimer, forMode: .common)

// Lightweight banner check every 1.2s to capture transient hover previews in RAM
let bannerTimer = Timer(timeInterval: 1.2, repeats: true) { _ in
    controller.bannerScanTick()
}
RunLoop.main.add(bannerTimer, forMode: .common)

controller.start()
CFRunLoopRun()
