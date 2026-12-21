import SwiftUI
import SwiftTerm

private typealias Color = SwiftUI.Color

struct MainView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 0) {
            StatusBar(tab: state.selected)
            TabBar()
            HStack(spacing: 0) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if state.sidebarVisible {
                    Hairline(vertical: true)
                    Sidebar(tab: state.selected)
                        .frame(width: 320)
                }
            }
            Hairline()
            QuickBar(tab: state.selected)
        }
        .background(Theme.background)
        .tint(Theme.accent)
        .focusEffectDisabled()
        .foregroundStyle(Theme.text)
        .navigationTitle(state.selected?.title ?? "Claudes")
    }

    @ViewBuilder
    private var content: some View {
        if let tab = state.selected, tab.folder != nil {
            ZStack {
                TerminalHost(view: tab.terminal)
                    .padding(.leading, 10)
                    .padding(.top, 6)
                if !tab.running {
                    ExitedOverlay(tab: tab)
                }
            }
        } else {
            StartView(tab: state.selected)
        }
    }
}

/// Shows the selected tab's terminal view. The views live in the tabs, so
/// switching tabs only swaps the subview and the processes keep running.
struct TerminalHost: NSViewRepresentable {
    let view: LocalProcessTerminalView?

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ container: NSView, context: Context) {
        guard container.subviews.first !== view else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        guard let view else { return }
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
    }
}

private struct ExitedOverlay: View {
    @Environment(AppState.self) private var state
    let tab: TerminalTab

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "stop.circle")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.secondary)
            Text("A Claude folyamat befejeződött")
                .font(.system(size: 14.5, weight: .medium))
            HStack(spacing: 8) {
                Button("Tab bezárása") { state.close(tab) }
                    .buttonStyle(ChromeButtonStyle())
                Button("Újraindítás") { state.restart(tab) }
                    .buttonStyle(ChromeButtonStyle(prominent: true))
            }
            .font(.system(size: 13.5))
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
        .shadow(color: .black.opacity(0.6), radius: 20)
    }
}

// MARK: - Status bar

struct StatusBar: View {
    let tab: TerminalTab?

    var body: some View {
        HStack(spacing: 0) {
            if let status = tab?.status {
                HStack(spacing: 0) {
                    contextItem(status.contextWindow?.usedPercentage)
                    item("cost", status.cost?.totalCostUsd.map { String(format: "$%.2f", $0) })
                    item("model", [status.model?.displayName, status.effort?.level].compactMap { $0 }.joined(separator: " · "))
                    item("tokens", tokens(status.contextWindow))
                    item("time", status.cost?.totalDurationMs.map(Self.duration))
                    lines(status.cost)
                    limit("5h", status.rateLimits?.fiveHour)
                    limit("7d", status.rateLimits?.sevenDay)
                }
                .fixedSize()
            } else {
                Text(tab?.folder == nil ? "nincs megnyitott mappa" : "várakozás a státuszra…")
                    .foregroundStyle(Theme.tertiary)
            }
            Spacer(minLength: 12)
            if tab?.remote == true {
                HStack(spacing: 5) {
                    Circle().fill(Theme.green).frame(width: 6, height: 6)
                    Text("remote")
                }
                .foregroundStyle(Theme.secondary)
                .help("Remote Control be van kapcsolva: claude.ai / mobil appból elérhető")
            }
        }
        .font(.system(size: 13, design: .monospaced))
        .lineLimit(1)
        .padding(.horizontal, 16)
        .frame(height: 38)
        .clipped()
        .background(Theme.chrome)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func cell<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 6, content: content)
            .padding(.trailing, 18)
    }

    private func item(_ label: String, _ value: String?) -> some View {
        cell {
            Text(label).foregroundStyle(Theme.tertiary)
            Text(value ?? "–")
        }
    }

    private func contextItem(_ percent: Double?) -> some View {
        let p = percent ?? 0
        return cell {
            Text("context").foregroundStyle(Theme.tertiary)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.16))
                Capsule()
                    .fill(p > 60 ? Theme.usage(p) : Theme.accent)
                    .frame(width: max(3, 64 * min(p, 100) / 100))
            }
            .frame(width: 64, height: 5)
            Text("\(Int(p))%")
        }
    }

    private func lines(_ cost: ClaudeStatus.Cost?) -> some View {
        cell {
            Text("lines").foregroundStyle(Theme.tertiary)
            Text("+\(cost?.totalLinesAdded ?? 0)").foregroundStyle(Theme.green)
            Text("−\(cost?.totalLinesRemoved ?? 0)").foregroundStyle(Theme.red)
        }
    }

    private func limit(_ label: String, _ limit: ClaudeStatus.Limit?) -> some View {
        let p = limit?.usedPercentage ?? 0
        var help = "\(label) használati limit"
        if let reset = limit?.resetsAt {
            help += ", nullázódik: " + Date(timeIntervalSince1970: reset).formatted(date: .abbreviated, time: .shortened)
        }
        return cell {
            Text(label).foregroundStyle(Theme.tertiary)
            Text(limit?.usedPercentage.map { "\(Int($0))%" } ?? "–")
                .foregroundStyle(p > 60 ? Theme.usage(p) : Theme.text)
        }
        .help(help)
    }

    private func tokens(_ context: ClaudeStatus.Context?) -> String? {
        guard let context else { return nil }
        let total = (context.totalInputTokens ?? 0) + (context.totalOutputTokens ?? 0)
        return total >= 1000 ? String(format: "%.1fK", Double(total) / 1000) : "\(total)"
    }

    static func duration(_ ms: Double) -> String {
        let seconds = Int(ms / 1000)
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }
}

