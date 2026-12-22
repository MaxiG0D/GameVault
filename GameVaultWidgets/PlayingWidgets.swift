import SwiftUI
import WidgetKit

struct PlayingHeroWidget: Widget {
    let kind: String = AppConstants.widgetKindHero

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PlayingTimelineProvider()) { entry in
            PlayingHeroWidgetView(entry: entry)
                .preferredColorScheme(entry.appAppearance.widgetColorScheme)
                .containerBackground(for: .widget) {
                    WidgetThemeBackground(
                        darkTheme: entry.darkTheme,
                        appAppearance: entry.appAppearance,
                        backdropURLString: entry.activeGames.first?.coverURLString,
                        coverBackdropStyle: entry.coverBackdropStyle,
                        plainOnMedium: entry.activeGames.count > 1
                    )
                }
        }
        .configurationDisplayName("Playing")
        .description("Track the games you are currently playing.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct PlayingStackWidget: Widget {
    let kind: String = AppConstants.widgetKindStack

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PlayingTimelineProvider()) { entry in
            PlayingStackWidgetView(entry: entry)
                .preferredColorScheme(entry.appAppearance.widgetColorScheme)
                .containerBackground(for: .widget) {
                    WidgetThemeBackground(
                        darkTheme: entry.darkTheme,
                        appAppearance: entry.appAppearance,
                        backdropURLString: entry.activeGames.first?.coverURLString,
                        coverBackdropStyle: entry.coverBackdropStyle
                    )
                }
        }
        .configurationDisplayName("Playing Shelf")
        .description("A glance at your active games and total logged hours.")
        .supportedFamilies([.systemSmall])
    }
}

