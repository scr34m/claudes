import SwiftUI

/// Colors and small shared views. Everything is dark-gray-based with Claude's
/// coral as the only accent, so no system blue shows up anywhere.
enum Theme {
    static let accentNS = NSColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1)
    static let accent = SwiftUI.Color(nsColor: accentNS)

    /// Soft dark gray instead of pure black, and dimmed white text, so long
    /// sessions are easier on the eyes.
    static let backgroundNS = NSColor(white: 0.11, alpha: 1)
    static let textNS = NSColor(white: 0.82, alpha: 1)

    static let background = SwiftUI.Color(nsColor: backgroundNS)
    static let chrome = SwiftUI.Color(white: 0.14)
    static let raised = SwiftUI.Color(white: 0.165)
    static let hover = SwiftUI.Color(white: 0.2)
    static let selected = SwiftUI.Color(white: 0.225)
    static let border = SwiftUI.Color.white.opacity(0.07)

    static let text = SwiftUI.Color(nsColor: textNS)
    static let secondary = SwiftUI.Color(white: 0.58)
    static let tertiary = SwiftUI.Color(white: 0.42)

    static let green = SwiftUI.Color(red: 0.56, green: 0.75, blue: 0.5)
    static let red = SwiftUI.Color(red: 0.82, green: 0.45, blue: 0.42)
    static let yellow = SwiftUI.Color(red: 0.84, green: 0.71, blue: 0.43)

    /// Green / yellow / red by how much of a budget is used.
    static func usage(_ percent: Double) -> SwiftUI.Color {
        percent > 80 ? red : percent > 60 ? yellow : secondary
    }
}

struct Hairline: View {
    var vertical = false

    var body: some View {
        Rectangle()
            .fill(Theme.border)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// Small bordered button used in the bars and panels.
struct ChromeButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        ChromeButton(configuration: configuration, prominent: prominent)
    }
}

private struct ChromeButton: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    @State private var hovering = false

    var body: some View {
        configuration.label
            .padding(.horizontal, 12)
            .frame(height: 28)
            .foregroundStyle(prominent ? SwiftUI.Color.black : hovering ? Theme.text : Theme.secondary)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(prominent ? Theme.accent.opacity(configuration.isPressed ? 0.8 : 1) : configuration.isPressed ? Theme.selected : hovering ? Theme.hover : Theme.raised)
            )
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(prominent ? .clear : Theme.border))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}
