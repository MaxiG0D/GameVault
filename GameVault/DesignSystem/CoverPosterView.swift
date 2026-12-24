import SwiftUI

enum CoverElevation {
    case none
    case subtle
    case hero
}

/// A cover's corners, edge and shadow as drawn, so the cover that flies between a card and its page can leave and
/// land looking exactly like the one it stands in for.
struct CoverLook: Equatable {
    var cornerRadius: CGFloat
    /// 0 is the plain border, 1 the white edge of a hero cover.
    var edge: CGFloat = 0
    var edgeOpacity: CGFloat = 0.30
    var shadowOpacity: CGFloat = 0
    var shadowRadius: CGFloat = 0
    var shadowY: CGFloat = 0

    init(_ elevation: CoverElevation, cornerRadius: CGFloat, isDark: Bool) {
        self.cornerRadius = cornerRadius
        edgeOpacity = isDark ? 0.24 : 0.30
        switch elevation {
        case .none:
            break
        case .subtle:
            (shadowOpacity, shadowRadius, shadowY) = (isDark ? 0.34 : 0.13, 5, 2.5)
        case .hero:
            edge = 1
            (shadowOpacity, shadowRadius, shadowY) = (isDark ? 0.54 : 0.30, 14, 7)
        }
    }

    func mixed(with other: CoverLook, by t: CGFloat) -> CoverLook {
        func mix(_ part: KeyPath<CoverLook, CGFloat>) -> CGFloat {
            self[keyPath: part] + (other[keyPath: part] - self[keyPath: part]) * t
        }
        var look = self
        look.cornerRadius = mix(\.cornerRadius)
        look.edge = mix(\.edge)
        look.edgeOpacity = mix(\.edgeOpacity)
        look.shadowOpacity = mix(\.shadowOpacity)
        look.shadowRadius = mix(\.shadowRadius)
        look.shadowY = mix(\.shadowY)
        return look
    }

    var edgeColor: Color {
        let hero = Color.white.opacity(edgeOpacity)
        if edge <= 0 { return .gvBorder }
        return edge >= 1 ? hero : Color.gvBorder.mix(with: hero, by: edge)
    }
}

/// Says how a cover is drawn to whatever wraps it.
struct CoverLookKey: PreferenceKey {
    static let defaultValue: CoverLook? = nil
    static func reduce(value: inout CoverLook?, nextValue: () -> CoverLook?) { value = value ?? nextValue() }
}

struct CoverPosterView: View {
    let title: String
    let urlString: String?
    var width: CGFloat? = nil
    var cornerRadius: CGFloat = 6
    var badgeText: String? = nil
    var elevation: CoverElevation = .none
    /// Takes the place of `cornerRadius` and `elevation` while the cover flies.
    var flyingLook: CoverLook? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var loadedImage: PlatformImage?
    @State private var loadedURLString: String?

    private var displayImage: PlatformImage? {
        guard let urlString, !urlString.isEmpty else { return nil }
        if let memoryHit = CoverImageCache.shared.memoryCachedImage(for: urlString) {
            return memoryHit
        }
        return loadedURLString == urlString ? loadedImage : nil
    }

    private var monogram: String {
        let words = title
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
        let chars = words.compactMap { $0.first }.map { String($0).uppercased() }
        return chars.isEmpty ? "G" : chars.joined()
    }

