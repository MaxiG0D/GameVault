import SwiftData
import SwiftUI

struct AdaptiveGameSplit<ListContent: View>: View {
    @Binding var selectedGameID: UUID?
    let allGames: [GameEntry]
    @ViewBuilder let listContent: () -> ListContent

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var compactPath: [UUID] = []

    private var selectedGame: GameEntry? {
        guard let selectedGameID else { return nil }
        return allGames.first { $0.id == selectedGameID }
    }

    private var usesSplitView: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    var body: some View {
        Group {
            if usesSplitView {
                NavigationSplitView {
                    listContent()
                        .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 460)
                } detail: {
                    if let game = selectedGame {
                        GameDetailView(game: game, isExpandedLayout: true)
                            .id(game.id)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "gamecontroller")
                                .font(.system(size: 30, weight: .light))
                                .foregroundStyle(.tertiary)
                            Text("Select a Game")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("Choose a game to view playtime, rating, and notes.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.gvBackground)
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack(path: $compactPath) {
                    listContent()
                        .navigationDestination(for: UUID.self) { id in
                            if let game = allGames.first(where: { $0.id == id }) {
                                GameDetailView(game: game, isExpandedLayout: false)
                            } else {
                                ContentUnavailableView("Game Not Found", systemImage: "gamecontroller")
                            }
                        }
                }
            }
        }
        .onChange(of: selectedGameID) { _, newValue in
            guard !usesSplitView else { return }
            if let newValue {
                if compactPath.last != newValue {
                    compactPath = [newValue]
                }
            } else if !compactPath.isEmpty {
                compactPath = []
            }
        }
        .onChange(of: compactPath) { _, newPath in
            guard !usesSplitView else { return }
            if newPath.isEmpty && selectedGameID != nil {
                // Only clear selection when user popped back on compact screen
                selectedGameID = nil
            }
        }
        .onChange(of: usesSplitView) { _, isSplit in
            // Preserve the open game seamlessly when folding/unfolding iPhone Duo
            if isSplit, let last = compactPath.last {
                selectedGameID = last
                compactPath = []
            } else if !isSplit, let current = selectedGameID, compactPath.isEmpty {
                // Keep user on list unless they explicitly navigated, or stay on detail:
                // leaving detail open preserves exact context across fold.
                compactPath = [current]
            }
        }
    }
}
