import AppKit
import SwiftTerm

struct RecentFolder: Codable, Identifiable, Hashable {
    var path: String
    var lastOpened: Date
    /// Config folder it was last opened with; nil: the default.
    var profilePath: String?
    var profile: Profile { Profile(path: profilePath) }
    /// One entry per folder and profile, so a folder opened with two accounts shows twice.
    var id: String { path + "|" + (profilePath ?? "") }
    var name: String { URL(fileURLWithPath: path).lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: path) }
}

private struct SavedState: Codable {
    struct Tab: Codable {
        var folder: String
        var sessionID: String?
        var remote: Bool?
        var profile: String?
    }
    var tabs: [Tab] = []
    var selectedIndex: Int?
    var recents: [RecentFolder] = []
    var fontSize: Double = 14
    var sidebarVisible = true
    var remoteByDefault = false
    var profileFolders: [String]?
    var defaultProfile: String?
}

@Observable
@MainActor
final class AppState {
    static let maxRecents = 100
    static let defaultFontSize: CGFloat = 14

    var tabs: [TerminalTab] = []
    var selectedID: UUID?
    var recents: [RecentFolder] = []
    var fontSize: CGFloat = AppState.defaultFontSize
    var sidebarVisible = true
    var remoteByDefault = false
    /// Profile used when opening a folder from the open panel or by drop.
    var defaultProfile = Profile.standard
    var profiles: [Profile] = [.standard]
    /// Config folders added by hand (the ~/.claude-* ones are found by themselves).
    private var profileFolders: [String] = []

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var keyMonitor: Any?

    var selected: TerminalTab? { tabs.first { $0.id == selectedID } }

    init() {
        HookInstaller.install()
        load()
        timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    // MARK: Tabs

    func newTab() {
        let tab = TerminalTab()
        tabs.append(tab)
        select(tab)
    }

    /// Opens a folder in the given empty tab, the selected empty tab, or a new tab,
    /// with the given profile or the default one.
    func open(folder: String, in target: TerminalTab? = nil, resume: String? = nil, profile: Profile? = nil) {
        let tab: TerminalTab
        if let target, target.folder == nil {
            tab = target
        } else if let current = selected, current.folder == nil {
            tab = current
        } else {
            tab = TerminalTab()
            tabs.append(tab)
        }
        tab.folder = folder
        tab.remote = remoteByDefault
        tab.profile = profile ?? defaultProfile
        tab.start(resume: resume, fontSize: fontSize)
        touchRecent(folder, profile: tab.profile)
        select(tab)
        save()
    }

    /// Switches to the tab already showing that session, or resumes it in a new tab.
    func openSession(_ session: String, folder: String, profile: Profile) {
        if let tab = tabs.first(where: { $0.sessionID == session && $0.profile == profile && $0.running }) {
            select(tab)
            return
        }
        let tab = TerminalTab()
        tabs.append(tab)
        open(folder: folder, in: tab, resume: session, profile: profile)
    }

    func select(_ tab: TerminalTab) {
        selectedID = tab.id
        tab.unread = false
    }

    func selectIndex(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        select(tabs[index])
    }

    func selectRelative(_ step: Int) {
        guard let current = selected, let index = tabs.firstIndex(where: { $0 === current }), !tabs.isEmpty else { return }
        selectIndex((index + step + tabs.count) % tabs.count)
    }

    func close(_ tab: TerminalTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tab.terminate()
        tabs.remove(at: index)
        if selectedID == tab.id {
            selectedID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
        }
        save()
    }

    func closeSelected() {
        if let tab = selected { close(tab) }
    }

    func restart(_ tab: TerminalTab, remote: Bool? = nil) {
        if let remote { tab.remote = remote }
        tab.restart(fontSize: fontSize)
        save()
    }

    // MARK: Profiles

    func refreshProfiles() {
        profiles = Profile.discover(extra: profileFolders)
        if !profiles.contains(defaultProfile) { defaultProfile = .standard }
    }

    func setDefaultProfile(_ profile: Profile) {
        defaultProfile = profile
        save()
    }

    /// Lets the user pick a config folder that is not named ~/.claude-*.
    func addProfileFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = Paths.home
        panel.message = "Válaszd ki a Claude config mappát (CLAUDE_CONFIG_DIR)"
        panel.prompt = "Hozzáadás"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let profile = Profile(path: url.path)
        if let path = profile.path, !profileFolders.contains(path) { profileFolders.append(path) }
        refreshProfiles()
        defaultProfile = profile
        save()
    }

    func removeProfileFolder(_ profile: Profile) {
        profileFolders.removeAll { $0 == profile.path }
        refreshProfiles()
        save()
    }

