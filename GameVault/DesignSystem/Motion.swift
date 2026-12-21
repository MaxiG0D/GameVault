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
