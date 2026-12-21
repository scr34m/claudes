import Foundation

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    static let support: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Claudes")
        for sub in ["status", "events"] {
            try? FileManager.default.createDirectory(at: url.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        return url
    }()

    static var statusDir: URL { support.appendingPathComponent("status") }
    static var eventsDir: URL { support.appendingPathComponent("events") }
    static var stateFile: URL { support.appendingPathComponent("state.json") }
    static var settingsFile: URL { support.appendingPathComponent("claude-settings.json") }
    static var statusScript: URL { support.appendingPathComponent("statusline.sh") }
    static var eventScript: URL { support.appendingPathComponent("event.sh") }

    /// Claude Code stores transcripts in <config dir>/projects/<path with every
    /// non-alphanumeric character replaced by "-">.
    static func projectDir(for folder: String, profile: Profile) -> URL {
        let name = String(folder.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
        return profile.configDir.appendingPathComponent("projects").appendingPathComponent(name)
    }

    static func transcript(folder: String, session: String, profile: Profile) -> URL {
        projectDir(for: folder, profile: profile).appendingPathComponent("\(session).jsonl")
    }
}

/// A Claude Code config directory, passed as CLAUDE_CONFIG_DIR. Each one has its
/// own login, settings and sessions, so it stands for one Claude account.
struct Profile: Codable, Hashable, Identifiable {
    /// nil: Claude Code's default, ~/.claude.
    var path: String?

    static let standard = Profile(path: nil)

    init(path: String?) {
        let defaultPath = Paths.home.appendingPathComponent(".claude").path
        let clean = path.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        self.path = clean == defaultPath ? nil : clean
    }

    var id: String { path ?? "" }
    var isStandard: Bool { path == nil }

    var configDir: URL {
        path.map { URL(fileURLWithPath: $0) } ?? Paths.home.appendingPathComponent(".claude")
    }

    /// The global config file: ~/.claude.json by default, inside the folder otherwise.
    var claudeJSON: URL {
        path == nil ? Paths.home.appendingPathComponent(".claude.json") : configDir.appendingPathComponent(".claude.json")
    }

    /// "~/.claude-work" -> "work".
    var name: String {
        guard path != nil else { return "Alapértelmezett" }
        let last = configDir.lastPathComponent
        for prefix in [".claude-", ".claude_", "claude-", "."] where last.hasPrefix(prefix) && last.count > prefix.count {
            return String(last.dropFirst(prefix.count))
        }
        return last
    }

    var displayPath: String { configDir.path.replacingOccurrences(of: Paths.home.path, with: "~") }

    var exists: Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: configDir.path, isDirectory: &dir) && dir.boolValue
    }

    /// The default profile, every ~/.claude-* folder that looks like a Claude
    /// config, then the folders added by hand.
    static func discover(extra: [String]) -> [Profile] {
        let fm = FileManager.default
        let found = ((try? fm.contentsOfDirectory(atPath: Paths.home.path)) ?? [])
            .filter { $0.hasPrefix(".claude-") || $0.hasPrefix(".claude_") }
            .sorted()
            .map { Paths.home.appendingPathComponent($0) }
            .filter { dir in
                ["projects", ".claude.json", "settings.json"].contains { fm.fileExists(atPath: dir.appendingPathComponent($0).path) }
            }
            .map { Profile(path: $0.path) }
        var result = [Profile.standard]
        for profile in found + extra.map({ Profile(path: $0) }) where !result.contains(profile) && profile.exists {
            result.append(profile)
        }
        return result
    }
}

/// Writes the hook scripts and the settings file passed to every claude we
/// start with --settings, so the user's global ~/.claude/settings.json stays
/// untouched. Each tab gets its own status/event file via CLAUDES_TAB_ID.
enum HookInstaller {
    static func install() {
        let status = """
        #!/bin/bash
        # Claudes statusLine hook: stores the status JSON of the tab
        [ -z "$CLAUDES_TAB_ID" ] && exit 0
        f="\(Paths.statusDir.path)/$CLAUDES_TAB_ID.json"
        cat > "$f.tmp" && mv "$f.tmp" "$f"

        """
        let event = """
        #!/bin/bash
        # Claudes hook: stores the last hook event of the tab
        [ -z "$CLAUDES_TAB_ID" ] && exit 0
        f="\(Paths.eventsDir.path)/$CLAUDES_TAB_ID.json"
        cat > "$f.tmp" && mv "$f.tmp" "$f"
        exit 0

        """
        write(status, to: Paths.statusScript)
        write(event, to: Paths.eventScript)

        let hook: [[String: Any]] = [["hooks": [["type": "command", "command": shellQuote(Paths.eventScript.path)]]]]
        let settings: [String: Any] = [
            "statusLine": ["type": "command", "command": shellQuote(Paths.statusScript.path), "padding": 0],
            "hooks": [
                "SessionStart": hook,
                "UserPromptSubmit": hook,
                "Stop": hook,
                "Notification": hook,
                "PermissionRequest": hook,
            ],
        ]
        if let data = try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: Paths.settingsFile)
        }
    }

    private static func write(_ text: String, to url: URL) {
        try? text.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
}

enum ClaudeLauncher {
    static var loginShell: String {
        if let pw = getpwuid(getuid()), let shell = pw.pointee.pw_shell {
            return String(cString: shell)
        }
        return "/bin/zsh"
    }

    static func command(resume: String?, remoteName: String?) -> String {
        var cmd = "exec claude --settings \(shellQuote(Paths.settingsFile.path))"
        if let resume { cmd += " --resume \(shellQuote(resume))" }
        if let remoteName { cmd += " --remote-control \(shellQuote(remoteName))" }
        return cmd
    }

    /// Apps started from Finder get no LANG, which makes claude print accented
    /// characters as garbage. Force a UTF-8 locale and drop variables inherited
    /// when the app itself was started from inside a claude session.
    static func environment(tabID: String, profile: Profile) -> [String] {
        var env = ProcessInfo.processInfo.environment
        for key in env.keys where key == "CLAUDECODE" || key.hasPrefix("CLAUDE_CODE_") || key == "CLAUDE_PID" || key == "CLAUDE_EFFORT" || key == "CLAUDE_CONFIG_DIR" {
            env.removeValue(forKey: key)
        }
        let locale = utf8Locale()
        env["LANG"] = locale
        env["LC_CTYPE"] = locale
        if let all = env["LC_ALL"], !all.uppercased().contains("UTF-8") {
            env.removeValue(forKey: "LC_ALL")
        }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "Claudes"
        env["CLAUDES_TAB_ID"] = tabID
        if let dir = profile.path { env["CLAUDE_CONFIG_DIR"] = dir }
        return env.map { "\($0.key)=\($0.value)" }
    }

    static func utf8Locale() -> String {
        if let lang = ProcessInfo.processInfo.environment["LANG"], lang.uppercased().contains("UTF-8") {
            return lang
        }
        let id = Locale.current.identifier.split(separator: "@").first.map(String.init) ?? "en_US"
        let candidate = "\(id).UTF-8"
        return FileManager.default.fileExists(atPath: "/usr/share/locale/\(candidate)") ? candidate : "en_US.UTF-8"
    }
}

func shellQuote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}
