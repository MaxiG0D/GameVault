import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum AppIconChoice: String, CaseIterable, Identifiable, Sendable {
    case shelf
    case archiveBox
    case progressDock

    static let defaultIcon: AppIconChoice = .shelf
    private static let storageKey = "selectedAppIcon"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shelf: "Shelf"
        case .archiveBox: "Archive Box"
        case .progressDock: "Progress Dock"
        }
    }

    var subtitle: String {
        switch self {
        case .shelf: "Matte pearl shelf & controller"
        case .archiveBox: "Petrol-teal cartridge vault"
        case .progressDock: "Slate shelf & progress bar"
        }
    }

    /// Name passed to `UIApplication.setAlternateIconName(_:)`. `nil` resets to primary `AppIcon`.
    var alternateIconName: String? {
        switch self {
        case .shelf: nil
        case .archiveBox: "AppIcon-ArchiveBox"
        case .progressDock: "AppIcon-ProgressDock"
        }
    }

    var previewAssetName: String {
        switch self {
        case .shelf: "IconPreview-Shelf"
        case .archiveBox: "IconPreview-ArchiveBox"
        case .progressDock: "IconPreview-ProgressDock"
        }
    }

    var dockAssetName: String {
        switch self {
        case .shelf: "DockIcon-Shelf"
        case .archiveBox: "DockIcon-ArchiveBox"
        case .progressDock: "DockIcon-ProgressDock"
        }
    }

    static func stored() -> AppIconChoice {
        guard let raw = UserDefaults.standard.string(forKey: storageKey),
              let choice = AppIconChoice(rawValue: raw) else {
            return defaultIcon
        }
        return choice
    }

    @MainActor
    static func current() -> AppIconChoice {
        #if canImport(UIKit)
        if let activeName = UIApplication.shared.alternateIconName,
           let matched = allCases.first(where: { $0.alternateIconName == activeName }) {
            return matched
        }
        return .defaultIcon
        #else
        return stored()
        #endif
    }

    @MainActor
    func apply() async throws {
        #if canImport(UIKit)
        let application = UIApplication.shared
        guard application.supportsAlternateIcons else {
            return
        }
        if application.alternateIconName != alternateIconName {
            try await application.setAlternateIconName(alternateIconName)
        }
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
        #elseif canImport(AppKit)
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
        DockIconController.shared.show(self)
        #endif
    }

    @MainActor
    static func restore() async {
        #if canImport(AppKit) && !canImport(UIKit)
        try? await stored().apply()
        #endif
    }
}

#if canImport(AppKit) && !canImport(UIKit)
@MainActor
private final class DockIconController {
    static let shared = DockIconController()

    private var currentIcon: AppIconChoice = .defaultIcon
    private var observation: NSKeyValueObservation?

    func show(_ icon: AppIconChoice) {
        currentIcon = icon
        if observation == nil {
            observation = NSApplication.shared.observe(\.effectiveAppearance) { _, _ in
                Task { @MainActor in
                    DockIconController.shared.update()
                }
            }
        }
        update()
    }

    private func update() {
        // The default is the bundle icon, which macOS already draws light or dark.
        guard currentIcon != .defaultIcon else {
            NSApplication.shared.applicationIconImage = nil
            return
        }
        guard let source = NSImage(named: currentIcon.dockAssetName) else { return }
        let appearance = NSApplication.shared.effectiveAppearance
        let rendered = NSImage(size: source.size, flipped: false) { rect in
            appearance.performAsCurrentDrawingAppearance {
                source.draw(in: rect)
            }
            return true
        }
        NSApplication.shared.applicationIconImage = rendered
    }
}
#endif
