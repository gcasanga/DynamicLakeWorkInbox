import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - Localization (EN / ES auto-detected from macOS locale)

enum L10n {
    static let isSpanish: Bool = {
        (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("es")
    }()

    static var inboxTitle: String { isSpanish ? "Bandeja" : "Inbox" }
    static var allCaughtUp: String { isSpanish ? "Sin mensajes pendientes" : "All caught up" }
    static var unread: String { isSpanish ? "sin leer" : "unread" }
    static var open: String { isSpanish ? "Abrir" : "Open" }
    static var newInPrefix: String { isSpanish ? "Nuevo en" : "New in" }
    static var needsAccessibility: String {
        isSpanish
            ? "Activa Accesibilidad para DynamicLake en Ajustes"
            : "Enable Accessibility for DynamicLake in Settings"
    }
}

// MARK: - Sources & State Models

enum InboxSource: String, CaseIterable {
    case outlook
    case teams
    case whatsapp
    case messages
    case gmail

    var displayName: String {
        switch self {
        case .outlook: return "Outlook"
        case .teams: return "Teams"
        case .whatsapp: return "WhatsApp"
        case .messages: return L10n.isSpanish ? "Mensajes" : "Messages"
        case .gmail: return "Gmail"
        }
    }

    var fallbackSystemImage: String {
        switch self {
        case .outlook: return "envelope.fill"
        case .teams: return "bubble.left.and.bubble.right.fill"
        case .whatsapp: return "phone.bubble.fill"
        case .messages: return "message.fill"
        case .gmail: return "envelope.badge.fill"
        }
    }

    var tint: String {
        switch self {
        case .outlook: return "blue"
        case .teams: return "indigo"
        case .whatsapp: return "green"
        case .messages: return "green"
        case .gmail: return "red"
        }
    }

    var assetID: String {
        return "app-\(rawValue)"
    }

    var bundleIdentifiers: [String] {
        switch self {
        case .outlook: return ["com.microsoft.Outlook"]
        case .teams: return ["com.microsoft.teams2", "com.microsoft.teams"]
        case .whatsapp: return ["net.whatsapp.WhatsApp", "desktop.WhatsApp"]
        case .messages: return ["com.apple.MobileSMS"]
        case .gmail: return ["com.google.Chrome"]
        }
    }