// MARK: - Tab bar

struct TabBar: View {
    @Environment(AppState.self) private var state

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 1) {
                    ForEach(state.tabs) { tab in
                        TabButton(tab: tab, selected: tab.id == state.selectedID)
                    }
                    NewTabButton()
                }
                .padding(.leading, 8)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 40)
        .background(alignment: .bottom) { Hairline() }
        .background(Theme.chrome)
    }
}

private struct NewTabButton: View {
    @Environment(AppState.self) private var state
    @State private var hovering = false

    var body: some View {
        Button {
            state.newTab()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(hovering ? Theme.text : Theme.secondary)
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Theme.hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .padding(.leading, 4)
        .padding(.bottom, 4)
        .help("Új tab (⌘T)")
    }
}

private struct TabButton: View {
    @Environment(AppState.self) private var state
    let tab: TerminalTab
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            indicator
            Text(tab.title)
                .lineLimit(1)
                .foregroundStyle(selected ? Theme.text : hovering ? Theme.text.opacity(0.8) : Theme.secondary)
            if !tab.profile.isStandard {
                Text(tab.profile.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                state.close(tab)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.secondary)
            .opacity(hovering || selected ? 1 : 0)
            .help("Tab bezárása (⌘W)")
        }
        .font(.system(size: 13.5, weight: selected ? .medium : .regular))
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minWidth: 130, maxWidth: 240, minHeight: 34, maxHeight: 34)
        .fixedSize(horizontal: true, vertical: false)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
                .fill(selected ? Theme.background : hovering ? Theme.hover.opacity(0.6) : .clear)
        )
        .overlay(alignment: .top) {
            if selected {
                Capsule().fill(Theme.accent).frame(height: 2).padding(.horizontal, 10)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { state.select(tab) }
        .onHover { hovering = $0 }
        .help(tab.folder.map { "\($0)\nProfil: \(tab.profile.name) (\(tab.profile.displayPath))" } ?? "")
        .contextMenu {
            if let folder = tab.folder {
                Button("Megnyitás Finderben") { NSWorkspace.shared.open(URL(fileURLWithPath: folder)) }
                Button("Útvonal másolása") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(folder, forType: .string)
                }
                Divider()
                Button("Újraindítás (session folytatása)") { state.restart(tab) }
                Button(tab.remote ? "Újraindítás Remote Control nélkül" : "Újraindítás Remote Controllal") {
                    state.restart(tab, remote: !tab.remote)
                }
                Divider()
            }
            Button("Tab bezárása") { state.close(tab) }
        }
    }

    @ViewBuilder
    private var indicator: some View {
        Group {
            switch tab.activity {
            case .working:
                ProgressView().controlSize(.mini).scaleEffect(0.7).tint(Theme.accent)
            case .attention:
                Circle().fill(Theme.yellow).frame(width: 6, height: 6).help("Választ vár")
            case .idle:
                Circle().fill(tab.unread ? Theme.green : Theme.tertiary.opacity(tab.running ? 0.6 : 0.2)).frame(width: 6, height: 6)
            }
        }
        .frame(width: 10, height: 10)
    }
}

// MARK: - Quick buttons

struct QuickBar: View {
    @Environment(AppState.self) private var state
    let tab: TerminalTab?

    var body: some View {
        HStack(spacing: 6) {
            command("/clear", help: "Új beszélgetés")
            command("/compact", help: "Kontextus tömörítése")
            command("/model", help: "Modell választás")
            command("/effort", help: "Gondolkodási szint")
            command("/resume", help: "Korábbi session folytatása")
            command("/remote-control", label: "/remote", help: "Remote Control bekapcsolása: claude.ai / mobil appból elérhető")
            Hairline(vertical: true).frame(height: 14).padding(.horizontal, 6)
            key("esc", help: "Megszakítás / vissza") { $0.sendKeys("\u{1b}") }
            key("⇧tab  mód", help: "Mód váltás (normál / auto-accept / plan)") { $0.sendKeys("\u{1b}[Z") }
            Spacer(minLength: 12)
            if let folder = tab?.folder {
                icon("folder", help: "Mappa megnyitása Finderben") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: folder))
                }
                icon("terminal", help: "Mappa megnyitása a Terminálban") {
                    if let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
                        NSWorkspace.shared.open([URL(fileURLWithPath: folder)], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
                    }
                }
            }
            icon("sidebar.right", help: "Oldalsáv (⌘B)", active: state.sidebarVisible) {
                state.sidebarVisible.toggle()
                state.save()
            }
        }
        .font(.system(size: 13, design: .monospaced))
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(Theme.chrome)
        .disabled(tab?.folder == nil)
        .opacity(tab?.folder == nil ? 0.5 : 1)
    }

    private func key(_ label: String, help: String, action: @escaping (TerminalTab) -> Void) -> some View {
        Button(label) {
            guard let tab else { return }
            action(tab)
            if let view = tab.terminal { view.window?.makeFirstResponder(view) }
        }
        .buttonStyle(ChromeButtonStyle())
        .help(help)
    }

    private func command(_ text: String, label: String? = nil, help: String) -> some View {
        key(label ?? text, help: help) { $0.sendCommand(text) }
    }

    private func icon(_ name: String, help: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 13.5))
                .foregroundStyle(active ? Theme.accent : Theme.secondary)
        }
        .buttonStyle(ChromeButtonStyle())
        .help(help)
    }
}
