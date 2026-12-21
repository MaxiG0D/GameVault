import SwiftData
import SwiftUI

struct GameDetailView: View {
    @Bindable var game: GameEntry

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var showingDeleteConfirm = false
    @State private var showingCustomTTB = false
    @State private var customTTBHoursText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                headerBlock
                    .padding(.bottom, 18)

                metricsBar

                actionStrip
                    .padding(.bottom, 14)

                ratingAndReviewSection

                Divider()
                    .padding(.vertical, 14)

                sessionsSection

                if !game.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Divider()
                        .padding(.vertical, 14)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("About")
                            .font(.subheadline.weight(.semibold))
                        Text(game.summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 32)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.gvBackground)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Edit Details", systemImage: "pencil") {
                        coordinator.editingGameID = game.id
                    }
                    Button("Log Session…", systemImage: "clock") {
                        coordinator.openLogSession(for: game.id)
                    }
                    Divider()
                    Button("Delete Game", systemImage: "trash", role: .destructive) {
                        showingDeleteConfirm = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Game Options")
            }
        }
        .confirmationDialog(
            "Delete \(game.title)?",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Game", role: .destructive) {
                if coordinator.selectedGameID == game.id {
                    coordinator.selectedGameID = nil
                }
                modelContext.delete(game)
                try? modelContext.save()
                SharedModelContainer.reloadWidgets()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the game, its sessions, and review.")
        }
        .alert("Set Time to Beat (Hours)", isPresented: $showingCustomTTB) {
            TextField("e.g. 24.5", text: $customTTBHoursText)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
            Button("Save") {
                if let hours = Double(customTTBHoursText.trimmingCharacters(in: .whitespaces)), hours > 0 {
                    game.ttbCustomSeconds = Int((hours * 3600).rounded())
                    game.updatedAt = .now
                    try? modelContext.save()
                    SharedModelContainer.reloadWidgets()
                }
            }
            if game.ttbCustomSeconds != nil {
                Button("Clear Override", role: .destructive) {
                    game.ttbCustomSeconds = nil
                    game.updatedAt = .now
                    try? modelContext.save()
                    SharedModelContainer.reloadWidgets()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var headerBlock: some View {
        HStack(alignment: .top, spacing: 15) {
            CoverPosterView(title: game.title, urlString: game.coverURLString, width: 82, cornerRadius: 8)

            VStack(alignment: .leading, spacing: 4) {
                Text(game.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)

                if !game.byline.isEmpty {
                    Text(game.byline)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if game.isUnreleased {
                    Text("Releases \(DurationFormatter.releaseMonthYear(from: game.releaseDate))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 1)
                }

                Menu {
                    ForEach(GameStatus.allCases) { status in
                        Button {
                            let nextOrder = (allGames.filter { $0.status == .queued }.map(\.queueOrder).max() ?? -1) + 1
                            withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                                game.transitionStatus(to: status, nextQueueOrder: nextOrder)
                                try? modelContext.save()
                            }
                            SharedModelContainer.reloadWidgets()
                        } label: {
                            Label(status.displayName, systemImage: status == game.status ? "checkmark" : status.systemImage)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(game.status.displayName)
                            .font(.caption.weight(.medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var metricsBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                Button {
                    coordinator.openLogSession(for: game.id)
                } label: {
                    metricColumn(
                        value: DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds),
                        label: "Played"
                    )
                }
                .buttonStyle(.plain)

                dividerLine

                Menu {
                    ForEach(TimeToBeatMode.allCases) { mode in
                        if let secs = game.ttbSeconds(for: mode), secs > 0 {
                            Button {
                                withAnimation(Motion.resolve(Motion.progress, reduceMotion: reduceMotion)) {
                                    game.ttbCustomSeconds = nil
                                    game.preferredTTBMode = mode
                                    game.updatedAt = .now
                                    try? modelContext.save()
                                }
                                SharedModelContainer.reloadWidgets()
                            } label: {
                                Text("\(mode.displayName) · \(DurationFormatter.hoursCompact(seconds: secs))")
                            }
                        }
                    }
                    Divider()
                    Button("Set Custom Estimate…") {
                        if let hours = game.effectiveTTBHours {
                            customTTBHoursText = String(format: "%.1f", hours)
                        } else {
                            customTTBHoursText = ""
                        }
                        showingCustomTTB = true
                    }
                } label: {
                    metricColumn(
                        value: game.effectiveTTBSeconds.map { DurationFormatter.estimatedHours(seconds: $0) } ?? "—",
                        label: "To Beat"
                    )
                }
                .buttonStyle(.plain)

                dividerLine

                metricColumn(
                    value: game.progressFraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "—",
                    label: "Progress"
                )
            }
            .padding(.vertical, 12)
            Divider()
        }
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.gvSeparator.opacity(0.45))
            .frame(width: 0.5, height: 32)
    }

    private func metricColumn(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private var actionStrip: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    coordinator.openLogSession(for: game.id)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.caption.weight(.bold))
                        Text("Log Session")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(TactileButtonStyle())

                Spacer()

                HStack(spacing: 6) {
                    quickStepButton(label: "+30m", seconds: 30 * 60)
                    quickStepButton(label: "+1h", seconds: 60 * 60)
                }
            }
            .padding(.vertical, 11)
            Divider()
        }
    }

    private func quickStepButton(label: String, seconds: Int) -> some View {
        Button {
            withAnimation(Motion.resolve(Motion.heroPromote, reduceMotion: reduceMotion)) {
                game.logSession(durationSeconds: seconds, in: modelContext)
                try? modelContext.save()
            }
            SharedModelContainer.reloadWidgets()
        } label: {
            Text(label)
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
    }

    private var ratingAndReviewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Rating")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(game.rating.map { "\($0) / 10" } ?? "Unrated")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }

            TenStarRatingView(
                rating: Binding(
                    get: { game.rating },
                    set: { game.setRating($0) }
                ),
                onChange: {
                    try? modelContext.save()
                }
            )

            TextField(
                "Write your thoughts…",
                text: Binding(
                    get: { game.reviewText },
                    set: {
                        game.reviewText = $0
                        game.reviewUpdatedAt = .now
                        game.updatedAt = .now
                        try? modelContext.save()
                    }
                ),
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.subheadline)
            .lineSpacing(4)
            .lineLimit(3...14)
            .padding(.top, 2)
        }
    }

    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Sessions")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let started = game.startedAt {
                    Text("Started \(DurationFormatter.shortDay(from: started))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if game.sortedSessions.isEmpty {
                Text("No sessions logged yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(game.sortedSessions) { session in
                    HStack(alignment: .firstTextBaseline) {
                        Text(sessionDescription(session))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Text(DurationFormatter.sessionDuration(seconds: session.durationSeconds))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                    }
                    .padding(.vertical, 3)
                    .contextMenu {
                        Button("Delete Session", systemImage: "trash", role: .destructive) {
                            withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                                modelContext.delete(session)
                                game.updatedAt = .now
                                try? modelContext.save()
                            }
                            SharedModelContainer.reloadWidgets()
                        }
                    }
                }
            }
        }
    }

    private func sessionDescription(_ session: PlaySession) -> String {
        let dateStr = DurationFormatter.shortDay(from: session.date)
        let note = session.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return note.isEmpty ? dateStr : "\(dateStr) · \(note)"
    }
}
