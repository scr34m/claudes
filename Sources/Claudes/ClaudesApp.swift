import SwiftUI

@main
struct ClaudesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Claudes", id: "main") {
            MainView()
                .environment(delegate.state)
                .preferredColorScheme(.dark)
                .frame(minWidth: 820, minHeight: 480)
        }
        .commands { AppCommands(state: delegate.state) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        state.installKeyMonitor()
    }

    func applicationWillTerminate(_ notification: Notification) {
        state.save()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

/// Menu entries. The shortcuts themselves are handled by the key monitor in
/// AppState so they work while the terminal has focus; these are for discovery.
struct AppCommands: Commands {
    let state: AppState

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Új tab  ⌘T") { state.newTab() }
            Button("Mappa megnyitása…  ⌘O") { state.chooseFolder() }
            Button("Tab bezárása  ⌘W") { state.closeSelected() }
        }
        CommandGroup(after: .sidebar) {
            Button("Oldalsáv  ⌘B") { state.sidebarVisible.toggle(); state.save() }
            Divider()
            Button("Nagyobb betű  ⌘+") { state.changeFont(by: 1) }
            Button("Kisebb betű  ⌘-") { state.changeFont(by: -1) }
            Button("Alap betűméret  ⌘0") { state.changeFont(by: 0) }
        }
    }
}