    var body: some View {
        let look = flyingLook ?? CoverLook(elevation, cornerRadius: cornerRadius, isDark: colorScheme == .dark)
        let shape = RoundedRectangle(cornerRadius: look.cornerRadius, style: .continuous)
        Color.gvSecondaryBackground
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .frame(width: width)
            .overlay {
                if let image = displayImage {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: "gamecontroller")
                            .font(.system(size: width.map { max(11, min(20, $0 * 0.24)) } ?? 16, weight: .regular))
                            .foregroundStyle(.tertiary)
                        if (width ?? 60) >= 48 {
                            Text(monogram)
                                .font(.caption2.weight(.semibold))
                                .tracking(1.1)
                                .foregroundStyle(.secondary)
                        }
                        if width == nil || (width ?? 0) >= 88 {
                            Text(title)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .padding(.horizontal, 8)
                        }
                    }
                    .padding(6)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let badgeText, !badgeText.isEmpty {
                    Text(badgeText)
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Color.black.opacity(0.76), in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                        )
                        .padding(7)
                }
            }
            .clipShape(shape)
            .contentShape(shape)
            .overlay { shape.strokeBorder(look.edgeColor, lineWidth: 0.5) }
            // Shadow a plain shape behind the cover. A shadow on the cover itself is redrawn every frame and drops scrolling below 120 Hz.
            .background {
                if look.shadowOpacity > 0 {
                    shape
                        .fill(Color.gvSecondaryBackground)
                        .shadow(color: .black.opacity(look.shadowOpacity), radius: look.shadowRadius, x: 0, y: look.shadowY)
                }
            }
            .preference(key: CoverLookKey.self, value: look)
            .task(id: urlString) {
                guard let urlString, !urlString.isEmpty else {
                    loadedImage = nil
                    loadedURLString = nil
                    return
                }
                if let memoryHit = CoverImageCache.shared.memoryCachedImage(for: urlString) {
                    loadedURLString = urlString
                    loadedImage = memoryHit
                    return
                }
                loadedImage = nil
                loadedURLString = nil
                let loaded = await CoverImageCache.shared.loadImage(from: urlString)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion)) {
                    loadedURLString = urlString
                    loadedImage = loaded
                }
            }
    }
}

