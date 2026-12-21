import SwiftData
import SwiftUI

struct DetailStyleMenuButton: View {
    var onBeforeSwitch: (() -> Void)? = nil

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Menu {
            ForEach(DetailPresentationStyle.allCases) { style in
                Button {
                    guard coordinator.detailPresentationStyle != style else { return }
                    onBeforeSwitch?()
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        coordinator.detailPresentationStyle = style
                    }
                } label: {
                    Label(
                        style.displayName,
                        systemImage: coordinator.detailPresentationStyle == style ? "checkmark" : style.systemImage
                    )
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: coordinator.detailPresentationStyle.systemImage)
                Text(coordinator.detailPresentationStyle.shortName)
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(.primary)
        }
        .accessibilityLabel("Detail Presentation: \(coordinator.detailPresentationStyle.displayName)")
    }
}

struct AdaptiveCanvasBrowser<Content: View>: View {
    @Binding var selectedGameID: UUID?
    let allGames: [GameEntry]
    var zoomNamespace: Namespace.ID? = nil
    var usesZoomTransition: Bool = false
    @ViewBuilder let content: () -> Content

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var compactPath: [UUID] = []

    private var selectedGame: GameEntry? {
        guard let selectedGameID else { return nil }
        return allGames.first { $0.id == selectedGameID }
    }

    private var isExpandedCanvas: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    private var inspectorPresentedBinding: Binding<Bool> {
        Binding(
            get: {
                isExpandedCanvas
                    && coordinator.detailPresentationStyle == .inspector
                    && selectedGame != nil
            },
            set: { isPresented in
                if !isPresented {
                    closeSelectionAnimated()
                }
            }
        )
    }

    private var sheetGameBinding: Binding<GameEntry?> {
        Binding(
            get: {
                guard isExpandedCanvas, coordinator.detailPresentationStyle == .sheet else { return nil }
                return selectedGame
            },
            set: { newValue in
                if newValue == nil {
                    selectedGameID = nil
                }
            }
        )
    }

    var body: some View {
        Group {
            if isExpandedCanvas {
                NavigationStack {
                    content()
                }
                .inspector(isPresented: inspectorPresentedBinding) {
                    inspectorContent
                        .inspectorColumnWidth(min: 340, ideal: 400, max: 460)
                }
                .sheet(item: sheetGameBinding) { game in
                    sheetContent(for: game)
                }
            } else {
                NavigationStack(path: $compactPath) {
                    content()
                        .navigationDestination(for: UUID.self) { id in
                            if let game = allGames.first(where: { $0.id == id }) {
                                GameDetailView(
                                    game: game,
                                    isExpandedLayout: false,
                                    presentsOwnSheets: false,
                                    onDeleteDismiss: { selectedGameID = nil }
                                )
                            } else {
                                ContentUnavailableView("Game Not Found", systemImage: "gamecontroller")
                            }
                        }
                }
            }
        }
        .onChange(of: selectedGameID) { _, newValue in
            coordinator.selectedGameID = newValue
            guard !isExpandedCanvas else { return }
            if let newValue {
                if compactPath.last != newValue {
                    compactPath = [newValue]
                }
            } else if !compactPath.isEmpty {
                compactPath = []
            }
        }
        .onChange(of: compactPath) { _, newPath in
            guard !isExpandedCanvas else { return }
            if newPath.isEmpty && selectedGameID != nil {
                selectedGameID = nil
            }
        }
        .onChange(of: isExpandedCanvas) { _, expanded in
            if expanded, let last = compactPath.last {
                selectedGameID = last
                compactPath = []
            } else if !expanded, let current = selectedGameID, compactPath.isEmpty {
                compactPath = [current]
            }
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if let game = selectedGame {
            NavigationStack {
                GameDetailView(
                    game: game,
                    isExpandedLayout: false,
                    presentsOwnSheets: false,
                    onDeleteDismiss: closeSelectionAnimated
                )
                .id(game.id)
                .toolbar {
                    #if os(iOS)
                    ToolbarItem(placement: .topBarLeading) {
                        inspectorCloseButton
                    }
                    #else
                    ToolbarItem(placement: .navigation) {
                        inspectorCloseButton
                    }
                    #endif
                }
            }
            .background(Color.gvBackground)
        } else {
            Color.gvBackground
        }
    }

    private var inspectorCloseButton: some View {
        Button {
            closeSelectionAnimated()
        } label: {
            Image(systemName: "xmark")
        }
        .accessibilityLabel("Close Details")
    }

    @ViewBuilder
    private func sheetContent(for game: GameEntry) -> some View {
        let base = NavigationStack {
            GameDetailView(
                game: game,
                isExpandedLayout: true,
                presentsOwnSheets: true,
                onDeleteDismiss: { selectedGameID = nil }
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        selectedGameID = nil
                    }
                }
            }
        }
        .presentationBackground(Color.gvBackground)
        .environment(\.gvDarkTheme, coordinator.darkTheme)
        .preferredColorScheme(coordinator.appAppearance.colorScheme)

        #if os(iOS)
        if usesZoomTransition, let zoomNamespace, !reduceMotion {
            base
                .presentationSizing(.page)
                .presentationDragIndicator(.visible)
                .navigationTransition(.zoom(sourceID: game.id, in: zoomNamespace))
        } else {
            base
                .presentationSizing(.page)
                .presentationDragIndicator(.visible)
        }
        #else
        base
            .frame(minWidth: 580, idealWidth: 680, minHeight: 540, idealHeight: 700)
        #endif
    }

    private func closeSelectionAnimated() {
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            selectedGameID = nil
        }
    }
}

extension View {
    @ViewBuilder
    func gvMatchedTransitionSource(id: UUID, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
        self.matchedTransitionSource(id: id, in: namespace)
        #else
        self
        #endif
    }
}
