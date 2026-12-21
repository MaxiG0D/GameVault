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
                    withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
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
            #if os(iOS)
            Image(systemName: coordinator.detailPresentationStyle.systemImage)
                .foregroundStyle(.primary)
            #else
            HStack(spacing: 5) {
                Image(systemName: coordinator.detailPresentationStyle.systemImage)
                Text(coordinator.detailPresentationStyle.shortName)
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(.primary)
            #endif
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
    @Environment(\.colorScheme) private var colorScheme
    @State private var compactPath: [UUID] = []
    @State private var lastInspectedGameID: UUID?
    @State private var containerWidth: CGFloat = 0
    @State private var inspectorDragOffset: CGFloat = 0

    private var selectedGame: GameEntry? {
        guard let selectedGameID else { return nil }
        return allGames.first { $0.id == selectedGameID }
    }

    private var activeInspectorGame: GameEntry? {
        guard let id = selectedGameID ?? lastInspectedGameID else { return nil }
        return allGames.first { $0.id == id }
    }

    private var isExpandedCanvas: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    private var isInspectorPresented: Bool {
        isExpandedCanvas
            && coordinator.detailPresentationStyle == .inspector
            && selectedGame != nil
    }

    private var inspectorWidth: CGFloat {
        containerWidth > 0 ? min(420, max(350, (containerWidth * 0.45).rounded())) : 380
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
                ZStack(alignment: .trailing) {
                    NavigationStack {
                        content()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if isInspectorPresented, let game = activeInspectorGame {
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(Color.gvSeparator.opacity(0.65))
                                .frame(width: 0.5)
                                .ignoresSafeArea()

                            GameDetailView(
                                game: game,
                                isExpandedLayout: false,
                                presentsOwnSheets: false,
                                onDeleteDismiss: { closeInspectorAnimated(clearCached: true) },
                                onCloseInspector: { closeInspectorAnimated() },
                                onInspectorDragChanged: { dx in
                                    inspectorDragOffset = max(0, dx)
                                },
                                onInspectorDragEnded: { dx, predictedDX in
                                    if dx > 72 || predictedDX > 150 {
                                        closeInspectorAnimated(resetDragOffset: false)
                                    } else {
                                        withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
                                            inspectorDragOffset = 0
                                        }
                                    }
                                }
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.gvBackground.ignoresSafeArea())
                        }
                        .overlay(alignment: .leading) {
                            Color.clear
                                .frame(width: 20)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 10)
                                        .onChanged { value in
                                            let dx = value.translation.width
                                            let dy = value.translation.height
                                            guard abs(dx) > abs(dy) else { return }
                                            inspectorDragOffset = max(0, dx)
                                        }
                                        .onEnded { value in
                                            let dx = value.translation.width
                                            let predictedDX = value.predictedEndTranslation.width
                                            if dx > 72 || predictedDX > 150 {
                                                closeInspectorAnimated(resetDragOffset: false)
                                            } else {
                                                withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
                                                    inspectorDragOffset = 0
                                                }
                                            }
                                        }
                                )
                        }
                        .frame(width: inspectorWidth)
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.08),
                            radius: 12,
                            x: -2,
                            y: 0
                        )
                        .offset(x: inspectorDragOffset)
                        .transition(.move(edge: .trailing))
                        .zIndex(1)
                    }
                }
                .clipped()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    containerWidth = width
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
            if let newValue {
                lastInspectedGameID = newValue
                inspectorDragOffset = 0
            }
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

    private func closeInspectorAnimated(clearCached: Bool = false, resetDragOffset: Bool = true) {
        withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
            if resetDragOffset {
                inspectorDragOffset = 0
            }
            selectedGameID = nil
            if clearCached {
                lastInspectedGameID = nil
            }
        }
    }
}

extension View {
    @ViewBuilder
    func gvMatchedTransitionSource(id: UUID, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
        self.matchedTransitionSource(id: id, in: namespace) {
            $0.clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        #else
        self
        #endif
    }
}