struct PlayingHeroWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.widgetContentMargins) private var contentMargins
    let entry: PlayingWidgetEntry

    private var showsCovers: Bool {
        family == .systemMedium && entry.activeGames.count > 1
    }

    private var usesArtBackdrop: Bool {
        renderingMode == .fullColor
            && entry.coverBackdropStyle != .off
            && CoverImageCache.shared.cachedImage(for: entry.activeGames.first?.coverURLString) != nil
    }

    private var primaryText: Color {
        usesArtBackdrop ? Color.white : Color.primary
    }

    private var secondaryText: Color {
        usesArtBackdrop ? Color.white.opacity(0.78) : Color.secondary
    }

    private var tertiaryText: Color {
        usesArtBackdrop ? Color.white.opacity(0.54) : Color.secondary.opacity(0.75)
    }

    private var hairlineColor: Color {
        usesArtBackdrop ? Color.white.opacity(0.18) : Color.primary.opacity(0.10)
    }

    private var playingAccent: Color {
        usesArtBackdrop
            ? Color(red: 0.490, green: 0.706, blue: 1.0)
            : widgetPlayingAccent(colorScheme: colorScheme)
    }

    private var heroPosterShadowColor: Color {
        .black.opacity(usesArtBackdrop ? 0.48 : (colorScheme == .dark ? 0.32 : 0.14))
    }

    var body: some View {
        if showsCovers {
            WidgetCoversView(games: Array(entry.activeGames.prefix(3)))
                .padding(14)
        } else {
            familyView
                .padding(contentMargins)
        }
    }

    @ViewBuilder
    private var familyView: some View {
        switch family {
        case .systemSmall:
            smallView
        case .systemMedium:
            mediumView
        case .systemLarge:
            largeView
        default:
            smallView
        }
    }

    private var smallView: some View {
        Group {
            if let hero = entry.activeGames.first {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 10) {
                        WidgetPosterView(
                            title: hero.title,
                            urlString: hero.coverURLString,
                            cornerRadius: 6,
                            onArtBackdrop: usesArtBackdrop
                        )
                        .frame(width: 42, height: 63)
                        .shadow(
                            color: heroPosterShadowColor,
                            radius: usesArtBackdrop ? 6 : 3,
                            x: 0,
                            y: usesArtBackdrop ? 3 : 1.5
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            if let fraction = hero.progressFraction {
                                Text("\(Int((fraction * 100).rounded()))%")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(primaryText)
                                    .monospacedDigit()
                            } else {
                                Text(DurationFormatter.hoursShort(seconds: hero.playedSeconds))
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(primaryText)
                                    .monospacedDigit()
                            }
                        }
                        .padding(.top, 2)

                        Spacer(minLength: 0)
                    }

                    Spacer(minLength: 6)

                    Text(hero.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(primaryText)
                        .lineLimit(1)

                    Text(heroHoursCaption(hero))
                        .font(.caption2)
                        .foregroundStyle(secondaryText)
                        .monospacedDigit()
                        .padding(.top, 1)
                        .padding(.bottom, 5)

                    if let fraction = hero.progressFraction {
                        WidgetProgressBar(fraction: fraction, onArtBackdrop: usesArtBackdrop)
                    }
                }
            } else {
                emptyWidgetView
            }
        }
    }

    @ViewBuilder
    private var mediumView: some View {
        if entry.activeGames.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Playing")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(primaryText)
                    Spacer()
                }
                emptyWidgetView
            }
        } else if let hero = entry.activeGames.first {
            mediumSingleHeroView(hero)
        }
    }

    private func mediumSingleHeroView(_ hero: WidgetGameSnapshot) -> some View {
        HStack(alignment: .center, spacing: 14) {
            WidgetPosterView(
                title: hero.title,
                urlString: hero.coverURLString,
                cornerRadius: 8,
                onArtBackdrop: usesArtBackdrop
            )
            .frame(width: 76, height: 114)
            .shadow(
                color: heroPosterShadowColor,
                radius: usesArtBackdrop ? 8 : 5,
                x: 0,
                y: usesArtBackdrop ? 4 : 2
            )

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(playingAccent)
                        .frame(width: 6, height: 6)
                    Text("PLAYING")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(secondaryText)
                    Spacer(minLength: 4)
                }

                Text(hero.title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(primaryText)
                    .shadow(color: usesArtBackdrop ? .black.opacity(0.32) : .clear, radius: 4, x: 0, y: 1)
                    .lineLimit(2)
                    .padding(.top, 4)

                Spacer(minLength: 4)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(DurationFormatter.hoursShort(seconds: hero.playedSeconds))
                        .font(.title3.weight(.bold))
                        .foregroundStyle(primaryText)
                        .monospacedDigit()

                    if let ttb = hero.ttbSeconds {
                        Text("of \(DurationFormatter.hoursCompact(seconds: ttb))")
                            .font(.caption2)
                            .foregroundStyle(secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                    } else {
                        Text("played")
                            .font(.caption2)
                            .foregroundStyle(secondaryText)
                    }

                    Spacer(minLength: 4)

                    if let fraction = hero.progressFraction {
                        Text("\(Int((fraction * 100).rounded()))%")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(playingAccent)
                    }
                }

                if let fraction = hero.progressFraction {
                    WidgetProgressBar(fraction: fraction, height: 3.5, onArtBackdrop: usesArtBackdrop)
                        .padding(.top, 5)
                }

                if let upNextTitle = entry.upNextTitle {
                    Rectangle()
                        .fill(hairlineColor)
                        .frame(height: 0.5)
                        .padding(.top, 6)
                        .padding(.bottom, 5)

                    HStack(spacing: 4) {
                        Text("Up Next")
                            .foregroundStyle(tertiaryText)
                        Text("·")
                            .foregroundStyle(tertiaryText)
                        Text(upNextTitle)
                            .foregroundStyle(secondaryText)
                            .lineLimit(1)
                    }
                    .font(.system(size: 10))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private var largeView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(playingAccent)
                        .frame(width: 6, height: 6)
                    Text("PLAYING")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(primaryText)
                }
                Spacer()
                Text(entry.activeGames.count == 1 ? "1 game" : "\(entry.activeGames.count) games")
                    .font(.caption)
                    .foregroundStyle(secondaryText)
                    .monospacedDigit()
            }
            .padding(.bottom, 8)

            if entry.activeGames.isEmpty {
                Spacer()
                emptyWidgetView
                Spacer()
            } else if entry.activeGames.count == 1, let hero = entry.activeGames.first {
                Spacer(minLength: 4)
                HStack(alignment: .center, spacing: 14) {
                    WidgetPosterView(
                        title: hero.title,
                        urlString: hero.coverURLString,
                        cornerRadius: 8,
                        onArtBackdrop: usesArtBackdrop
                    )
                    .frame(width: 68, height: 102)
                    .shadow(
                        color: heroPosterShadowColor,
                        radius: usesArtBackdrop ? 8 : 5,
                        x: 0,
                        y: usesArtBackdrop ? 4 : 2
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(hero.title)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(primaryText)
                            .shadow(color: usesArtBackdrop ? .black.opacity(0.32) : .clear, radius: 4, x: 0, y: 1)
                            .lineLimit(2)

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(DurationFormatter.hoursShort(seconds: hero.playedSeconds))
                                .font(.title3.weight(.bold))
                                .foregroundStyle(primaryText)
                                .monospacedDigit()
                            if let ttb = hero.ttbSeconds {
                                Text("of \(DurationFormatter.hoursCompact(seconds: ttb))")
                                    .font(.caption2)
                                    .foregroundStyle(secondaryText)
                                    .monospacedDigit()
                            } else {
                                Text("played")
                                    .font(.caption2)
                                    .foregroundStyle(secondaryText)
                            }
                            Spacer(minLength: 4)
                            if let fraction = hero.progressFraction {
                                Text("\(Int((fraction * 100).rounded()))%")
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(playingAccent)
                            }
                        }
                        .padding(.top, 4)

                        if let fraction = hero.progressFraction {
                            WidgetProgressBar(fraction: fraction, height: 3.5, onArtBackdrop: usesArtBackdrop)
                                .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 4)
            } else {
                ForEach(Array(entry.activeGames.prefix(3).enumerated()), id: \.element.id) { idx, game in
                    HStack(spacing: 11) {
                        WidgetPosterView(
                            title: game.title,
                            urlString: game.coverURLString,
                            cornerRadius: 5,
                            onArtBackdrop: usesArtBackdrop
                        )
                        .frame(width: 34, height: 51)
                        .shadow(
                            color: .black.opacity(usesArtBackdrop ? 0.32 : 0),
                            radius: 3,
                            x: 0,
                            y: 1.5
                        )

                        VStack(alignment: .leading, spacing: 3) {
                            Text(game.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(primaryText)
                                .lineLimit(1)
                            Text(rowSubtitle(game))
                                .font(.caption2)
                                .foregroundStyle(secondaryText)
                                .monospacedDigit()
                                .lineLimit(1)
                            if let fraction = game.progressFraction {
                                WidgetProgressBar(fraction: fraction, onArtBackdrop: usesArtBackdrop)
                                    .padding(.top, 2)
                            }
                        }
                    }
                    .padding(.vertical, 8)

                    if idx < min(3, entry.activeGames.count) - 1 {
                        Rectangle()
                            .fill(hairlineColor)
                            .frame(height: 0.5)
                    }
                }
            }

            Spacer(minLength: 8)

            if let upNextTitle = entry.upNextTitle {
                Rectangle()
                    .fill(hairlineColor)
                    .frame(height: 0.5)
                    .padding(.bottom, 10)
                HStack(spacing: 9) {
                    WidgetPosterView(
                        title: upNextTitle,
                        urlString: entry.upNextCoverURL,
                        cornerRadius: 4,
                        onArtBackdrop: usesArtBackdrop
                    )
                    .frame(width: 20, height: 30)

                    HStack(spacing: 0) {
                        Text("Up Next · ")
                            .foregroundStyle(secondaryText)
                        Text(upNextTitle)
                            .fontWeight(.semibold)
                            .foregroundStyle(primaryText)
                            .lineLimit(1)
                    }
                    .font(.caption)

                    Spacer()

                    if let ttb = entry.upNextTTBSeconds {
                        Text(DurationFormatter.estimatedHours(seconds: ttb))
                            .font(.caption2)
                            .foregroundStyle(secondaryText)
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private var emptyWidgetView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "gamecontroller")
                .font(.title3)
                .foregroundStyle(secondaryText)
            Text("Nothing playing")
                .font(.caption.weight(.semibold))
                .foregroundStyle(primaryText)
            Text("Add a game in GameVault.")
                .font(.caption2)
                .foregroundStyle(secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func heroHoursCaption(_ game: WidgetGameSnapshot) -> String {
        let played = DurationFormatter.hoursShort(seconds: game.playedSeconds)
        if let ttb = game.ttbSeconds {
            return "\(played) of \(DurationFormatter.hoursCompact(seconds: ttb))"
        }
        return "\(played) played"
    }

    private func compactHoursLabel(_ game: WidgetGameSnapshot) -> String {
        let played = DurationFormatter.hoursShort(seconds: game.playedSeconds)
        if let ttb = game.ttbSeconds {
            return "\(played) / \(DurationFormatter.hoursCompact(seconds: ttb))"
        }
        return played
    }

    private func rowSubtitle(_ game: WidgetGameSnapshot) -> String {
        compactHoursLabel(game)
    }
}

/// Medium widget with two or three games: full-height covers, each with its progress.
struct WidgetCoversView: View {
    let games: [WidgetGameSnapshot]

    var body: some View {
        GeometryReader { proxy in
            if games.count == 2 {
                pair(in: proxy.size)
            } else {
                row(in: proxy.size)
            }
        }
    }

    private func pair(in size: CGSize) -> some View {
        let spacing: CGFloat = 10
        let column = (size.width - spacing) / 2
        // Leaves room beside the cover for the ring and title.
        let height = min(size.height, (column - 68) * 1.5)
        return HStack(spacing: spacing) {
            ForEach(games) { game in
                HStack(spacing: 8) {
                    cover(game, height: height)
                    VStack(alignment: .leading, spacing: 4) {
                        WidgetProgressRing(game: game)
                        Spacer(minLength: 0)
                        Text(game.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(3)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: column, height: height)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText(game))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func row(in size: CGSize) -> some View {
        let spacing: CGFloat = 12
        let height = min(size.height, (size.width - spacing * 2) / 3 * 1.5)
        return HStack(spacing: spacing) {
            ForEach(games) { game in
                cover(game, height: height)
                    .overlay(alignment: .bottomTrailing) {
                        WidgetProgressRing(game: game, diameter: 34, onCover: true)
                            .padding(4)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityText(game))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func cover(_ game: WidgetGameSnapshot, height: CGFloat) -> some View {
        WidgetPosterView(
            title: game.title,
            urlString: game.coverURLString,
            cornerRadius: 9,
            showsTitleWhenMissing: games.count > 2
        )
        .frame(width: height / 1.5, height: height)
        .shadow(color: .black.opacity(0.35), radius: 5, x: 0, y: 3)
    }

    private func accessibilityText(_ game: WidgetGameSnapshot) -> String {
        if game.playedSeconds == 0 { return "\(game.title), not started" }
        if let fraction = game.progressFraction {
            return "\(game.title), \(Int((fraction * 100).rounded())) percent"
        }
        return "\(game.title), \(DurationFormatter.hoursShort(seconds: game.playedSeconds)) played"
    }
}

/// Percent played, hours when there is no estimate, or a play symbol before the first session.
private struct WidgetProgressRing: View {
    @Environment(\.colorScheme) private var colorScheme
    let game: WidgetGameSnapshot
    var diameter: CGFloat = 46
    var onCover: Bool = false

    private var lineWidth: CGFloat { diameter * 0.095 }
    private var started: Bool { game.playedSeconds > 0 }
    private var track: Color { onCover ? Color.white.opacity(0.25) : Color.primary.opacity(0.14) }
    private var ink: Color { onCover ? Color.white : Color.primary }

    var body: some View {
        ZStack {
            if onCover {
                Circle().fill(Color.black.opacity(0.62))
            }
            Circle()
                .stroke(track, lineWidth: lineWidth)
                .padding(lineWidth / 2)
            if started, let fraction = game.progressFraction {
                Circle()
                    .trim(from: 0, to: min(1.0, max(0.0, fraction)))
                    .stroke(
                        onCover ? Color(red: 0.490, green: 0.706, blue: 1.0) : widgetPlayingAccent(colorScheme: colorScheme),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .padding(lineWidth / 2)
                    .widgetAccentable()
            }
            label
                .foregroundStyle(ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, lineWidth + 2)
        }
        .frame(width: diameter, height: diameter)
    }

    @ViewBuilder
    private var label: some View {
        if !started {
            Image(systemName: "play.fill")
                .font(.system(size: diameter * 0.3))
        } else if let fraction = game.progressFraction {
            Text("\(Int((fraction * 100).rounded()))%")
                .font(.system(size: diameter * 0.28, weight: .bold))
        } else {
            Text(DurationFormatter.hoursShort(seconds: game.playedSeconds))
                .font(.system(size: diameter * 0.28, weight: .bold))
        }
    }
}

struct PlayingStackWidgetView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: PlayingWidgetEntry

    private var usesArtBackdrop: Bool {
        renderingMode == .fullColor
            && entry.coverBackdropStyle != .off
            && CoverImageCache.shared.cachedImage(for: entry.activeGames.first?.coverURLString) != nil
    }

    private var primaryText: Color {
        usesArtBackdrop ? Color.white : Color.primary
    }

    private var secondaryText: Color {
        usesArtBackdrop ? Color.white.opacity(0.78) : Color.secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("PLAYING")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(primaryText)
                Spacer()
                Text("\(entry.activeGames.count)")
                    .font(.caption2)
                    .foregroundStyle(secondaryText)
                    .monospacedDigit()
            }

            if entry.activeGames.isEmpty {
                Spacer()
                Text("No active games")
                    .font(.caption2)
                    .foregroundStyle(secondaryText)
                Spacer()
            } else if entry.activeGames.count == 1, let hero = entry.activeGames.first {
                VStack(spacing: 5) {
                    WidgetPosterView(
                        title: hero.title,
                        urlString: hero.coverURLString,
                        cornerRadius: 6,
                        onArtBackdrop: usesArtBackdrop
                    )
                    .frame(width: 48, height: 72)
                    .shadow(
                        color: .black.opacity(usesArtBackdrop ? 0.45 : 0.14),
                        radius: usesArtBackdrop ? 6 : 3,
                        x: 0,
                        y: usesArtBackdrop ? 3 : 1.5
                    )

                    Text(hero.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(primaryText)
                        .lineLimit(1)

                    Text(singleHeroCaption(hero))
                        .font(.caption2)
                        .foregroundStyle(secondaryText)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                HStack(spacing: 6) {
                    ForEach(Array(entry.activeGames.prefix(3))) { game in
                        WidgetPosterView(
                            title: game.title,
                            urlString: game.coverURLString,
                            cornerRadius: 5,
                            onArtBackdrop: usesArtBackdrop
                        )
                        .frame(maxWidth: .infinity)
                        .aspectRatio(2.0 / 3.0, contentMode: .fit)
                        .shadow(
                            color: .black.opacity(usesArtBackdrop ? 0.35 : 0),
                            radius: 3,
                            x: 0,
                            y: 1.5
                        )
                    }
                }
                .frame(maxHeight: .infinity)

                Text("\(DurationFormatter.hoursShort(seconds: entry.totalActiveSeconds)) logged")
                    .font(.caption2)
                    .foregroundStyle(secondaryText)
                    .monospacedDigit()
            }
        }
    }

    private func singleHeroCaption(_ game: WidgetGameSnapshot) -> String {
        let played = DurationFormatter.hoursShort(seconds: game.playedSeconds)
        if let ttb = game.ttbSeconds {
            return "\(played) of \(DurationFormatter.hoursCompact(seconds: ttb))"
        }
        return "\(played) played"
    }
}

private func widgetPlayingAccent(colorScheme: ColorScheme) -> Color {
    colorScheme == .dark
        ? Color(red: 0.365, green: 0.612, blue: 1.0)
        : Color(red: 0.169, green: 0.424, blue: 0.902)
}

private func widgetImage(from image: PlatformImage) -> Image {
    #if canImport(UIKit)
    Image(uiImage: image)
    #else
    Image(nsImage: image)
    #endif
}

private struct WidgetPosterView: View {
    let title: String
    let urlString: String?
    let cornerRadius: CGFloat
    var onArtBackdrop: Bool = false
    var showsTitleWhenMissing: Bool = false

    var body: some View {
        let cached = CoverImageCache.shared.cachedImage(for: urlString)
        (onArtBackdrop ? Color.white.opacity(0.12) : Color.primary.opacity(0.06))
            .overlay {
                if let cached {
                    widgetImage(from: cached)
                        .resizable()
                        .widgetAccentedRenderingMode(.fullColor)
                        .scaledToFill()
                } else if showsTitleWhenMissing {
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(6)
                } else {
                    Image(systemName: "gamecontroller")
                        .font(.caption)
                        .foregroundStyle(onArtBackdrop ? Color.white.opacity(0.75) : Color.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        onArtBackdrop ? Color.white.opacity(0.28) : Color.primary.opacity(0.10),
                        lineWidth: 0.5
                    )
            )
    }
}

private struct WidgetThemeBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let darkTheme: DarkTheme
    let appAppearance: AppAppearance
    let backdropURLString: String?
    let coverBackdropStyle: CoverBackdropStyle
    var plainOnMedium: Bool = false
    @Environment(\.widgetFamily) private var family

    private var effectiveIsDark: Bool {
        switch appAppearance {
        case .dark: true
        case .light: false
        case .system: colorScheme == .dark
        }
    }

    private var backdropImage: PlatformImage? {
        guard renderingMode == .fullColor, coverBackdropStyle != .off else { return nil }
        if plainOnMedium && family == .systemMedium { return nil }
        return CoverImageCache.shared.cachedImage(for: backdropURLString)
    }

    var body: some View {
        if let backdropImage {
            ZStack {
                Color(red: 0.08, green: 0.08, blue: 0.11)

                GeometryReader { proxy in
                    if proxy.size.width > 0, proxy.size.height > 0 {
                        widgetImage(from: backdropImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width + 44, height: proxy.size.height + 44)
                            .blur(radius: 16)
                            .saturation(1.26)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    }
                }

                LinearGradient(
                    stops: [
                        .init(color: Color(red: 0.05, green: 0.05, blue: 0.08).opacity(0.36), location: 0.0),
                        .init(color: Color(red: 0.05, green: 0.05, blue: 0.08).opacity(0.56), location: 0.45),
                        .init(color: Color(red: 0.04, green: 0.04, blue: 0.07).opacity(0.76), location: 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(0.11), location: 0.0),
                        .init(color: .clear, location: 0.38)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        } else if effectiveIsDark {
            let rgb = darkTheme.darkBackgroundRGB
            ZStack {
                Color(red: rgb.r, green: rgb.g, blue: rgb.b)
                if darkTheme != .oled {
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.035), location: 0.0),
                            .init(color: .clear, location: 0.55)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
        } else {
            LinearGradient(
                colors: [
                    Color(red: 0.941, green: 0.945, blue: 0.957),
                    Color(red: 0.878, green: 0.882, blue: 0.906)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

private struct WidgetProgressBar: View {
    @Environment(\.colorScheme) private var colorScheme
    let fraction: Double
    var height: CGFloat = 2.5
    var onArtBackdrop: Bool = false

    private var fillColor: Color {
        onArtBackdrop
            ? Color(red: 0.490, green: 0.706, blue: 1.0)
            : widgetPlayingAccent(colorScheme: colorScheme)
    }

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(1.0, max(0.0, fraction))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(onArtBackdrop ? Color.white.opacity(0.24) : Color.primary.opacity(0.12))
                Capsule()
                    .fill(fillColor)
                    .frame(width: proxy.size.width * clamped)
            }
        }
        .frame(height: height)
    }
}

private extension AppAppearance {
    var widgetColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