struct GameDetailLowerBackdrop: View {
    let image: PlatformImage?
    let style: CoverBackdropStyle

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gvDarkTheme) private var darkTheme

    var body: some View {
        ZStack {
            Color.gvBackground

            if let image, style == .fullContinuation || style == .ambientGlow {
                GeometryReader { proxy in
                    if proxy.size.width > 0, proxy.size.height > 0 {
                        let isFull = style == .fullContinuation
                        let blurRadius: CGFloat = isFull ? 11 : 22
                        let saturation: Double = isFull ? 1.22 : 1.24
                        let opacity: Double = isFull
                            ? (colorScheme == .dark ? 0.72 : 0.68)
                            : (colorScheme == .dark ? 0.32 : 0.24)

                        ZStack {
                            Image(platformImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: proxy.size.width + 44, height: proxy.size.height + 44)
                                .blur(radius: blurRadius)
                                .saturation(saturation)
                                .opacity(opacity)
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .clipped()
                                .drawingGroup()

                            scrimGradient(isFull: isFull)
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func scrimGradient(isFull: Bool) -> LinearGradient {
        if isFull {
            if colorScheme == .dark {
                if darkTheme == .oled {
                    return LinearGradient(
                        stops: [
                            .init(color: Color.black.opacity(0.54), location: 0),
                            .init(color: Color.black.opacity(0.66), location: 0.52),
                            .init(color: Color.black.opacity(0.76), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                return LinearGradient(
                    stops: [
                        .init(color: Color.gvBackground.opacity(0.48), location: 0),
                        .init(color: Color.gvBackground.opacity(0.62), location: 0.52),
                        .init(color: Color.gvBackground.opacity(0.72), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            return LinearGradient(
                stops: [
                    .init(color: Color.gvBackground.opacity(0.46), location: 0),
                    .init(color: Color.gvBackground.opacity(0.60), location: 0.48),
                    .init(color: Color.gvBackground.opacity(0.70), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        return LinearGradient(
            stops: [
                .init(color: Color.gvBackground.opacity(0.18), location: 0),
                .init(color: Color.gvBackground.opacity(0.34), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

struct GameHeroBannerLayer: View {
    let image: PlatformImage
    let style: CoverBackdropStyle

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height

            if w > 0, h > 0 {
                ZStack(alignment: .top) {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: w + 18, height: h + 18, alignment: .top)
                        .offset(y: -h * 0.08)
                        .blur(radius: 3)
                        .saturation(style == .featheredHero ? 1.20 : 1.18)
                        .frame(width: w, height: h)
                        .clipped()
                        .drawingGroup()

                    scrimGradient
                }
                .frame(width: w, height: h)
                .clipped()
                .mask(verticalMask)
            }
        }
        .allowsHitTesting(false)
    }

    /// Whether white reads better than black where the closed Duo's clock sits on the banner.
    static func isDarkBehindClock(_ cover: CGImage) -> Bool? {
        let width = CGFloat(cover.width), height = CGFloat(cover.height)
        let area = CGRect(x: width * 0.80, y: height * 0.30, width: width * 0.18, height: height * 0.17)
        var pixel: UInt8 = 0
        let drawn = withUnsafeMutableBytes(of: &pixel) { buffer -> Bool in
            guard let crop = cover.cropping(to: area), let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        // The banner's own shade takes a little under half the light there.
        return drawn ? Double(pixel) / 255 * 0.55 + 0.03 < 0.46 : nil
    }

    private var scrimGradient: LinearGradient {
        if style == .featheredHero {
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 0.04, green: 0.04, blue: 0.06).opacity(0.10), location: 0.00),
                    .init(color: Color(red: 0.04, green: 0.04, blue: 0.06).opacity(0.28), location: 0.36),
                    .init(color: Color(red: 0.05, green: 0.05, blue: 0.08).opacity(0.52), location: 0.54),
                    .init(color: Color.gvBackground.opacity(0.68), location: 0.76),
                    .init(color: Color.gvBackground, location: 1.00)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        return LinearGradient(
            stops: [
                .init(color: Color(red: 0.04, green: 0.04, blue: 0.06).opacity(0.10), location: 0.00),
                .init(color: Color(red: 0.04, green: 0.04, blue: 0.06).opacity(0.26), location: 0.48),
                .init(color: Color(red: 0.04, green: 0.04, blue: 0.06).opacity(0.60), location: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var verticalMask: LinearGradient {
        switch style {
        case .featheredHero:
            return LinearGradient(
                stops: [
                    .init(color: .black, location: 0.00),
                    .init(color: .black, location: 0.48),
                    .init(color: .black.opacity(0.72), location: 0.70),
                    .init(color: .black.opacity(0.22), location: 0.88),
                    .init(color: .clear, location: 1.00)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .ambientGlow:
            return LinearGradient(
                stops: [
                    .init(color: .black, location: 0.00),
                    .init(color: .black, location: 0.74),
                    .init(color: .clear, location: 1.00)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .fullContinuation, .off:
            return LinearGradient(
                stops: [
                    .init(color: .black, location: 0.00),
                    .init(color: .black, location: 0.84),
                    .init(color: .clear, location: 1.00)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

/// One-pass hairline. `Divider().overlay(_:)` stacks on the system divider and renders too heavy.
struct GVHairline: View {
    var body: some View {
        Color.gvSeparator
            .frame(maxWidth: .infinity)
            .frame(height: 0.5)
            .accessibilityHidden(true)
    }
}

/// Canvas background tinted from the top by a heavily blurred cover, so color comes from the game itself.
/// Pass a URL only when one game is the focus: the active game on Now, or the open game in a list.
struct CanvasCoverWash: View {
    let urlString: String?

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var image: PlatformImage?

    private var isEnabled: Bool {
        coordinator.coverBackdropStyle != .off && !reduceTransparency
    }

    var body: some View {
        Color.gvBackground
            .overlay(alignment: .top) {
                if isEnabled, let image {
                    Color.clear
                        .frame(height: 460)
                        .overlay {
                            Image(platformImage: image)
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 70, opaque: true)
                                .saturation(1.25)
                        }
                        .clipped()
                        .opacity(colorScheme == .dark ? 0.32 : 0.34)
                        .mask {
                            LinearGradient(
                                stops: [
                                    .init(color: .black, location: 0),
                                    .init(color: .black.opacity(0.62), location: 0.40),
                                    .init(color: .black.opacity(0.18), location: 0.75),
                                    .init(color: .clear, location: 1)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                        // New identity per cover, so switching games crossfades.
                        .id(ObjectIdentifier(image))
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: urlString) {
                let loaded = await CoverImageCache.shared.loadImage(from: urlString)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                    image = loaded
                }
            }
    }
}