    var dockNames: [String] {
        switch self {
        case .outlook: return ["Microsoft Outlook", "Outlook"]
        case .teams: return ["Microsoft Teams", "Microsoft Teams (work or school)", "Teams"]
        case .whatsapp: return ["WhatsApp", "WhatsApp Desktop"]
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

// MARK: - App Icon Provider (Extracts Real macOS App Icons + Crisp Gmail Emblem)

final class AppIconProvider {
    private var base64Icons: [InboxSource: String] = [:]

    init() {
        loadAllIcons()
    }

    func base64PNG(for source: InboxSource) -> String? {
        return base64Icons[source]
    }

    private func loadAllIcons() {
        for source in InboxSource.allCases {
            if source == .gmail {
                if let png = renderGmailBadge(size: 64) {
                    base64Icons[.gmail] = png.base64EncodedString()
                }
                continue
            }

            var loaded: Data? = nil
            for bid in source.bundleIdentifiers {
                if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                    let nsIcon = NSWorkspace.shared.icon(forFile: appURL.path)
                    if let png = renderNSImageToPNG(nsIcon, size: 64) {
                        loaded = png
                        break
                    }
                }
            }
            if let png = loaded {
                base64Icons[source] = png.base64EncodedString()
            }
        }
    }

    private func renderNSImageToPNG(_ image: NSImage, size: Int) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        ctx.imageInterpolation = .high
        NSGraphicsContext.current = ctx
        image.draw(
            in: NSRect(x: 0, y: 0, width: size, height: size),
            from: .zero,
            operation: .copy,
            fraction: 1.0
        )
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// Renders a dark-squircle Gmail-style M icon matching macOS Dark Mode app icons.
    private func renderGmailBadge(size: Int) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = nsCtx
        let ctx = nsCtx.cgContext
        let s = CGFloat(size)

        // Dark macOS squircle background matching Outlook/Teams/WhatsApp/Messages
        let bgRect = CGRect(x: s * 0.08, y: s * 0.08, width: s * 0.84, height: s * 0.84)
        let bgPath = CGPath(roundedRect: bgRect, cornerWidth: s * 0.20, cornerHeight: s * 0.20, transform: nil)
        ctx.setFillColor(CGColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0))
        ctx.addPath(bgPath)
        ctx.fillPath()

        // Classic colorful Gmail "M" strokes (Blue left, Red-Yellow-Green top V & right)
        let leftX = s * 0.24
        let rightX = s * 0.76
        let midX = s * 0.50
        let botY = s * 0.28
        let topY = s * 0.68
        let midY = s * 0.48
        let lw = s * 0.115

        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(lw)

        // Left vertical pillar (Google Blue)
        ctx.setStrokeColor(CGColor(red: 0.26, green: 0.52, blue: 0.96, alpha: 1.0))
        ctx.move(to: CGPoint(x: leftX, y: botY))
        ctx.addLine(to: CGPoint(x: leftX, y: topY))
        ctx.strokePath()

        // Right vertical pillar (Google Green)
        ctx.setStrokeColor(CGColor(red: 0.20, green: 0.66, blue: 0.33, alpha: 1.0))
        ctx.move(to: CGPoint(x: rightX, y: botY))
        ctx.addLine(to: CGPoint(x: rightX, y: topY))
        ctx.strokePath()

        // Right diagonal shoulder (Google Yellow)
        ctx.setStrokeColor(CGColor(red: 0.98, green: 0.74, blue: 0.02, alpha: 1.0))
        ctx.move(to: CGPoint(x: rightX, y: topY))
        ctx.addLine(to: CGPoint(x: midX, y: midY))
        ctx.strokePath()

        // Left diagonal + center V (Google Red)
        ctx.setStrokeColor(CGColor(red: 0.92, green: 0.26, blue: 0.21, alpha: 1.0))
        ctx.move(to: CGPoint(x: leftX, y: topY))
        ctx.addLine(to: CGPoint(x: midX, y: midY))
        ctx.strokePath()

        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: - Settings

struct PluginSettings: Equatable {
    var enableOutlook: Bool = true
    var enableTeams: Bool = true
    var enableWhatsApp: Bool = true
    var enableMessages: Bool = true
    var enableGmail: Bool = true
    var privacyMode: String = "Hover Preview"
    var sneakPeekOnNew: Bool = true
    var glanceSeconds: Int = 2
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
        case .whatsapp: return enableWhatsApp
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
        s.enableWhatsApp = boolEnv(env, "DYNAMICLAKE_SETTING_ENABLE_WHATS_APP", default: boolEnv(env, "DYNAMICLAKE_SETTING_ENABLE_WHATSAPP", default: true))
        s.enableMessages = boolEnv(env, "DYNAMICLAKE_SETTING_ENABLE_MESSAGES", default: true)
        s.enableGmail = boolEnv(env, "DYNAMICLAKE_SETTING_ENABLE_GMAIL", default: true)
        if let pm = env["DYNAMICLAKE_SETTING_PRIVACY_MODE"], !pm.isEmpty { s.privacyMode = pm }
        s.sneakPeekOnNew = boolEnv(env, "DYNAMICLAKE_SETTING_SNEAK_PEEK_ON_NEW", default: true)
        if let secStr = env["DYNAMICLAKE_SETTING_GLANCE_SECONDS"], let sec = Int(secStr), sec >= 1, sec <= 5 {
            s.glanceSeconds = sec
        }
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
        if let v = values["enableWhatsApp"] as? Bool { updated.enableWhatsApp = v }
        if let v = values["enableMessages"] as? Bool { updated.enableMessages = v }
        if let v = values["enableGmail"] as? Bool { updated.enableGmail = v }
        if let v = values["privacyMode"] as? String { updated.privacyMode = v }
        if let v = values["sneakPeekOnNew"] as? Bool { updated.sneakPeekOnNew = v }
        if let v = values["glanceSeconds"] as? Double { updated.glanceSeconds = max(1, min(5, Int(v.rounded()))) }
        else if let v = values["glanceSeconds"] as? Int { updated.glanceSeconds = max(1, min(5, v)) }
        if let v = values["priority"] as? String { updated.priority = v }

        if updated != current {
            current = updated
            return true
        }
        return false
    }
}

// MARK: - Accessibility Readers (Dock Badges + Chrome Gmail + Live Banners)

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
        let digits = label.filter { $0.isNumber }
        if let n = Int(digits), n > 0 { return n }
        return label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : 1
    }
}

