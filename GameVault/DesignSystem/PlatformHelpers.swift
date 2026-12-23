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
            return UIColor(red: 0.847, green: 0.851, blue: 0.875, alpha: 1)
        }
    }
    #endif
}

private struct DynamicThemeColor: ShapeStyle, Hashable {
    enum Role: Hashable, Sendable {
        case background
        case secondaryBackground
        case cardBackground
        case frostedSurface
        case frostedBorder
        case groupedBackground
        case groupedRowBackground
        case border
        case separator
        case track
        case star
        case statusPlaying
        case statusCompleted
        case statusQueued
        case statusOnHold
        case statusDropped
    }

    let role: Role

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        if environment.colorScheme == .dark {
            let theme = environment.gvDarkTheme
            let isOLED = theme == .oled
            let color: Color
            switch role {
            case .background, .groupedBackground:
                color = theme.darkBackgroundColor
            case .secondaryBackground, .cardBackground, .groupedRowBackground:
                color = theme.darkSecondaryBackgroundColor
            case .frostedSurface:
                switch theme {
                case .charcoal:
                    color = Color(red: 0.118, green: 0.118, blue: 0.140).opacity(0.68)
                case .warm:
                    color = Color(red: 0.137, green: 0.129, blue: 0.118).opacity(0.68)
                case .oled:
                    color = Color(red: 0.086, green: 0.086, blue: 0.098).opacity(0.74)
                }
            case .frostedBorder:
                color = Color.white.opacity(0.18)
            case .border:
                color = Color.white.opacity(isOLED ? 0.16 : 0.12)
            case .separator:
                color = Color.white.opacity(isOLED ? 0.16 : 0.12)
            case .track:
                color = Color.white.opacity(isOLED ? 0.18 : 0.15)
            case .star:
                color = Color(red: 0.91, green: 0.69, blue: 0.24)
            case .statusPlaying:
                color = Color(red: 0.365, green: 0.612, blue: 1.000)
            case .statusCompleted:
                color = Color(red: 0.239, green: 0.820, blue: 0.549)
            case .statusQueued:
                color = Color(red: 0.604, green: 0.545, blue: 1.000)
            case .statusOnHold:
                color = Color(red: 0.949, green: 0.690, blue: 0.275)
            case .statusDropped:
                color = Color(red: 0.878, green: 0.478, blue: 0.518)
            }
            return color.resolve(in: environment)
        }

        let ink = Color(red: 0.11, green: 0.11, blue: 0.14)
        let color: Color
        switch role {
        case .background:
            color = Color(red: 0.906, green: 0.910, blue: 0.929) // #E7E8ED
        case .secondaryBackground:
            color = Color(red: 0.847, green: 0.851, blue: 0.875) // #D8D9DF
        case .cardBackground, .groupedRowBackground:
            color = Color(red: 0.976, green: 0.976, blue: 0.984) // #F9F9FB
        case .frostedSurface:
            color = Color.white.opacity(0.78)
        case .frostedBorder, .border:
            color = ink.opacity(0.11)
        case .groupedBackground:
            color = Color(red: 0.906, green: 0.910, blue: 0.929) // #E7E8ED
        case .separator:
            color = ink.opacity(0.12)
        case .track:
            color = ink.opacity(0.13)
        case .star:
            color = Color(red: 0.85, green: 0.60, blue: 0.11)
        case .statusPlaying:
            color = Color(red: 0.169, green: 0.424, blue: 0.902)
        case .statusCompleted:
            color = Color(red: 0.118, green: 0.557, blue: 0.353)
        case .statusQueued:
            color = Color(red: 0.420, green: 0.341, blue: 0.878)
        case .statusOnHold:
            color = Color(red: 0.784, green: 0.490, blue: 0.086)
        case .statusDropped:
            color = Color(red: 0.722, green: 0.322, blue: 0.361)
        }
        return color.resolve(in: environment)
    }
}

extension GameStatus {
    var tintColor: Color {
        switch self {
        case .playing: Color(DynamicThemeColor(role: .statusPlaying))
        case .completed: Color(DynamicThemeColor(role: .statusCompleted))
        case .queued: Color(DynamicThemeColor(role: .statusQueued))
        case .onHold: Color(DynamicThemeColor(role: .statusOnHold))
        case .dropped: Color(DynamicThemeColor(role: .statusDropped))
        }
    }

