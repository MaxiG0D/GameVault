import SwiftData
import SwiftUI

struct PlayingView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    private var playingGames: [GameEntry] {
        allGames
            .filter { $0.status == .playing }
            .sorted { $0.heroSortDate > $1.heroSortDate }
    }

    private var upNextGames: [GameEntry] {
        Array(
            allGames
                .filter { $0.status == .queued }
                .sorted { lhs, rhs in
                    if lhs.queueOrder != rhs.queueOrder { return lhs.queueOrder < rhs.queueOrder }
                    return lhs.addedAt < rhs.addedAt
                }
                .prefix(3)
        )
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        AdaptiveGameSplit(selectedGameID: $coordinator.selectedGameID, allGames: allGames) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let hero = playingGames.first {
                        HeroGameSection(
                            game: hero,
                            isSelected: coordinator.selectedGameID == hero.id,
                            onSelect: { coordinator.selectedGameID = hero.id },
                            onQuickLog: { seconds in quickLog(seconds, for: hero) },
                            onOpenLogSheet: { coordinator.openLogSession(for: hero.id) }
                        )
                        .id(hero.id)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.985, anchor: .top)),
                            removal: .opacity
                        ))

                        let others = Array(playingGames.dropFirst())
                        if !others.isEmpty {
                            Divider()
                                .padding(.vertical, 4)

                            ForEach(others) { game in
                                CompactPlayingRow(
                                    game: game,
                                    isSelected: coordinator.selectedGameID == game.id,
                                    onSelect: { coordinator.selectedGameID = game.id },
                                    onQuickLog: { seconds in quickLog(seconds, for: game) },
                                    onOpenLogSheet: { coordinator.openLogSession(for: game.id) }
                                )
                                .id(game.id)
                                .transition(.opacity)

                                if game.id != others.last?.id {
                                    Divider()
                                        .padding(.leading, 60)
                                }
                            }
                        }
                    } else {
                        emptyState
                    }

                    if !upNextGames.isEmpty {
                        upNextSection
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color.gvBackground)
            .gvTabTitle("Playing")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        coordinator.showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
                #endif

                ToolbarItem(placement: .primaryAction) {
                    Button {
                        coordinator.openAddGame(defaultStatus: .playing)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Game")
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "play.circle")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
            Text("Nothing in progress")
                .font(.headline)
            Text("Start a game from your Queue or add one manually.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("Add Game") {
                    coordinator.openAddGame(defaultStatus: .playing)
                }
                .buttonStyle(.bordered)
                if !upNextGames.isEmpty {
                    Button("Browse Queue") {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            coordinator.selectedTab = .queue
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .font(.subheadline.weight(.medium))
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private var upNextSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text("Up Next")
                    .font(.headline)
                Spacer()
                Button("Queue") {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        coordinator.selectedTab = .queue
                    }
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentColor)
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3),
                spacing: 12
            ) {
                ForEach(upNextGames) { game in
                    Button {
                        coordinator.selectedGameID = game.id
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            CoverPosterView(
                                title: game.title,
                                urlString: game.coverURLString,
                                cornerRadius: 7,
                                badgeText: game.releaseCountdownLabel
                            )
                            Text(game.title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(queueMetaLabel(for: game))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                }
            }
        }
        .padding(.top, 22)
    }

    private func queueMetaLabel(for game: GameEntry) -> String {
        if game.isUnreleased {
            return DurationFormatter.releaseMonthYear(from: game.releaseDate)
        }
        if let ttb = game.effectiveTTBSeconds {
            return DurationFormatter.estimatedHours(seconds: ttb)
        }
        return game.platform.isEmpty ? "Queued" : game.platform
    }

    private func quickLog(_ seconds: Int, for game: GameEntry) {
        withAnimation(Motion.resolve(Motion.heroPromote, reduceMotion: reduceMotion)) {
            game.logSession(durationSeconds: seconds, in: modelContext)
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }
}

private struct HeroGameSection: View {
    let game: GameEntry
    let isSelected: Bool
    let onSelect: () -> Void
    let onQuickLog: (Int) -> Void
    let onOpenLogSheet: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 15) {
            CoverPosterView(title: game.title, urlString: game.coverURLString, width: 88, cornerRadius: 8)
                .onTapGesture(perform: onSelect)

            VStack(alignment: .leading, spacing: 0) {
                Text(DurationFormatter.relativeLastPlayed(from: game.lastPlayedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                Text(game.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .onTapGesture(perform: onSelect)

                if !game.platform.isEmpty {
                    Text(game.platform)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }

                HStack(alignment: .firstTextBaseline) {
                    Text(DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())

                    Spacer()

                    if let ttb = game.effectiveTTBSeconds, let pct = game.progressFraction {
                        Text("\(DurationFormatter.estimatedHours(seconds: ttb)) · \(Int((pct * 100).rounded()))%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
                .padding(.top, 9)
                .padding(.bottom, 4)

                if let fraction = game.progressFraction {
                    ThinProgressBar(fraction: fraction, height: 2.5)
                }

                HStack(spacing: 6) {
                    Button {
                        onQuickLog(30 * 60)
                    } label: {
                        Text("+30m")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Color.gvBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(TactileButtonStyle())

                    Button {
                        onQuickLog(60 * 60)
                    } label: {
                        Text("+1h")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Color.gvBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(TactileButtonStyle())

                    Button(action: onOpenLogSheet) {
                        Text("Log…")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(TactileButtonStyle())
                }
                .padding(.top, 11)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, isSelected ? 10 : 0)
        .background(isSelected ? Color.gvSecondaryBackground.opacity(0.65) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}

private struct CompactPlayingRow: View {
    let game: GameEntry
    let isSelected: Bool
    let onSelect: () -> Void
    let onQuickLog: (Int) -> Void
    let onOpenLogSheet: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CoverPosterView(title: game.title, urlString: game.coverURLString, width: 48, cornerRadius: 6)

            VStack(alignment: .leading, spacing: 3) {
                Text(game.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if let fraction = game.progressFraction {
                        ThinProgressBar(fraction: fraction, height: 2.5)
                    }
                    Text(hoursLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .fixedSize()
                }
                .padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onQuickLog(30 * 60)
            } label: {
                Text("+30m")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.gvBorder, lineWidth: 0.5)
                    )
            }
            .buttonStyle(TactileButtonStyle(pressedScale: 0.94))
            .accessibilityLabel("Log 30 minutes for \(game.title)")
        }
        .padding(.vertical, 9)
        .padding(.horizontal, isSelected ? 8 : 0)
        .background(isSelected ? Color.gvSecondaryBackground : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button("Log +30m", systemImage: "plus") {
                onQuickLog(30 * 60)
            }
            Button("Log +1h", systemImage: "plus") {
                onQuickLog(60 * 60)
            }
            Divider()
            Button("Log Session…", systemImage: "clock", action: onOpenLogSheet)
        }
    }

    private var subtitle: String {
        let rel = DurationFormatter.relativeCompact(from: game.lastPlayedAt)
        if game.platform.isEmpty { return rel }
        return "\(game.platform) · \(rel)"
    }

    private var hoursLabel: String {
        let played = DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds)
        if let ttb = game.effectiveTTBSeconds {
            return "\(played) / \(DurationFormatter.hoursCompact(seconds: ttb))"
        }
        return played
    }
}