enum ChromeGmailReader {
    private static let unreadRegex = try? NSRegularExpression(pattern: #"\((\d[\d,\.]*)\)"#)

    /// Reads Gmail unread count from Google Chrome (and Edge) via Accessibility:
    /// walks window titles, tab strip buttons (depth 8+ in Chrome), and collapsed tab groups,
    /// while skipping AXWebArea/AXScrollArea/toolbars for minimal CPU and zero Automation prompts.
    static func readUnreadCount() -> Int {
        guard AXIsProcessTrusted() else { return 0 }
        let browserBundles = ["com.google.Chrome", "com.microsoft.edgemac"]
        var maxCount = 0

        for bid in browserBundles {
            for browser in NSRunningApplication.runningApplications(withBundleIdentifier: bid) {
                let appEl = AXUIElementCreateApplication(browser.processIdentifier)
                guard let windows = AXHelpers.copyAttribute(appEl, kAXWindowsAttribute) as? [AXUIElement] else {
                    continue
                }
                for win in windows {
                    if let winTitle = AXHelpers.stringAttribute(win, kAXTitleAttribute),
                       isGmailTitle(winTitle) {
                        maxCount = max(maxCount, parseGmailTabTitle(winTitle))
                    }
                    var tabTitles: [String] = []
                    var remainingNodes = 250
                    collectTabTitles(from: win, depth: 0, maxDepth: 12, remainingNodes: &remainingNodes, into: &tabTitles)
                    for t in tabTitles where isGmailTitle(t) {
                        maxCount = max(maxCount, parseGmailTabTitle(t))
                    }
                }
            }
        }
        return maxCount
    }

    private static func isGmailTitle(_ title: String) -> Bool {
        let lower = title.lowercased()
        return lower.contains("gmail") || lower.contains("mail.google.com")
    }

    private static func collectTabTitles(
        from el: AXUIElement,
        depth: Int,
        maxDepth: Int,
        remainingNodes: inout Int,
        into titles: inout [String]
    ) {
        guard depth <= maxDepth, remainingNodes > 0 else { return }
        remainingNodes -= 1
        let role = AXHelpers.stringAttribute(el, kAXRoleAttribute) ?? ""
        // Skip heavy page DOM and non-tab subtrees so tab scanning stays lightweight
        switch role {
        case "AXWebArea", "AXScrollArea", "AXToolbar", "AXMenuBar", "AXTextField",
             "AXComboBox", "AXSheet", "AXPopover", "AXOutline", "AXTable", "AXList":
            return
        case "AXSplitGroup" where depth > 9:
            return
        default:
            break
        }
        if role == "AXRadioButton" || role == "AXTabButton" {
            if let title = AXHelpers.stringAttribute(el, kAXTitleAttribute), !title.isEmpty {
                titles.append(title)
            } else if let desc = AXHelpers.stringAttribute(el, kAXDescriptionAttribute), !desc.isEmpty {
                titles.append(desc)
            }
            return
        }
        if role == "AXTabGroup" {
            // Collapsed Chrome tab groups expose nested tab titles in their title/description
            if let title = AXHelpers.stringAttribute(el, kAXTitleAttribute), !title.isEmpty {
                titles.append(title)
            }
            if let desc = AXHelpers.stringAttribute(el, kAXDescriptionAttribute), !desc.isEmpty {
                titles.append(desc)
            }
        }
        for child in AXHelpers.children(el) {
            if remainingNodes <= 0 { break }
            collectTabTitles(from: child, depth: depth + 1, maxDepth: maxDepth, remainingNodes: &remainingNodes, into: &titles)
        }
    }

    static func parseGmailTabTitle(_ title: String) -> Int {
        // If inside a collapsed tab group listing multiple bullet-separated titles, isolate the Gmail segment
        let segments = title.components(separatedBy: "•")
        let target = segments.first(where: { isGmailTitle($0) }) ?? title

        // Matches: "Inbox (4) - user@gmail.com - Gmail", "Recibidos (12) - ... - Gmail", "(3) Gmail"
        guard let regex = unreadRegex else { return 0 }
        let range = NSRange(target.startIndex..<target.endIndex, in: target)
        if let match = regex.firstMatch(in: target, range: range),
           let numRange = Range(match.range(at: 1), in: target) {
            let digits = target[numRange].filter { $0.isNumber }
            return Int(digits) ?? 0
        }
        return 0
    }

    static func openOrFocusGmail() {
        if let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").first {
            chrome.activate()
        }
        if let url = URL(string: "https://mail.google.com"),
           let chromeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            NSWorkspace.shared.open([url], withApplicationAt: chromeURL, configuration: NSWorkspace.OpenConfiguration())
        } else if let url = URL(string: "https://mail.google.com") {
            NSWorkspace.shared.open(url)
        }
    }
}

enum NotificationBannerSniffer {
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
        var remainingNodes = 80

        for win in windows {
            if remainingNodes <= 0 { break }
            collectTexts(from: win, depth: 0, maxDepth: 8, remainingNodes: &remainingNodes, texts: &collectedTexts, appHint: &bannerAppHint)
        }

        guard !collectedTexts.isEmpty else { return nil }