    /// Fill for solid pills with white text. Stays deep in dark mode, where `tintColor` is too bright for white.
    var solidFillColor: Color {
        switch self {
        case .playing: Color(red: 0.169, green: 0.424, blue: 0.902)
        case .completed: Color(red: 0.118, green: 0.557, blue: 0.353)
        case .queued: Color(red: 0.420, green: 0.341, blue: 0.878)
        case .onHold: Color(red: 0.690, green: 0.420, blue: 0.060)
        case .dropped: Color(red: 0.722, green: 0.322, blue: 0.361)
        }
    }

    var bannerDotColor: Color {
        switch self {
        case .playing: Color(red: 0.490, green: 0.706, blue: 1.000)   // #7DB4FF
        case .completed: Color(red: 0.290, green: 0.898, blue: 0.612) // #4AE59C
        case .queued: Color(red: 0.706, green: 0.659, blue: 1.000)    // #B4A8FF
        case .onHold: Color(red: 0.969, green: 0.765, blue: 0.384)    // #F7C362
        case .dropped: Color(red: 0.941, green: 0.549, blue: 0.588)   // #F08C96
        }
    }
}

extension Color {
    static var gvBackground: Color {
        Color(DynamicThemeColor(role: .background))
    }

    static var gvSecondaryBackground: Color {
        Color(DynamicThemeColor(role: .secondaryBackground))
    }

    static var gvCardBackground: Color {
        Color(DynamicThemeColor(role: .cardBackground))
    }

    static var gvFrostedSurface: Color {
        Color(DynamicThemeColor(role: .frostedSurface))
    }

    static var gvFrostedBorder: Color {
        Color(DynamicThemeColor(role: .frostedBorder))
    }

    static var gvGroupedBackground: Color {
        Color(DynamicThemeColor(role: .groupedBackground))
    }

    static var gvGroupedRowBackground: Color {
        Color(DynamicThemeColor(role: .groupedRowBackground))
    }

    static var gvSeparator: Color {
        Color(DynamicThemeColor(role: .separator))
    }

    static var gvStar: Color {
        Color(DynamicThemeColor(role: .star))
    }

    static var gvBorder: Color {
        Color(DynamicThemeColor(role: .border))
    }

    static var gvTrack: Color {
        Color(DynamicThemeColor(role: .track))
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

/// Keeps pointer hover inside one row, so scrolling under a resting pointer redraws that row and not the whole screen.
struct GVHoverReader<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content

    @State private var isHovered = false

    var body: some View {
        content(isHovered)
            #if os(macOS)
            .onHover { isHovered = $0 }
            #endif
    }
}

/// The first row under the title bar (filters, year pills, section header) sits at the same height on every tab.
enum GVHeaderRow {
    static let height: CGFloat = 32
    #if os(macOS)
    static let topInset: CGFloat = 12
    #else
    static let topInset: CGFloat = 4
    #endif
}

extension View {
    func gvHeaderRow() -> some View {
        frame(minHeight: GVHeaderRow.height)
    }

    func gvThemeEnvironment(appearance: AppAppearance, darkTheme: DarkTheme) -> some View {
        self
            .environment(\.gvDarkTheme, darkTheme)
            .preferredColorScheme(appearance.colorScheme)
    }

    @ViewBuilder
    func gvGroupedFormStyle() -> some View {
        #if os(iOS)
        self
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Color.gvGroupedBackground)
        #else
        self
            .formStyle(.grouped)
        #endif
    }

    @ViewBuilder
    func gvGroupedRowBackground() -> some View {
        #if os(iOS)
        self
            .listRowBackground(Color.gvGroupedRowBackground)
        #else
        self
        #endif
    }

    /// Dissolves scrolling content under the macOS toolbar and the iPad tab bar, so it never collides with the tab names or the clock.
    @ViewBuilder
    func gvToolbarFade() -> some View {
        #if os(macOS)
        self
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: 0.55),
                            .init(color: .black, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 60)
                    Color.black
                }
                .ignoresSafeArea()
            }
        #else
        modifier(TabBarFade())
        #endif
    }

    func gvTabTitle(_ title: String) -> some View {
        self
            .navigationTitle(title)
            #if os(macOS)
            // The floating tab bar already names the screen; keep the title for the Window menu only.
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            #endif
            #if os(iOS)
            .modifier(TabTitleBar(title: title))
            #endif
    }
}

#if os(iOS)
/// The iPad's floating tab bar, and how scrolling content dissolves behind it.
enum TopTabBar {
    /// Narrow windows move the tab bar to the bottom.
    @MainActor
    static func isShown(_ sizeClass: UserInterfaceSizeClass?) -> Bool {
        UIDevice.current.userInterfaceIdiom == .pad && sizeClass == .regular
    }

