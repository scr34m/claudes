import SwiftUI

/// Shown in an empty tab: pick a folder to start claude in.
struct StartView: View {
    @Environment(AppState.self) private var state
    let tab: TerminalTab?
    @State private var dropTargeted = false

    var body: some View {
        @Bindable var state = state
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .center, spacing: 14) {
                Text(">_")
                    .font(.system(size: 19, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Claudes")
                        .font(.system(size: 22, weight: .semibold))
                    Text("Válassz egy mappát, vagy húzd ide a Finderből")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                ProfileMenu()
                Button {
                    state.chooseFolder(for: tab)
                } label: {
                    Label("Mappa megnyitása", systemImage: "folder.badge.plus")
                }
                .buttonStyle(ChromeButtonStyle(prominent: true))
                .font(.system(size: 13.5, weight: .medium))
                .help("⌘O")
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("KORÁBBI MAPPÁK")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                    Spacer()
                    if state.recents.contains(where: { !$0.exists }) {
                        Button("Nem létezők törlése") { state.removeMissingRecents() }
                            .buttonStyle(.plain)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .padding(.horizontal, 4)

                if state.recents.isEmpty {
                    Text("Még nincs korábbi mappa")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .background(card)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(state.recents.enumerated()), id: \.element.id) { index, recent in
                                if index > 0 { Hairline().padding(.leading, 46) }
                                RecentRow(recent: recent) { profile in
                                    state.open(folder: recent.path, in: tab, profile: profile ?? recent.profile)
                                }
                            }
                        }
                        .padding(4)
                    }
                    .scrollIndicators(.never)
                    .background(card)
                }
            }

            Toggle(isOn: $state.remoteByDefault) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remote Control az új sessionöknél")
                        .font(.system(size: 13.5))
                    Text("claude.ai webes felületről vagy a mobil appból is elérhető lesz")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.tertiary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .onChange(of: state.remoteByDefault) { state.save() }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 36)
        .onAppear { state.refreshProfiles() }
        .frame(maxWidth: 720, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .padding(10)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { $0.hasDirectoryPath }) else { return false }
            state.open(folder: url.path, in: tab)
            return true
        } isTargeted: { dropTargeted = $0 }
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Theme.chrome)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
    }
}

private struct RecentRow: View {
    @Environment(AppState.self) private var state
    let recent: RecentFolder
    /// nil: the profile the folder was last opened with.
    let open: (Profile?) -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: recent.exists ? "folder" : "questionmark.folder")
                .font(.system(size: 15.5))
                .foregroundStyle(hovering && recent.exists ? Theme.accent : Theme.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(recent.name)
                    .font(.system(size: 14.5, weight: .medium))
                Text(recent.path.replacingOccurrences(of: Paths.home.path, with: "~"))
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 12)
            if state.profiles.count > 1 || !recent.profile.isStandard {
                ProfileBadge(profile: recent.profile)
            }
            Text(recent.lastOpened, format: .relative(presentation: .named))
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.tertiary)
            Button {
                state.removeRecent(recent)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(hovering ? Theme.selected : .clear))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.secondary)
            .opacity(hovering ? 1 : 0)
            .help("Törlés a listából")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 7).fill(hovering ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .opacity(recent.exists ? 1 : 0.45)
        .onTapGesture { if recent.exists { open(nil) } }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Megnyitás") { open(nil) }.disabled(!recent.exists)
            if state.profiles.count > 1 {
                Menu("Megnyitás profillal") {
                    ForEach(state.profiles) { profile in
                        Button(profile.name + (profile == recent.profile ? "  ✓" : "")) { open(profile) }
                    }
                }
                .disabled(!recent.exists)
            }
            Button("Megnyitás Finderben") { NSWorkspace.shared.open(URL(fileURLWithPath: recent.path)) }.disabled(!recent.exists)
            Divider()
            Button("Törlés a listából") { state.removeRecent(recent) }
        }
    }
}

/// Picks the Claude config folder (account) new folders are opened with.
private struct ProfileMenu: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Menu {
            Section("Megnyitás ezzel a profillal") {
                ForEach(state.profiles) { profile in
                    Toggle(isOn: Binding(get: { state.defaultProfile == profile }, set: { _ in state.setDefaultProfile(profile) })) {
                        Text(profile.name)
                        Text(profile.displayPath)
                    }
                }
            }
            Divider()
            Button("Config mappa hozzáadása…") { state.addProfileFolder() }
            let custom = state.profiles.filter(state.isCustomProfile)
            if !custom.isEmpty {
                Menu("Eltávolítás a listából") {
                    ForEach(custom) { profile in
                        Button(profile.name) { state.removeProfileFolder(profile) }
                    }
                }
            }
        } label: {
            Label(state.defaultProfile.name, systemImage: "person.crop.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .font(.system(size: 13.5))
        .help("Claude profil (CLAUDE_CONFIG_DIR): \(state.defaultProfile.displayPath)")
    }
}

struct ProfileBadge: View {
    let profile: Profile

    var body: some View {
        Text(profile.name)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Theme.raised))
            .overlay(Capsule().stroke(Theme.border))
            .help(profile.displayPath)
    }
}