        let combinedLower = (bannerAppHint + " " + collectedTexts.joined(separator: " ")).lowercased()
        let matchedSource: InboxSource?
        if combinedLower.contains("microsoft teams") || combinedLower.contains("teams") {
            matchedSource = .teams
        } else if combinedLower.contains("whatsapp") {
            matchedSource = .whatsapp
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

        let appLabels: Set<String> = [
            "microsoft outlook", "outlook", "microsoft teams", "teams",
            "whatsapp", "whatsapp desktop",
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
        remainingNodes: inout Int,
        texts: inout [String],
        appHint: inout String
    ) {
        guard depth <= maxDepth, remainingNodes > 0 else { return }
        remainingNodes -= 1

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
            if remainingNodes <= 0 { break }
            collectTexts(from: child, depth: depth + 1, maxDepth: maxDepth, remainingNodes: &remainingNodes, texts: &texts, appHint: &appHint)
        }
    }
}

// MARK: - App Launcher

enum AppLauncher {
    static func open(_ source: InboxSource) {
        if source == .gmail {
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
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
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

    init(socketPath: String) { self.socketPath = socketPath }
    deinit { closeSocket() }

    var isConnected: Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        return fd >= 0
    }

    func connect() -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }

        if fd >= 0 { Darwin.close(fd); fd = -1 }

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
            for i in 0..<pathBytes.count { rawBuf[i] = UInt8(bitPattern: pathBytes[i]) }
        }

        let addrLen = socklen_t(MemoryLayout<sa_family_t>.size + pathBytes.count)
        let res = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(newFD, sockPtr, addrLen)
            }
        }
        if res != 0 { Darwin.close(newFD); return false }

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
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []) else { return false }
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
                autoreleasepool {
                    if let obj = try? JSONSerialization.jsonObject(with: Data(body)) as? [String: Any] {
                        self?.onMessage?(obj)
                    }
                }
            }
            if let self = self {
                self.writeLock.lock()
                let same = (self.fd == readFD)
                if same { Darwin.close(readFD); self.fd = -1 }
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
            if n < 0 { if errno == EINTR { continue }; return false }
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
    let supportsImageAssets: Bool

    static func fromEnvironment() -> ProtocolCapabilities {
        let raw = ProcessInfo.processInfo.environment["DYNAMICLAKE_PLUGIN_FEATURES"] ?? ""
        let set = Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        return ProtocolCapabilities(
            supportsNumericText: set.contains("numericText"),
            supportsPresentSneakPeek: set.contains("presentSneakPeek"),
            supportsPermissions: set.contains("permissions"),
            supportsLake: set.contains("lake"),
            supportsLakeLayout: set.contains("lakeLayout"),
            supportsImageAssets: set.contains("imageAssets")
        )
    }
}

enum PayloadBuilder {
    static let activityID = "work-inbox"

    static func summaryCountsText(snapshot: InboxSnapshot) -> String {
        let parts = snapshot.activeStatuses.map { "\($0.source.displayName): \($0.unreadCount)" }
        return parts.isEmpty ? L10n.allCaughtUp : parts.joined(separator: " · ")
    }

    /// Returns a real macOS app icon component (via registered `asset` or `inlineData`),
    /// falling back to a tinted SF Symbol if the icon isn't available.
    static func iconComponent(
        for source: InboxSource,
        icons: AppIconProvider,
        caps: ProtocolCapabilities,
        lakeSize: Int? = nil
    ) -> [String: Any] {
        var comp: [String: Any]
        if let b64 = icons.base64PNG(for: source) {
            if caps.supportsImageAssets {
                comp = [
                    "type": "image",
                    "source": "asset",
                    "assetID": source.assetID
                ]
            } else {
                comp = [
                    "type": "image",
                    "source": "inlineData",
                    "mimeType": "image/png",
                    "base64Data": b64
                ]
            }
            if let sz = lakeSize {
                comp["size"] = sz
                if caps.supportsLakeLayout {
                    comp["cornerRadius"] = 6
                    comp["contentMode"] = "fit"
                }
            }
        } else {
            comp = [
                "type": "image",
                "source": "sfSymbol",
                "systemImage": source.fallbackSystemImage,
                "tint": source.tint
            ]
            if let sz = lakeSize { comp["size"] = sz }
        }
        return comp
    }