    /// Clear behind the clock, then eased in behind the tab bar so the fade has no visible edge.
    static func fade(strength: CGFloat = 1) -> LinearGradient {
        let stops: [(location: CGFloat, opacity: CGFloat)] = [(0.35, 0), (0.55, 0.08), (0.72, 0.3), (0.87, 0.7), (1, 1)]
        return LinearGradient(
            stops: stops.map { .init(color: .black.opacity(1 - (1 - $0.opacity) * strength), location: $0.location) },
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private struct TabBarFade: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            let isOn = TopTabBar.isShown(horizontalSizeClass)

            content
                .scrollEdgeEffectHidden(isOn, for: .top)
                .mask {
                    GeometryReader { proxy in
                        VStack(spacing: 0) {
                            TopTabBar.fade(strength: isOn ? 1 : 0)
                                .frame(height: proxy.safeAreaInsets.top)
                            Color.black
                        }
                        .ignoresSafeArea()
                    }
                }
        } else {
            content
        }
    }
}

/// The tab bar at the top already names the page, so a title there would only add a second bar over the content.
private struct TabTitleBar: ViewModifier {
    let title: String

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        let tabBarNamesPage = TopTabBar.isShown(horizontalSizeClass)

        content
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: tabBarNamesPage ? .title : nil)
            .toolbar {
                if !tabBarNamesPage {
                    ToolbarItem(placement: .principal) {
                        Text(title)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .contentTransition(.numericText())
                    }
                }
            }
    }
}
#endif

#if os(iOS)
/// Turns false as a page starts to leave. `onDisappear` waits until it is gone.
struct ScreenPresence: UIViewControllerRepresentable {
    @Binding var isOnScreen: Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onChange = { isOnScreen = $0 }
    }

    final class Controller: UIViewController {
        var onChange: (Bool) -> Void = { _ in }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            onChange(true)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // A page dragged back may spring into place again, so it hasn't left until the finger lets it go.
            if let transition = transitionCoordinator, transition.isInteractive {
                transition.notifyWhenInteractionChanges { [weak self] context in
                    if !context.isCancelled { self?.onChange(false) }
                }
            } else {
                onChange(false)
            }
        }
    }
}

/// Colors the clock and battery alone. SwiftUI can only do it together with the toolbar and tab bar.
@MainActor
enum StatusBarTint {
    private static var owner: UUID?
    private static var style: UIStatusBarStyle = .default
    private static var answering: Set<ObjectIdentifier> = []

    static func set(_ scheme: ColorScheme?, for id: UUID) {
        guard let scheme else { return release(id) }
        owner = id
        apply(scheme == .dark ? .lightContent : .darkContent)
    }

    static func release(_ id: UUID) {
        guard owner == id else { return }
        owner = nil
        apply(.default)
    }

    private static func apply(_ newStyle: UIStatusBarStyle) {
        guard newStyle != style else { return }
        style = newStyle
        let roots = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
        for root in roots {
            answerForStatusBar(type(of: root))
            UIView.animate(withDuration: 0.25) { root.setNeedsStatusBarAppearanceUpdate() }
        }
    }

    /// The window's root controller belongs to SwiftUI, so it is taught to answer with `style`.
    private static func answerForStatusBar(_ type: UIViewController.Type) {
        guard answering.insert(ObjectIdentifier(type)).inserted else { return }
        let ownStyle = #selector(getter: UIViewController.preferredStatusBarStyle)
        let child = #selector(getter: UIViewController.childForStatusBarStyle)
        guard let styleMethod = class_getInstanceMethod(type, ownStyle),
              let childMethod = class_getInstanceMethod(type, child) else { return }

        typealias ChildGetter = @convention(c) (UIViewController, Selector) -> UIViewController?
        typealias StyleGetter = @convention(c) (UIViewController, Selector) -> UIStatusBarStyle
        let systemStyle = unsafeBitCast(method_getImplementation(styleMethod), to: StyleGetter.self)
        let systemChild = unsafeBitCast(method_getImplementation(childMethod), to: ChildGetter.self)

        let styleBlock: @convention(block) (UIViewController) -> UIStatusBarStyle = { controller in
            style == .default ? systemStyle(controller, ownStyle) : style
        }
        let childBlock: @convention(block) (UIViewController) -> UIViewController? = { controller in
            style == .default ? systemChild(controller, child) : nil
        }
        class_replaceMethod(type, ownStyle, imp_implementationWithBlock(styleBlock), method_getTypeEncoding(styleMethod))
        class_replaceMethod(type, child, imp_implementationWithBlock(childBlock), method_getTypeEncoding(childMethod))
    }
}
#endif
