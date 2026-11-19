import Foundation

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let claudeDir = home.appendingPathComponent(".claude")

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

    /// Claude Code stores transcripts in ~/.claude/projects/<path with every
    /// non-alphanumeric character replaced by "-">.
    static func projectDir(for folder: String) -> URL {
        let name = String(folder.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
        return claudeDir.appendingPathComponent("projects").appendingPathComponent(name)
    }

    static func transcript(folder: String, session: String) -> URL {
        projectDir(for: folder).appendingPathComponent("\(session).jsonl")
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
    static func environment(tabID: String) -> [String] {
        var env = ProcessInfo.processInfo.environment
        for key in env.keys where key == "CLAUDECODE" || key.hasPrefix("CLAUDE_CODE_") || key == "CLAUDE_PID" || key == "CLAUDE_EFFORT" {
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
