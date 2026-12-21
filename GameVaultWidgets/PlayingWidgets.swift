import SwiftUI
import WidgetKit

struct PlayingHeroWidget: Widget {
    let kind: String = AppConstants.widgetKindHero

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PlayingTimelineProvider()) { entry in
            PlayingHeroWidgetView(entry: entry)
                .preferredColorScheme(entry.appAppearance.widgetColorScheme)
                .containerBackground(for: .widget) {
                    WidgetThemeBackground(darkTheme: entry.darkTheme, appAppearance: entry.appAppearance)
                }
        }
        .configurationDisplayName("Playing")
        .description("Track the games you are currently playing.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct PlayingStackWidget: Widget {
    let kind: String = AppConstants.widgetKindStack

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PlayingTimelineProvider()) { entry in
            PlayingStackWidgetView(entry: entry)
                .preferredColorScheme(entry.appAppearance.widgetColorScheme)
                .containerBackground(for: .widget) {
                    WidgetThemeBackground(darkTheme: entry.darkTheme, appAppearance: entry.appAppearance)
                }
        }
        .configurationDisplayName("Playing Shelf")
        .description("A glance at your active games and total logged hours.")
        .supportedFamilies([.systemSmall])
    }
}

struct PlayingHeroWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PlayingWidgetEntry

    var body: some View {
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
                        WidgetPosterView(title: hero.title, urlString: hero.coverURLString, cornerRadius: 5)
                            .frame(width: 42, height: 63)

                        VStack(alignment: .leading, spacing: 2) {
                            if !hero.platform.isEmpty {
                                Text(hero.platform)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if let fraction = hero.progressFraction {
                                Text("\(Int((fraction * 100).rounded()))%")
                                    .font(.headline.weight(.bold))
                                    .monospacedDigit()
                            } else {
                                Text(DurationFormatter.hoursShort(seconds: hero.playedSeconds))
                                    .font(.headline.weight(.bold))
                                    .monospacedDigit()
                            }
                        }
                        .padding(.top, 2)

                        Spacer(minLength: 0)
                    }

                    Spacer(minLength: 6)

                    Text(hero.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)

                    Text(heroHoursCaption(hero))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .padding(.top, 1)
                        .padding(.bottom, 5)

                    if let fraction = hero.progressFraction {
                        WidgetProgressBar(fraction: fraction)
                    }
                }
            } else {
                emptyWidgetView
            }
        }
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Playing")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(DurationFormatter.hoursShort(seconds: entry.totalActiveSeconds)) logged")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if entry.activeGames.isEmpty {
                emptyWidgetView
            } else {
                HStack(alignment: .top, spacing: 11) {
                    ForEach(Array(entry.activeGames.prefix(3))) { game in
                        VStack(alignment: .leading, spacing: 4) {
                            WidgetPosterView(title: game.title, urlString: game.coverURLString, cornerRadius: 6)
                                .frame(maxWidth: .infinity)
                                .frame(height: 82)

                            HStack {
                                Text(DurationFormatter.hoursShort(seconds: game.playedSeconds))
                                    .font(.system(size: 10, weight: .semibold))
                                    .monospacedDigit()
                                Spacer(minLength: 2)
                                if let ttb = game.ttbSeconds {
                                    Text(DurationFormatter.hoursCompact(seconds: ttb))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }

                            if let fraction = game.progressFraction {
                                WidgetProgressBar(fraction: fraction)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private var largeView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Playing")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(entry.activeGames.count == 1 ? "1 game" : "\(entry.activeGames.count) games")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.bottom, 8)

            if entry.activeGames.isEmpty {
                Spacer()
                emptyWidgetView
                Spacer()
            } else {
                ForEach(Array(entry.activeGames.prefix(3).enumerated()), id: \.element.id) { idx, game in
                    HStack(spacing: 11) {
                        WidgetPosterView(title: game.title, urlString: game.coverURLString, cornerRadius: 5)
                            .frame(width: 34, height: 51)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(game.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Text(rowSubtitle(game))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                            if let fraction = game.progressFraction {
                                WidgetProgressBar(fraction: fraction)
                                    .padding(.top, 2)
                            }
                        }
                    }
                    .padding(.vertical, 8)

                    if idx < min(3, entry.activeGames.count) - 1 {
                        Divider()
                    }
                }
            }

            Spacer(minLength: 8)

            if let upNextTitle = entry.upNextTitle {
                Divider()
                    .padding(.bottom, 10)
                HStack(spacing: 9) {
                    WidgetPosterView(title: upNextTitle, urlString: entry.upNextCoverURL, cornerRadius: 4)
                        .frame(width: 20, height: 30)

                    HStack(spacing: 0) {
                        Text("Up Next · ")
                            .foregroundStyle(.secondary)
                        Text(upNextTitle)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                    .font(.caption)

                    Spacer()

                    if let ttb = entry.upNextTTBSeconds {
                        Text(DurationFormatter.estimatedHours(seconds: ttb))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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
                .foregroundStyle(.secondary)
            Text("Nothing playing")
                .font(.caption.weight(.semibold))
            Text("Add a game in GameVault.")
                .font(.caption2)
                .foregroundStyle(.secondary)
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

    private func rowSubtitle(_ game: WidgetGameSnapshot) -> String {
        let played = DurationFormatter.hoursShort(seconds: game.playedSeconds)
        let hoursPart = game.ttbSeconds.map { "\(played) / \(DurationFormatter.hoursCompact(seconds: $0))" } ?? played
        if game.platform.isEmpty { return hoursPart }
        return "\(game.platform) · \(hoursPart)"
    }
}

struct PlayingStackWidgetView: View {
    let entry: PlayingWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Playing")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(entry.activeGames.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if entry.activeGames.isEmpty {
                Spacer()
                Text("No active games")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                HStack(spacing: 6) {
                    ForEach(Array(entry.activeGames.prefix(3))) { game in
                        WidgetPosterView(title: game.title, urlString: game.coverURLString, cornerRadius: 5)
                            .frame(maxWidth: .infinity)
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    }
                }
                .frame(maxHeight: .infinity)
            }

            Text("\(DurationFormatter.hoursShort(seconds: entry.totalActiveSeconds)) logged")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

private struct WidgetPosterView: View {
    let title: String
    let urlString: String?
    let cornerRadius: CGFloat

    var body: some View {
        let cached = CoverImageCache.shared.cachedImage(for: urlString)
        Color.primary.opacity(0.06)
            .overlay {
                if let cached {
                    #if canImport(UIKit)
                    Image(uiImage: cached)
                        .resizable()
                        .scaledToFill()
                    #else
                    Image(nsImage: cached)
                        .resizable()
                        .scaledToFill()
                    #endif
                } else {
                    Image(systemName: "gamecontroller")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            )
    }
}

private struct WidgetThemeBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    let darkTheme: DarkTheme
    let appAppearance: AppAppearance

    private var effectiveIsDark: Bool {
        switch appAppearance {
        case .dark: true
        case .light: false
        case .system: colorScheme == .dark
        }
    }

    var body: some View {
        if effectiveIsDark {
            let rgb = darkTheme.darkBackgroundRGB
            Color(red: rgb.r, green: rgb.g, blue: rgb.b)
        } else {
            #if canImport(UIKit)
            Color(.systemBackground)
            #else
            Color(nsColor: .windowBackgroundColor)
            #endif
        }
    }
}

private struct WidgetProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(1.0, max(0.0, fraction))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(Color.primary)
                    .frame(width: proxy.size.width * clamped)
            }
        }
        .frame(height: 2.5)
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
