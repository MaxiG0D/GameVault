import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension EnvironmentValues {
    @Entry var gvDarkTheme: DarkTheme = .charcoal
}

extension AppAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension DarkTheme {
    var darkBackgroundColor: Color {
        Color(red: darkBackgroundRGB.r, green: darkBackgroundRGB.g, blue: darkBackgroundRGB.b)
    }

    var darkSecondaryBackgroundColor: Color {
        Color(red: darkSecondaryRGB.r, green: darkSecondaryRGB.g, blue: darkSecondaryRGB.b)
    }

    #if canImport(UIKit)
    var secondaryUIColor: UIColor {
        let rgb = darkSecondaryRGB
        return UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
            }
            return .secondarySystemBackground
        }
    }
    #endif
}

private struct DynamicThemeColor: ShapeStyle, Hashable {
    enum Role: Hashable, Sendable {
        case background
        case secondaryBackground
    }

    let role: Role

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        if environment.colorScheme == .dark {
            let color = role == .background
                ? environment.gvDarkTheme.darkBackgroundColor
                : environment.gvDarkTheme.darkSecondaryBackgroundColor
            return color.resolve(in: environment)
        }

        #if canImport(UIKit)
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let base = role == .background
            ? UIColor.systemBackground.resolvedColor(with: lightTraits)
            : UIColor.secondarySystemBackground.resolvedColor(with: lightTraits)
        return Color(uiColor: base).resolve(in: environment)
        #else
        let base = role == .background
            ? Color(nsColor: .windowBackgroundColor)
            : Color(nsColor: .controlBackgroundColor)
        return base.resolve(in: environment)
        #endif
    }
}

extension Color {
    static var gvBackground: Color {
        Color(DynamicThemeColor(role: .background))
    }

    static var gvSecondaryBackground: Color {
        Color(DynamicThemeColor(role: .secondaryBackground))
    }

    static var gvSeparator: Color {
        #if canImport(UIKit)
        Color(.separator)
        #else
        Color(nsColor: .separatorColor)
        #endif
    }

    static var gvStar: Color {
        Color(red: 0.87, green: 0.62, blue: 0.14)
    }

    static var gvBorder: Color {
        Color.primary.opacity(0.10)
    }

    static var gvTrack: Color {
        Color.primary.opacity(0.12)
    }
}

extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: platformImage)
        #else
        self.init(nsImage: platformImage)
        #endif
    }
}

extension View {
    func gvThemeEnvironment(appearance: AppAppearance, darkTheme: DarkTheme) -> some View {
        self
            .environment(\.gvDarkTheme, darkTheme)
            .preferredColorScheme(appearance.colorScheme)
    }

    func gvTabTitle(_ title: String) -> some View {
        self
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .contentTransition(.numericText())
                }
            }
            #endif
    }
}
