import SwiftData
import SwiftUI

struct QueueView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    private var queuedGames: [GameEntry] {
        allGames
            .filter { $0.status == .queued }
            .sorted { lhs, rhs in
                if lhs.queueOrder != rhs.queueOrder { return lhs.queueOrder < rhs.queueOrder }
                return lhs.addedAt < rhs.addedAt
            }
    }

    private var totalEstimatedSeconds: Int {
        queuedGames.compactMap { $0.isUnreleased ? nil : $0.effectiveTTBSeconds }.reduce(0, +)
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        AdaptiveGameSplit(selectedGameID: $coordinator.selectedGameID, allGames: allGames) {
            Group {
                if queuedGames.isEmpty {
                    ContentUnavailableView {
                        Label("Queue is Empty", systemImage: "list.bullet")
                    } description: {
                        Text("Add games you want to play next — including unreleased ones.")
                    } actions: {
                        Button("Add to Queue") {
                            coordinator.openAddGame(defaultStatus: .queued)
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.gvBackground)
                } else {
                    List {
                        Section {
                            ForEach(Array(queuedGames.enumerated()), id: \.element.id) { index, game in
                                queueRow(game: game, rank: index + 1)
                                    .listRowBackground(
                                        coordinator.selectedGameID == game.id
                                            ? Color.gvSecondaryBackground
                                            : Color.gvBackground
                                    )
                                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 16))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        coordinator.selectedGameID = game.id
                                    }
                                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                        Button {
                                            startPlaying(game)
                                        } label: {
                                            Label("Start", systemImage: "play.fill")
                                        }
                                        .tint(.accentColor)
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            deleteGame(game)
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                    .contextMenu {
                                        Button("Start Playing", systemImage: "play.fill") {
                                            startPlaying(game)
                                        }
                                        if index > 0 {
                                            Button("Move to Top", systemImage: "arrow.up.to.line") {
                                                moveToTop(from: index)
                                            }
                                        }
                                        Divider()
                                        Button("Delete", systemImage: "trash", role: .destructive) {
                                            deleteGame(game)
                                        }
                                    }
                            }
                            .onMove(perform: moveGames)
                        } header: {
                            summaryHeader
                                .textCase(nil)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(Color.gvBackground)
                }
            }
            .navigationTitle("Queue")
            .toolbar {
                #if os(iOS)
                if !queuedGames.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        EditButton()
                    }
                }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        coordinator.openAddGame(defaultStatus: .queued)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add to Queue")
                }
            }
        }
    }

    private var summaryHeader: some View {
        HStack {
            Text(summaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText())
            Spacer()
        }
        .padding(.bottom, 4)
    }

    private var summaryText: String {
        let countLabel = queuedGames.count == 1 ? "1 game" : "\(queuedGames.count) games"
        if totalEstimatedSeconds > 0 {
            return "\(countLabel) · \(DurationFormatter.estimatedHours(seconds: totalEstimatedSeconds)) estimated"
        }
        return countLabel
    }

    private func queueRow(game: GameEntry, rank: Int) -> some View {
        HStack(spacing: 11) {
            Text("\(rank)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 18, alignment: .center)

            CoverPosterView(title: game.title, urlString: game.coverURLString, width: 34, cornerRadius: 5)

            VStack(alignment: .leading, spacing: 2) {
                Text(game.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(rowSubtitle(for: game))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(rowRightLabel(for: game))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize()
        }
    }

    private func rowSubtitle(for game: GameEntry) -> String {
        if game.isUnreleased {
            return game.platform.isEmpty ? "Unreleased" : "\(game.platform) · Unreleased"
        }
        if !game.platform.isEmpty && !game.genres.isEmpty {
            return "\(game.platform) · \(game.genres)"
        }
        return game.platform.isEmpty ? game.genres : game.platform
    }

    private func rowRightLabel(for game: GameEntry) -> String {
        if game.isUnreleased {
            return DurationFormatter.releaseMonthYear(from: game.releaseDate)
        }
        if let ttb = game.effectiveTTBSeconds {
            return DurationFormatter.estimatedHours(seconds: ttb)
        }
        return "—"
    }

    private func moveGames(from source: IndexSet, to destination: Int) {
        var reordered = queuedGames
        reordered.move(fromOffsets: source, toOffset: destination)
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            for (index, game) in reordered.enumerated() {
                game.queueOrder = index
                game.updatedAt = .now
            }
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }

    private func moveToTop(from index: Int) {
        moveGames(from: IndexSet(integer: index), to: 0)
    }

    private func startPlaying(_ game: GameEntry) {
        withAnimation(Motion.resolve(Motion.heroPromote, reduceMotion: reduceMotion)) {
            game.transitionStatus(to: .playing, nextQueueOrder: 0)
            reindexQueue()
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }

    private func deleteGame(_ game: GameEntry) {
        if coordinator.selectedGameID == game.id {
            coordinator.selectedGameID = nil
        }
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            modelContext.delete(game)
            reindexQueue()
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }

    private func reindexQueue() {
        let remaining = allGames
            .filter { $0.status == .queued }
            .sorted { $0.queueOrder < $1.queueOrder }
        for (idx, item) in remaining.enumerated() {
            item.queueOrder = idx
        }
    }
}
