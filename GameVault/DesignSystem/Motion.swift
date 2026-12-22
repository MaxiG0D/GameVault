import SwiftUI

enum Motion {
    static let heroPromote = Animation.spring(response: 0.44, dampingFraction: 0.84)
    static let panel = Animation.spring(duration: 0.32, bounce: 0.0)
    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.82)
    static let progress = Animation.spring(response: 0.40, dampingFraction: 0.88)
    static let gentle = Animation.easeInOut(duration: 0.22)
    static let fade = Animation.easeOut(duration: 0.18)

    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}

struct TactileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var pressedScale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? 0.82 : 1.0)
            .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// Settles a just-added cover into its place: lifted, then down with a shadow.
private struct GVLanding: ViewModifier {
    let id: UUID

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLifted = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isLifted ? 1.15 : 1)
            .shadow(color: .black.opacity(isLifted ? 0.32 : 0), radius: isLifted ? 16 : 0, y: isLifted ? 10 : 0)
            .task(id: coordinator.landingGameID == id) {
                guard coordinator.landingGameID == id, !reduceMotion else {
                    isLifted = false
                    return
                }
                isLifted = true
                // Gives the list time to scroll the cell into view.
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(Motion.heroPromote) { isLifted = false }
            }
    }
}

private struct GVScrollsToLanding: ViewModifier {
    let proxy: ScrollViewProxy

    @Environment(AppCoordinator.self) private var coordinator

    func body(content: Content) -> some View {
        content
            .task(id: coordinator.landingGameID) {
                guard let id = coordinator.landingGameID else { return }
                try? await Task.sleep(for: .milliseconds(50))
                proxy.scrollTo(id, anchor: .center)
            }
    }
}

extension View {
    func gvLanding(_ id: UUID) -> some View {
        modifier(GVLanding(id: id))
    }

    func gvScrollsToLanding(_ proxy: ScrollViewProxy) -> some View {
        modifier(GVScrollsToLanding(proxy: proxy))
    }
}
