import Foundation

enum AppConstants {
    static let appGroupID = "group.com.maxgariepy.GameVault"
    static let cloudKitContainerID = "iCloud.com.maxgariepy.GameVault"
    static let widgetKindHero = "GameVaultPlayingHeroWidget"
    static let widgetKindStack = "GameVaultPlayingStackWidget"
    static let storeFileName = "GameVault.store"
    static let appAppearanceDefaultsKey = "gamevault.appAppearance"
    static let darkThemeDefaultsKey = "gamevault.darkTheme"
    static let hasDismissedSampleDataKey = "gamevault.hasDismissedSampleData"
    static let coverBackdropStyleDefaultsKey = "gamevault.coverBackdropStyle"

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }
}

enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    static func saved() -> AppAppearance {
        guard let raw = AppConstants.sharedDefaults.string(forKey: AppConstants.appAppearanceDefaultsKey),
              let value = AppAppearance(rawValue: raw) else {
            return .system
        }
        return value
    }

    func save() {
        AppConstants.sharedDefaults.set(rawValue, forKey: AppConstants.appAppearanceDefaultsKey)
    }
}

enum DarkTheme: String, CaseIterable, Identifiable, Sendable {
    case charcoal
    case warm
    case oled

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .charcoal: "Charcoal"
        case .warm: "Warm Dark"
        case .oled: "True Black"
        }
    }

    var subtitle: String {
        switch self {
        case .charcoal: "Balanced neutral dark"
        case .warm: "Soft ink undertone"
        case .oled: "Pure black for OLED"
        }
    }

    var darkBackgroundRGB: (r: Double, g: Double, b: Double) {
        switch self {
        case .charcoal: (0.075, 0.075, 0.086)
        case .warm: (0.090, 0.086, 0.078)
        case .oled: (0.0, 0.0, 0.0)
        }
    }

    var darkSecondaryRGB: (r: Double, g: Double, b: Double) {
        switch self {
        case .charcoal: (0.118, 0.118, 0.133)
        case .warm: (0.137, 0.129, 0.118)
        case .oled: (0.110, 0.110, 0.118)
        }
    }

    static func saved() -> DarkTheme {
        guard let raw = AppConstants.sharedDefaults.string(forKey: AppConstants.darkThemeDefaultsKey),
              let value = DarkTheme(rawValue: raw) else {
            return .charcoal
        }
        return value
    }

    func save() {
        AppConstants.sharedDefaults.set(rawValue, forKey: AppConstants.darkThemeDefaultsKey)
    }
}

enum CoverBackdropStyle: String, CaseIterable, Identifiable, Sendable {
    case featheredHero
    case fullContinuation
    case ambientGlow
    case off

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .featheredHero: "Tall Feathered Hero"
        case .fullContinuation: "Hero + Continuation"
        case .ambientGlow: "Hero + Ambient Glow"
        case .off: "Off"
        }
    }

    var subtitle: String {
        switch self {
        case .featheredHero: "Crisp 3px artwork melting smoothly past metrics into the canvas"
        case .fullContinuation: "Crisp hero banner flowing into softly blurred cover art"
        case .ambientGlow: "Crisp hero with a subtle full-pane color tint"
        case .off: "Solid warm canvas without cover backdrops"
        }
    }

    var systemImage: String {
        switch self {
        case .featheredHero: "rectangle.tophalf.inset.filled"
        case .fullContinuation: "photo.artframe"
        case .ambientGlow: "sparkles"
        case .off: "square"
        }
    }

    static func saved() -> CoverBackdropStyle {
        guard let raw = AppConstants.sharedDefaults.string(forKey: AppConstants.coverBackdropStyleDefaultsKey),
              let value = CoverBackdropStyle(rawValue: raw) else {
            return .featheredHero
        }
        return value
    }

    func save() {
        AppConstants.sharedDefaults.set(rawValue, forKey: AppConstants.coverBackdropStyleDefaultsKey)
    }
}
