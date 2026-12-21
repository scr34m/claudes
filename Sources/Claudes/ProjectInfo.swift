import Foundation

struct SessionInfo: Identifiable, Hashable {
    let id: String
    let title: String
    let modified: Date
}

/// Reads the session list of a folder from Claude Code's transcripts.
enum SessionStore {
    private static var cache: [String: (Date, SessionInfo?)] = [:]
    private static let lock = NSLock()

    static func sessions(folder: String, profile: Profile, limit: Int = 100) -> [SessionInfo] {
        let dir = Paths.projectDir(for: folder, profile: profile)
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return [] }
        let dated = files
            .filter { $0.pathExtension == "jsonl" }
            .compactMap { url -> (URL, Date)? in
                guard let date = try? url.resourceValues(forKeys: Set(keys)).contentModificationDate else { return nil }
                return (url, date)
            }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
        return dated.compactMap { url, date in
            lock.lock()
            let cached = cache[url.path]
            lock.unlock()
            if let cached, cached.0 == date { return cached.1 }
            let info = parse(url, modified: date)
            lock.lock()
            cache[url.path] = (date, info)
            lock.unlock()
            return info
        }
    }

    /// Title preference: /rename title, then Claude's generated title, then the
    /// first real prompt. Sessions without any prompt are skipped.
    private static func parse(_ url: URL, modified: Date) -> SessionInfo? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        var custom: String?
        var aiTitle: String?
        var firstPrompt: String?
        var lastPrompt: String?
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard let text = String(data: line, encoding: .utf8) else { continue }
            if text.contains("\"custom-title\""), let v = field(text, "customTitle") {
                custom = v
            } else if text.contains("\"ai-title\""), let v = field(text, "aiTitle") {
                aiTitle = v
            } else if text.contains("\"last-prompt\""), let v = field(text, "lastPrompt") {
                lastPrompt = v
            } else if firstPrompt == nil, text.hasPrefix("{"), text.contains("\"type\":\"user\""), !text.contains("\"isMeta\":true") {
                firstPrompt = userText(text)
            }
        }
        guard let title = custom ?? aiTitle ?? firstPrompt ?? lastPrompt else { return nil }
        return SessionInfo(id: url.deletingPathExtension().lastPathComponent, title: title, modified: modified)
    }

    private static func field(_ line: String, _ key: String) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return nil }
        return clean(json[key] as? String)
    }

    private static func userText(_ line: String) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let message = json["message"] as? [String: Any] else { return nil }
        if let content = message["content"] as? String { return clean(content) }
        if let parts = message["content"] as? [[String: Any]] {
            for part in parts where part["type"] as? String == "text" {
                if let text = clean(part["text"] as? String) { return text }
            }
        }
        return nil
    }

    /// Drops command wrappers and system texts like "<command-name>…".
    private static func clean(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, !text.hasPrefix("<") else { return nil }
        return String(text.prefix(200))
    }
}

/// Read-only overview of the Claude Code configuration that applies to a folder.
struct ProjectConfig {
    struct Entry: Identifiable, Hashable {
        let id = UUID()
        let title: String
        let detail: String
        let scope: String
        let file: URL?
    }

    var hooks: [Entry] = []
    var permissions: [Entry] = []
    var mcp: [Entry] = []
    var skills: [Entry] = []
    var agents: [Entry] = []
    var plugins: [Entry] = []

    static func load(folder: String, profile: Profile) -> ProjectConfig {
        var config = ProjectConfig()
        let project = URL(fileURLWithPath: folder)
        let settingsFiles: [(String, URL)] = [
            ("user", profile.configDir.appendingPathComponent("settings.json")),
            ("project", project.appendingPathComponent(".claude/settings.json")),
            ("local", project.appendingPathComponent(".claude/settings.local.json")),
        ]
        for (scope, url) in settingsFiles {
            guard let json = readJSON(url) else { continue }
            if let hooks = json["hooks"] as? [String: Any] {
                for (event, value) in hooks.sorted(by: { $0.key < $1.key }) {
                    for group in value as? [[String: Any]] ?? [] {
                        let matcher = group["matcher"] as? String
                        for hook in group["hooks"] as? [[String: Any]] ?? [] {
                            let command = hook["command"] as? String ?? hook["type"] as? String ?? ""
                            let title = matcher.map { "\(event) (\($0))" } ?? event
                            config.hooks.append(Entry(title: title, detail: command, scope: scope, file: url))
                        }
                    }
                }
            }
            if let permissions = json["permissions"] as? [String: Any] {
                if let mode = permissions["defaultMode"] as? String {
                    config.permissions.append(Entry(title: "defaultMode", detail: mode, scope: scope, file: url))
                }
                for kind in ["allow", "ask", "deny"] {
                    for rule in permissions[kind] as? [String] ?? [] {
                        config.permissions.append(Entry(title: rule, detail: kind, scope: scope, file: url))
                    }
                }
            }
            if let plugins = json["enabledPlugins"] as? [String: Any] {
                for (name, enabled) in plugins.sorted(by: { $0.key < $1.key }) {
                    let on = (enabled as? Bool) ?? false
                    config.plugins.append(Entry(title: name, detail: on ? "bekapcsolva" : "kikapcsolva", scope: scope, file: url))
                }
            }
        }

        let claudeJSON = profile.claudeJSON
        if let json = readJSON(claudeJSON) {
            addServers(json["mcpServers"], scope: "user", file: claudeJSON, to: &config)
            if let projects = json["projects"] as? [String: Any], let entry = projects[folder] as? [String: Any] {
                addServers(entry["mcpServers"], scope: "local", file: claudeJSON, to: &config)
            }
        }
        let mcpJSON = project.appendingPathComponent(".mcp.json")
        if let json = readJSON(mcpJSON) {
            addServers(json["mcpServers"], scope: "project", file: mcpJSON, to: &config)
        }

        for (scope, base) in [("user", profile.configDir), ("project", project.appendingPathComponent(".claude"))] {
            let skillsDir = base.appendingPathComponent("skills")
            for dir in list(skillsDir) where FileManager.default.fileExists(atPath: dir.appendingPathComponent("SKILL.md").path) {
                let file = dir.appendingPathComponent("SKILL.md")
                config.skills.append(Entry(title: dir.lastPathComponent, detail: description(of: file), scope: scope, file: file))
            }
            for file in list(base.appendingPathComponent("agents")) where file.pathExtension == "md" {
                config.agents.append(Entry(title: file.deletingPathExtension().lastPathComponent, detail: description(of: file), scope: scope, file: file))
            }
        }
        return config
    }

    private static func addServers(_ value: Any?, scope: String, file: URL, to config: inout ProjectConfig) {
        guard let servers = value as? [String: Any] else { return }
        for (name, raw) in servers.sorted(by: { $0.key < $1.key }) {
            let server = raw as? [String: Any] ?? [:]
            let detail = (server["url"] as? String)
                ?? ([server["command"] as? String] + (server["args"] as? [String] ?? [])).compactMap { $0 }.joined(separator: " ")
            config.mcp.append(Entry(title: name, detail: detail, scope: scope, file: file))
        }
    }

    private static func readJSON(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func list(_ dir: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The "description:" line of a markdown front matter.
    private static func description(of file: URL) -> String {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return "" }
        for line in text.split(separator: "\n").prefix(20) where line.hasPrefix("description:") {
            return line.dropFirst("description:".count).trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "\"'")))
        }
        return ""
    }
}
