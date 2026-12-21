import AppKit
import SwiftTerm

/// The JSON Claude Code pipes into the statusLine command.
struct ClaudeStatus: Decodable {
    struct Model: Decodable { let displayName: String? }
    struct Effort: Decodable { let level: String? }
    struct Cost: Decodable {
        let totalCostUsd: Double?
        let totalDurationMs: Double?
        let totalLinesAdded: Int?
        let totalLinesRemoved: Int?
    }
    struct Context: Decodable {
        let totalInputTokens: Int?
        let totalOutputTokens: Int?
        let usedPercentage: Double?
    }
    struct Limit: Decodable {
        let usedPercentage: Double?
        let resetsAt: Double?
    }
    struct Limits: Decodable {
        let fiveHour: Limit?
        let sevenDay: Limit?
    }

    let sessionId: String?
    let model: Model?
    let effort: Effort?
    let cost: Cost?
    let contextWindow: Context?
    let rateLimits: Limits?
}

private struct HookEvent: Decodable {
    let hookEventName: String?
    let sessionId: String?
}

enum Activity {
    case idle, working, attention
}

@Observable
@MainActor
final class TerminalTab: NSObject, Identifiable {
    let id: UUID
    var folder: String?
    var sessionID: String?
    var remote = false
    var profile = Profile.standard
    var status: ClaudeStatus?
    var activity: Activity = .idle
    var unread = false
    var running = false

    @ObservationIgnored private(set) var terminal: LocalProcessTerminalView?
    @ObservationIgnored private var statusDate: Date?
    @ObservationIgnored private var eventDate: Date?

    init(id: UUID = UUID(), folder: String? = nil, sessionID: String? = nil) {
        self.id = id
        self.folder = folder
        self.sessionID = sessionID
    }

    var title: String {
        guard let folder else { return "Új tab" }
        return URL(fileURLWithPath: folder).lastPathComponent
    }

    private var statusFile: URL { Paths.statusDir.appendingPathComponent("\(id.uuidString).json") }
    private var eventFile: URL { Paths.eventsDir.appendingPathComponent("\(id.uuidString).json") }

    func start(resume: String?, fontSize: CGFloat) {
        guard let folder else { return }
        terminal?.terminate()
        removeFiles()
        status = nil
        activity = .idle

        let view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        view.nativeBackgroundColor = Theme.backgroundNS
        view.nativeForegroundColor = Theme.textNS
        view.caretColor = Theme.accentNS
        view.selectedTextBackgroundColor = NSColor(white: 0.3, alpha: 1)
        view.installColors(Self.palette)
        view.optionAsMetaKey = false // Hungarian layout needs Option for @ { } [ ] | etc.
        view.font = Self.font(size: fontSize)
        view.processDelegate = self

        var resumeID = resume
        if let id = resume, !FileManager.default.fileExists(atPath: Paths.transcript(folder: folder, session: id, profile: profile).path) {
            resumeID = nil
        }
        let command = ClaudeLauncher.command(resume: resumeID, remoteName: remote ? title : nil)
        view.startProcess(
            executable: ClaudeLauncher.loginShell,
            args: ["-l", "-c", command],
            environment: ClaudeLauncher.environment(tabID: id.uuidString, profile: profile),
            currentDirectory: folder
        )
        terminal = view
        sessionID = resumeID
        running = true
    }

    func restart(fontSize: CGFloat) {
        start(resume: sessionID, fontSize: fontSize)
    }

    func terminate() {
        terminal?.terminate()
        terminal = nil
        running = false
        removeFiles()
    }

    func setFont(size: CGFloat) {
        terminal?.font = Self.font(size: size)
    }

    /// Types a slash command into claude. The Enter goes separately, otherwise
    /// claude treats the burst as a paste and only inserts a newline.
    func sendCommand(_ text: String) {
        guard let terminal else { return }
        terminal.send(txt: text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            terminal.send(txt: "\r")
        }
    }

    func sendKeys(_ text: String) {
        terminal?.send(txt: text)
    }

    /// Picks up new status/event files. Returns true when a turn just finished.
    @discardableResult
    func poll() -> Bool {
        if let date = modified(statusFile), date != statusDate {
            statusDate = date
            if let data = try? Data(contentsOf: statusFile), let s = try? Self.decoder.decode(ClaudeStatus.self, from: data) {
                status = s
                if let sid = s.sessionId { sessionID = sid }
            }
        }
        guard let date = modified(eventFile), date != eventDate else { return false }
        eventDate = date
        guard let data = try? Data(contentsOf: eventFile), let event = try? Self.decoder.decode(HookEvent.self, from: data) else {
            return false
        }
        if let sid = event.sessionId { sessionID = sid }
        let wasWorking = activity == .working
        switch event.hookEventName {
        case "UserPromptSubmit":
            activity = .working
        case "Stop", "SessionStart":
            activity = .idle
            return wasWorking
        case "PermissionRequest":
            activity = .attention
        case "Notification":
            // Also fires after a minute of idling; only a mid-turn one means waiting.
            if wasWorking { activity = .attention }
        default:
            break
        }
        return false
    }

    private func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private func removeFiles() {
        try? FileManager.default.removeItem(at: statusFile)
        try? FileManager.default.removeItem(at: eventFile)
        statusDate = nil
        eventDate = nil
    }

    static func font(size: CGFloat) -> NSFont {
        NSFont(name: "Menlo", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Muted 16-color ANSI palette (normal, then bright).
    private static let palette: [SwiftTerm.Color] = [
        0x3a3a3a, 0xd0716b, 0x8fbf7f, 0xd6b56d, 0x7aa2cf, 0xb392c4, 0x7fb8b8, 0xc4c4c4,
        0x6b6b6b, 0xe08a84, 0xa4cf94, 0xe3c587, 0x93b5dc, 0xc4a8d3, 0x98c9c9, 0xdcdcdc,
    ].map { (rgb: Int) in
        SwiftTerm.Color(red8: UInt16(rgb >> 16 & 0xff), green8: UInt16(rgb >> 8 & 0xff), blue8: UInt16(rgb & 0xff))
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()
}

extension TerminalTab: LocalProcessTerminalViewDelegate {
    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        let sourceID = ObjectIdentifier(source)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let terminal = self.terminal, ObjectIdentifier(terminal) == sourceID else { return }
                self.running = false
                self.activity = .idle
            }
        }
    }
}