    func isCustomProfile(_ profile: Profile) -> Bool {
        profile.path.map(profileFolders.contains) ?? false
    }

    func chooseFolder(for tab: TerminalTab? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Megnyitás"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(folder: url.path, in: tab)
    }

    func changeFont(by delta: CGFloat) {
        fontSize = delta == 0 ? Self.defaultFontSize : min(32, max(9, fontSize + delta))
        for tab in tabs { tab.setFont(size: fontSize) }
        save()
    }

    // MARK: Recents

    private func touchRecent(_ folder: String, profile: Profile) {
        recents.removeAll { $0.path == folder && $0.profilePath == profile.path }
        recents.insert(RecentFolder(path: folder, lastOpened: Date(), profilePath: profile.path), at: 0)
        if recents.count > Self.maxRecents { recents.removeLast(recents.count - Self.maxRecents) }
    }

    func removeRecent(_ recent: RecentFolder) {
        recents.removeAll { $0.id == recent.id }
        save()
    }

    func removeMissingRecents() {
        recents.removeAll { !$0.exists }
        save()
    }

    // MARK: Polling

    private func poll() {
        for tab in tabs where tab.running {
            if tab.poll(), tab.id != selectedID {
                tab.unread = true
            }
        }
    }

    // MARK: Keyboard

    func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handleKey(event) ?? event }
        }
    }

    private static let digitKeyCodes: [UInt16: Int] = [18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8]

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        let terminalFocused = NSApp.keyWindow?.firstResponder is TerminalView

        // Shift+Enter: new line in the claude prompt (ESC + CR, like Option+Enter).
        if flags == .shift, event.keyCode == 36, terminalFocused {
            selected?.sendKeys("\u{1b}\r")
            return nil
        }
        // Ctrl+Tab / Ctrl+Shift+Tab: next / previous tab.
        if event.keyCode == 48, flags.contains(.control) {
            selectRelative(flags.contains(.shift) ? -1 : 1)
            return nil
        }
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option) else { return event }

        if !flags.contains(.shift), let index = Self.digitKeyCodes[event.keyCode] {
            selectIndex(index == 8 ? tabs.count - 1 : index)
            return nil
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "t": newTab()
        case "w": closeSelected()
        case "o": chooseFolder()
        case "b": sidebarVisible.toggle(); save()
        case "+", "=": changeFont(by: 1)
        case "-": changeFont(by: -1)
        case "0" where !flags.contains(.shift): changeFont(by: 0)
        default: return event
        }
        return nil
    }

    // MARK: Persistence

    func save() {
        var state = SavedState()
        state.tabs = tabs.compactMap { tab in
            tab.folder.map { SavedState.Tab(folder: $0, sessionID: tab.sessionID, remote: tab.remote, profile: tab.profile.path) }
        }
        let openTabs = tabs.filter { $0.folder != nil }
        state.selectedIndex = openTabs.firstIndex { $0.id == selectedID }
        state.recents = recents
        state.fontSize = fontSize
        state.sidebarVisible = sidebarVisible
        state.remoteByDefault = remoteByDefault
        state.profileFolders = profileFolders
        state.defaultProfile = defaultProfile.path
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) {
            try? data.write(to: Paths.stateFile, options: .atomic)
        }
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: Paths.stateFile), let state = try? decoder.decode(SavedState.self, from: data) else {
            recents = Self.importCaudexRecents()
            refreshProfiles()
            return
        }
        recents = state.recents
        fontSize = state.fontSize
        sidebarVisible = state.sidebarVisible
        remoteByDefault = state.remoteByDefault
        profileFolders = state.profileFolders ?? []
        defaultProfile = Profile(path: state.defaultProfile)
        refreshProfiles()
        for saved in state.tabs where FileManager.default.fileExists(atPath: saved.folder) {
            let tab = TerminalTab(folder: saved.folder)
            tab.remote = saved.remote ?? false
            tab.profile = Profile(path: saved.profile)
            tab.start(resume: saved.sessionID, fontSize: fontSize)
            tabs.append(tab)
        }
        if let index = state.selectedIndex, tabs.indices.contains(index) {
            selectedID = tabs[index].id
        } else {
            selectedID = tabs.first?.id
        }
    }

    /// One-time import of the recent folders of the Caudex app this replaces.
    private static func importCaudexRecents() -> [RecentFolder] {
        let url = Paths.home.appendingPathComponent(".caudex/config.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["recentProjects"] as? [[String: Any]] else { return [] }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return list.compactMap { item in
            guard let path = item["path"] as? String else { return nil }
            let date = (item["lastOpened"] as? String).flatMap { iso.date(from: $0) } ?? Date()
            return RecentFolder(path: path, lastOpened: date)
        }
    }
}