    static func buildSurfaces(
        snapshot: InboxSnapshot,
        settings: PluginSettings,
        caps: ProtocolCapabilities,
        icons: AppIconProvider,
        isNewMessageGlance: Bool
    ) -> [String: Any] {
        let primary = snapshot.primaryStatus
        let primarySource = primary?.source ?? .outlook
        let primaryCount = primary?.unreadCount ?? snapshot.totalUnread
        let total = snapshot.totalUnread

        let compactLeft = iconComponent(for: primarySource, icons: icons, caps: caps)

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

        // Sneak Peek (shown for 1-2s on new arrival AND on hover)
        let showPreview = !snapshot.privacyLocked && !settings.isStrictPrivacy
        let centerText: String
        if showPreview, let preview = primary?.preview {
            centerText = "\(primarySource.displayName) · \(preview.formattedLine)"
        } else if isNewMessageGlance {
            centerText = "\(L10n.newInPrefix) \(primarySource.displayName) (\(primaryCount))"
        } else {
            centerText = summaryCountsText(snapshot: snapshot)
        }

        let sneakLeft = iconComponent(for: primarySource, icons: icons, caps: caps)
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

        let extraLeft = iconComponent(for: primarySource, icons: icons, caps: caps)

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
        icons: AppIconProvider,
        triggerGlance: Bool
    ) -> [String: Any] {
        let shouldGlance = triggerGlance && settings.sneakPeekOnNew && caps.supportsPresentSneakPeek
        var cmd: [String: Any] = [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "create",
            "activityID": activityID,
            "title": L10n.inboxTitle,
            "priority": shouldGlance ? "high" : settings.apiPriority,
            "size": "small",
            "surfaces": buildSurfaces(
                snapshot: snapshot,
                settings: settings,
                caps: caps,
                icons: icons,
                isNewMessageGlance: shouldGlance
            )
        ]
        if shouldGlance {
            cmd["presentSneakPeek"] = settings.glanceSeconds
        }
        return cmd
    }

