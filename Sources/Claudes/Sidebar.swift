import SwiftUI

struct Sidebar: View {
    enum Page: String, CaseIterable {
        case sessions = "Sessionök"
        case config = "Konfiguráció"
    }

    let tab: TerminalTab?
    @State private var page: Page = .sessions

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                ForEach(Page.allCases, id: \.self) { item in
                    PageButton(title: item.rawValue, selected: page == item) { page = item }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            Hairline()
            if let tab, let folder = tab.folder {
                switch page {
                case .sessions: SessionList(tab: tab, folder: folder)
                case .config: ConfigList(folder: folder, profile: tab.profile)
                }
            } else {
                Text("Nincs megnyitott mappa")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.chrome)
    }
}

private struct PageButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.text : hovering ? Theme.text.opacity(0.8) : Theme.secondary)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if selected {
                        Capsule().fill(Theme.accent).frame(height: 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct SessionList: View {
    @Environment(AppState.self) private var state
    let tab: TerminalTab
    let folder: String
    @State private var sessions: [SessionInfo] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(sessions) { session in
                    SessionRow(session: session, current: session.id == tab.sessionID, open: openTabs.contains(session.id)) {
                        state.openSession(session.id, folder: folder, profile: tab.profile)
                    }
                }
                if sessions.isEmpty {
                    Text("Ehhez a mappához még nincs session")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.tertiary)
                        .padding(14)
                }
            }
            .padding(6)
        }
        .scrollIndicators(.never)
        // Reload when the folder changes, a new session starts or a turn ends.
        .task(id: "\(folder)|\(tab.profile.id)|\(tab.sessionID ?? "")|\(tab.activity == .working)") {
            let folder = folder, profile = tab.profile
            sessions = await Task.detached { SessionStore.sessions(folder: folder, profile: profile) }.value
        }
    }

    private var openTabs: Set<String> {
        Set(state.tabs.filter(\.running).compactMap(\.sessionID))
    }
}

private struct SessionRow: View {
    let session: SessionInfo
    let current: Bool
    let open: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(current ? Theme.accent : open ? Theme.secondary : .clear)
                .frame(width: 6, height: 6)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(.system(size: 13.5))
                    .foregroundStyle(current || hovering ? Theme.text : Theme.text.opacity(0.85))
                    .lineLimit(2)
                Text(session.modified, format: .relative(presentation: .named))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 7).fill(current ? Theme.selected : hovering ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
        .help(current ? "Ebben a tabban fut" : open ? "Másik tabban nyitva – átvált rá" : "Folytatás új tabban")
        .contextMenu {
            Button("Session ID másolása") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(session.id, forType: .string)
            }
        }
    }
}

private struct ConfigList: View {
    let folder: String
    let profile: Profile
    @State private var config = ProjectConfig()
    @State private var expanded: Set<String> = ["MCP", "Hookok"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                section("Hookok", config.hooks)
                section("Permissionök", config.permissions)
                section("MCP", config.mcp)
                section("Skillek", config.skills)
                section("Agentek", config.agents)
                section("Pluginek", config.plugins)
            }
            .padding(6)
        }
        .scrollIndicators(.never)
        .task(id: "\(folder)|\(profile.id)") {
            let folder = folder, profile = profile
            config = await Task.detached { ProjectConfig.load(folder: folder, profile: profile) }.value
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ entries: [ProjectConfig.Entry]) -> some View {
        let isOpen = expanded.contains(title)
        SectionHeader(title: title, count: entries.count, open: isOpen) {
            if isOpen { expanded.remove(title) } else { expanded.insert(title) }
        }
        if isOpen {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(entries) { ConfigRow(entry: $0) }
                if entries.isEmpty {
                    Text("Nincs")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.tertiary)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 4)
                }
            }
            .padding(.bottom, 6)
        }
    }
}

private struct SectionHeader: View {
    let title: String
    let count: Int
    let open: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: 10)
                Text(title.uppercased())
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(count)")
                    .font(.system(size: 12, design: .monospaced))
            }
            .foregroundStyle(hovering ? Theme.text : Theme.secondary)
            .padding(.horizontal, 8)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct ConfigRow: View {
    let entry: ProjectConfig.Entry
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(entry.title)
                    .font(.system(size: 13.5))
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(entry.scope)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.tertiary)
            }
            if !entry.detail.isEmpty {
                Text(entry.detail)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
        .padding(.leading, 26)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if let file = entry.file { NSWorkspace.shared.open(file) } }
        .help(entry.file.map { "Megnyitás: \($0.path)" } ?? "")
    }
}