    static func updateCommand(
        requestID: String,
        snapshot: InboxSnapshot,
        settings: PluginSettings,
        caps: ProtocolCapabilities,
        icons: AppIconProvider,
        triggerGlance: Bool,
        priorityOverride: String?
    ) -> [String: Any] {
        let shouldGlance = triggerGlance && settings.sneakPeekOnNew && caps.supportsPresentSneakPeek
        var cmd: [String: Any] = [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "update",
            "activityID": activityID,
            "surfaces": buildSurfaces(
                snapshot: snapshot,
                settings: settings,
                caps: caps,
                icons: icons,
                isNewMessageGlance: shouldGlance
            )
        ]
        if let prio = priorityOverride {
            cmd["priority"] = prio
        }
        if shouldGlance {
            cmd["presentSneakPeek"] = settings.glanceSeconds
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
        caps: ProtocolCapabilities,
        icons: AppIconProvider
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
                    "title": ["type": "text", "text": "\(L10n.inboxTitle) · \(total) \(L10n.unread)"],
                    "subtitle": ["type": "text", "text": summaryCountsText(snapshot: snapshot)]
                ]
            ]
        }

        var rows: [[String: Any]] = []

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
                    iconComponent(for: st.source, icons: icons, caps: caps, lakeSize: 26),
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
    private let icons = AppIconProvider()
    private let queue = DispatchQueue(label: "com.gcasanga.work-inbox.controller")

    private var requestCounter = 0
    private var isActivityActive = false
    private var isLakeVisible = false
    private var isStopping = false
    private var permissionRequested = false
    private var assetsRegistered = false
    private var isPriorityBoosted = false
    private var priorityResetWorkItem: DispatchWorkItem?
    private var isPolling = false
    private var isBannerScanning = false
    private var errorBackoffSeconds: Double = 2.0
    private var errorRetryWorkItem: DispatchWorkItem?

    private var privacyLocked = false
    private var previewsInRAM: [InboxSource: InMemoryPreview] = [:]
    private var recentBannerHoldUntil: [InboxSource: Date] = [:]
    private var previousCounts: [InboxSource: Int] = [:]
    private var hasInitialPoll = false
    private var lastGlanceAt: [InboxSource: Date] = [:]
    private var pendingGlanceWorkItem: DispatchWorkItem?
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
            autoreleasepool {
                self.ensureConnectedAndSync(force: true, bannerTriggeredSource: nil)
            }
        }
    }

    func pollTick() {
        queue.async {
            guard !self.isStopping, !self.isPolling else { return }
            self.isPolling = true
            defer { self.isPolling = false }
            autoreleasepool {
                let settingsChanged = self.settingsStore.reloadIfChanged()
                self.sync(force: settingsChanged, bannerTriggeredSource: nil)
            }
        }
    }

    func bannerScanTick() {
        queue.async {
            guard !self.isStopping, !self.isBannerScanning else { return }
            self.isBannerScanning = true
            defer { self.isBannerScanning = false }
            autoreleasepool {
                let settings = self.settingsStore.current
                if let banner = NotificationBannerSniffer.scanVisibleBanner(),
                   settings.isEnabled(banner.source) {
                    let existing = self.previewsInRAM[banner.source]
                    if existing?.sender != banner.sender || existing?.subject != banner.subject {
                        if !self.privacyLocked && !settings.isStrictPrivacy {
                            self.previewsInRAM[banner.source] = banner
                        }
                        // Hold transient banner notification for 12s so it doesn't vanish before the glance finishes
                        // even for sources without a Dock badge (e.g. Chrome Gmail web notifications)
                        self.recentBannerHoldUntil[banner.source] = Date().addingTimeInterval(12.0)
                        self.latestSource = banner.source
                        self.sync(force: true, bannerTriggeredSource: banner.source)
                    }
                }
            }
        }
    }

    func activeAppChanged(bundleID: String?) {
        guard let bid = bundleID else { return }
        queue.async {
            autoreleasepool {
                for source in InboxSource.allCases where source.bundleIdentifiers.contains(bid) {
                    if source != .gmail {
                        self.previewsInRAM.removeValue(forKey: source)
                        self.recentBannerHoldUntil.removeValue(forKey: source)
                    }
                }
                self.sync(force: false, bannerTriggeredSource: nil)
            }
        }
    }

    func systemDidWake() {
        queue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            autoreleasepool {
                self?.sync(force: true, bannerTriggeredSource: nil)
            }
        }
    }

    func shutdown() {
        queue.sync {
            isStopping = true
            pendingGlanceWorkItem?.cancel()
            priorityResetWorkItem?.cancel()
            errorRetryWorkItem?.cancel()
            previewsInRAM.removeAll()
            recentBannerHoldUntil.removeAll()
            if isActivityActive && client.isConnected {
                _ = client.send(PayloadBuilder.dismissCommand(requestID: nextID("dismiss")))
                isActivityActive = false
            }
            client.closeSocket()
        }
    }

    private func handleIncoming(_ msg: [String: Any]) {
        guard let type = msg["type"] as? String else { return }

        if type == "ok" || type == "response" {
            queue.async {
                self.errorBackoffSeconds = 2.0
            }
            return
        }

        if type == "error" {
            let reqID = (msg["requestID"] as? String) ?? ""
            let errText = ((msg["error"] as? String) ?? "").lowercased()
            // Never tear down or spin-retry on lake, asset, permission, glance, or rate-limit errors.
            // Only recover with exponential backoff if an update reports a missing/cleared activity.
            let isMissingActivityError = reqID.hasPrefix("update-") && (
                errText.contains("not found") ||
                errText.contains("unknown") ||
                errText.contains("no active") ||
                errText.contains("does not exist")
            )
            guard isMissingActivityError else { return }

            queue.async {
                guard !self.isStopping, self.isActivityActive else { return }
                self.isActivityActive = false
                self.errorRetryWorkItem?.cancel()
                let delay = self.errorBackoffSeconds
                self.errorBackoffSeconds = min(60.0, self.errorBackoffSeconds * 2.0)
                let retry = DispatchWorkItem { [weak self] in
                    autoreleasepool {
                        self?.sync(force: true, bannerTriggeredSource: nil)
                    }
                }
                self.errorRetryWorkItem = retry
                self.queue.asyncAfter(deadline: .now() + delay, execute: retry)
            }
        } else if type == "lakeOpened" {
            queue.async {
                self.isLakeVisible = true
                if self.caps.supportsLake, let snap = self.lastSnapshot {
                    _ = self.client.send(PayloadBuilder.lakeCommand(
                        requestID: self.nextID("lake"),
                        snapshot: snap,
                        settings: self.settingsStore.current,
                        caps: self.caps,
                        icons: self.icons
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
                self.sync(force: true, bannerTriggeredSource: nil)
            } else if actionID == "clear-previews" {
                self.previewsInRAM.removeAll()
                self.sync(force: true, bannerTriggeredSource: nil)
            } else if actionID.hasPrefix("open-") {
                let raw = String(actionID.dropFirst("open-".count))
                if let source = InboxSource(rawValue: raw) {
                    DispatchQueue.main.async { AppLauncher.open(source) }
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
            self.assetsRegistered = false
            self.isPriorityBoosted = false
            self.priorityResetWorkItem?.cancel()
            self.errorRetryWorkItem?.cancel()
            self.errorBackoffSeconds = 2.0
            self.lastSnapshot = nil
            self.queue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.ensureConnectedAndSync(force: true, bannerTriggeredSource: nil)
            }
        }
    }

    private func registerAssetsIfSupported() {
        guard caps.supportsImageAssets, !assetsRegistered else { return }
        for source in InboxSource.allCases {
            if let b64 = icons.base64PNG(for: source) {
                _ = client.send([
                    "schemaVersion": 1,
                    "requestID": nextID("asset-\(source.rawValue)"),
                    "type": "asset",
                    "asset": [
                        "id": source.assetID,
                        "mimeType": "image/png",
                        "base64Data": b64
                    ]
                ])
            }
        }
        assetsRegistered = true
    }

    private func ensureConnectedAndSync(force: Bool, bannerTriggeredSource: InboxSource?) {
        guard !isStopping else { return }
        if !client.isConnected {
            if !client.connect() {
                queue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    self?.ensureConnectedAndSync(force: true, bannerTriggeredSource: nil)
                }
                return
            }
            registerAssetsIfSupported()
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
        sync(force: force, bannerTriggeredSource: bannerTriggeredSource)
    }

    private func buildSnapshot(settings: PluginSettings, bannerSource: InboxSource?) -> (InboxSnapshot, InboxSource?) {
        let axTrusted = AXIsProcessTrusted()
        var badges = DockBadgeReader.readBadges()

        if settings.enableGmail {
            let chromeGmailCount = ChromeGmailReader.readUnreadCount()
            if chromeGmailCount > 0 {
                badges[.gmail] = max(badges[.gmail] ?? 0, chromeGmailCount)
            }
        }

        // Keep transient banner-triggered notifications alive during their hold window
        // even when a source doesn't expose a Dock badge (e.g. web notifications from Gmail in Chrome).
        let now = Date()
        for (src, expiry) in recentBannerHoldUntil {
            if expiry > now {
                if settings.isEnabled(src), (badges[src] ?? 0) == 0 {
                    badges[src] = 1
                }
            } else {
                recentBannerHoldUntil.removeValue(forKey: src)
            }
        }
        if let bs = bannerSource, settings.isEnabled(bs), (badges[bs] ?? 0) == 0 {
            badges[bs] = 1
        }

        var newlyArrivedSource: InboxSource? = bannerSource
        var statuses: [SourceStatus] = []

        for source in InboxSource.allCases {
            guard settings.isEnabled(source) else {
                previewsInRAM.removeValue(forKey: source)
                previousCounts[source] = 0
                continue
            }
            let count = badges[source] ?? 0
            let prev = previousCounts[source] ?? 0
            if hasInitialPoll && count > prev {
                newlyArrivedSource = source
                latestSource = source
            }
            if count == 0 {
                previewsInRAM.removeValue(forKey: source)
            }
            previousCounts[source] = count

            let preview = (privacyLocked || settings.isStrictPrivacy) ? nil : previewsInRAM[source]
            statuses.append(SourceStatus(source: source, unreadCount: count, preview: preview))
        }
        hasInitialPoll = true

        let snap = InboxSnapshot(
            statuses: statuses,
            latestSource: latestSource,
            accessibilityGranted: axTrusted,
            privacyLocked: privacyLocked
        )
        return (snap, newlyArrivedSource)
    }

    private func schedulePriorityRestore(after seconds: Double) {
        priorityResetWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isStopping, self.isActivityActive, self.isPriorityBoosted else { return }
            self.isPriorityBoosted = false
            guard let snap = self.lastSnapshot else { return }
            let settings = self.settingsStore.current
            let cmd = PayloadBuilder.updateCommand(
                requestID: self.nextID("restore-prio"),
                snapshot: snap,
                settings: settings,
                caps: self.caps,
                icons: self.icons,
                triggerGlance: false,
                priorityOverride: settings.apiPriority
            )
            _ = self.client.send(cmd)
        }
        priorityResetWorkItem = item
        queue.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    /// Two-step glance: DynamicLake requires the activity to ALREADY be visible in front before
    /// `presentSneakPeek` is accepted. We first create/promote to priority="high", then 0.35s later
    /// send a follow-up update with `presentSneakPeek`, and restore normal priority after it collapses.
    private func scheduleDelayedSneakPeek(snapshot: InboxSnapshot, settings: PluginSettings) {
        pendingGlanceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isStopping, self.isActivityActive, self.client.isConnected else { return }
            let cmd = PayloadBuilder.updateCommand(
                requestID: self.nextID("glance"),
                snapshot: snapshot,
                settings: settings,
                caps: self.caps,
                icons: self.icons,
                triggerGlance: true,
                priorityOverride: "high"
            )
            _ = self.client.send(cmd)
            self.schedulePriorityRestore(after: Double(settings.glanceSeconds) + 0.8)
        }
        pendingGlanceWorkItem = work
        queue.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func sync(force: Bool, bannerTriggeredSource: InboxSource?) {
        guard !isStopping else { return }
        if !client.isConnected {
            ensureConnectedAndSync(force: true, bannerTriggeredSource: bannerTriggeredSource)
            return
        }

        let settings = settingsStore.current
        let priorityChanged = (lastSettings != nil && lastSettings?.apiPriority != settings.apiPriority)
        let (snapshot, newlyArrivedSource) = buildSnapshot(settings: settings, bannerSource: bannerTriggeredSource)

        var shouldTriggerGlance = false
        if let src = newlyArrivedSource, settings.sneakPeekOnNew {
            let now = Date()
            if let last = lastGlanceAt[src], now.timeIntervalSince(last) < 4.0 {
                shouldTriggerGlance = false
            } else {
                shouldTriggerGlance = true
                lastGlanceAt[src] = now
            }
        }

        if snapshot.totalUnread > 0 {
            if !isActivityActive {
                // Step 1: Create with high priority (if glancing) WITHOUT presentSneakPeek in the same frame,
                // then fire presentSneakPeek 0.35s later once DynamicLake has made the activity visible.
                var cmd = PayloadBuilder.createCommand(
                    requestID: nextID("create"),
                    snapshot: snapshot,
                    settings: settings,
                    caps: caps,
                    icons: icons,
                    triggerGlance: false
                )
                if shouldTriggerGlance && caps.supportsPresentSneakPeek {
                    cmd["priority"] = "high"
                }
                if client.send(cmd) {
                    isActivityActive = true
                    lastSnapshot = snapshot
                    lastSettings = settings
                    if shouldTriggerGlance && caps.supportsPresentSneakPeek {
                        isPriorityBoosted = true
                        scheduleDelayedSneakPeek(snapshot: snapshot, settings: settings)
                    }
                    if caps.supportsLake {
                        _ = client.send(PayloadBuilder.lakeCommand(requestID: nextID("lake"), snapshot: snapshot, settings: settings, caps: caps, icons: icons))
                    }
                }
            } else if force || priorityChanged || shouldTriggerGlance || lastSnapshot != snapshot {
                let prioOverride: String?
                if shouldTriggerGlance && caps.supportsPresentSneakPeek {
                    prioOverride = "high"
                    isPriorityBoosted = true
                } else if priorityChanged && !isPriorityBoosted {
                    prioOverride = settings.apiPriority
                } else {
                    prioOverride = nil
                }

                // Step 1: Promote & update surfaces first; Step 2 (0.35s later) triggers presentSneakPeek reliably
                let cmd = PayloadBuilder.updateCommand(
                    requestID: nextID("update"),
                    snapshot: snapshot,
                    settings: settings,
                    caps: caps,
                    icons: icons,
                    triggerGlance: false,
                    priorityOverride: prioOverride
                )
                if client.send(cmd) {
                    lastSnapshot = snapshot
                    lastSettings = settings
                    if shouldTriggerGlance && caps.supportsPresentSneakPeek {
                        scheduleDelayedSneakPeek(snapshot: snapshot, settings: settings)
                    }
                    if caps.supportsLake && (isLakeVisible || force || shouldTriggerGlance) {
                        _ = client.send(PayloadBuilder.lakeCommand(requestID: nextID("lake"), snapshot: snapshot, settings: settings, caps: caps, icons: icons))
                    }
                }
            }
        } else {
            pendingGlanceWorkItem?.cancel()
            priorityResetWorkItem?.cancel()
            isPriorityBoosted = false
            if isActivityActive {
                _ = client.send(PayloadBuilder.dismissCommand(requestID: nextID("dismiss")))
                isActivityActive = false
            }
            if caps.supportsLake && isLakeVisible && lastSnapshot != snapshot {
                _ = client.send(PayloadBuilder.lakeCommand(requestID: nextID("lake"), snapshot: snapshot, settings: settings, caps: caps, icons: icons))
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
    let icons = AppIconProvider()
    let out: [String: Any] = [
        "accessibilityTrusted": ax,
        "outlook": badges[.outlook] ?? 0,
        "teams": badges[.teams] ?? 0,
        "whatsapp": badges[.whatsapp] ?? 0,
        "messages": badges[.messages] ?? 0,
        "gmail": max(badges[.gmail] ?? 0, chromeGmail),
        "iconsLoaded": InboxSource.allCases.filter { icons.base64PNG(for: $0) != nil }.map { $0.rawValue }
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

NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didWakeNotification,
    object: nil,
    queue: .main
) { _ in
    controller.systemDidWake()
}

let badgeTimer = Timer(timeInterval: 4.0, repeats: true) { _ in
    controller.pollTick()
}
RunLoop.main.add(badgeTimer, forMode: .common)

let bannerTimer = Timer(timeInterval: 1.5, repeats: true) { _ in
    controller.bannerScanTick()
}
RunLoop.main.add(bannerTimer, forMode: .common)

controller.start()
CFRunLoopRun()
