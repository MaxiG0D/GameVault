import SwiftData
import SwiftUI

struct AdaptiveCanvasBrowser<Content: View>: View {
    @Binding var selectedGameID: UUID?
    let allGames: [GameEntry]
    /// Narrow screens zoom the tapped card into its page instead of sliding.
    var zoomsFromCards = false
    @ViewBuilder let content: () -> Content

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var compactPath: [UUID] = []
    @State private var growSources = GrowSources()
    @Namespace private var zoomNamespace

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

    var body: some View {
        Group {
            if isExpandedCanvas {
                ZStack(alignment: .trailing) {
                    NavigationStack {
                        content()
                            .modifier(GrowPageFade(sources: growSources))
                            #if os(macOS)
                            .toolbar {
                                ToolbarItem(placement: .principal) {
                                    MacFloatingTabBar(
                                        selectedTab: Binding(
                                            get: { coordinator.selectedTab },
                                            set: { coordinator.selectedTab = $0 }
                                        )
                                    )
                                }
                                .sharedBackgroundVisibility(.hidden)
                            }
                            #endif
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    GrowDetailOverlay(
                        gameID: selectedGame?.id,
                        allGames: allGames,
                        sources: growSources,
                        onClose: { selectedGameID = nil }
                    )
                    .zIndex(1)
                }
            } else {
                NavigationStack(path: $compactPath) {
                    content()
                        .modifier(GrowZoomRoot(isOn: zoomsFromCards))
                        .navigationDestination(for: UUID.self) { id in
                            if let game = allGames.first(where: { $0.id == id }) {
                                GameDetailView(
                                    game: game,
                                    isExpandedLayout: false,
                                    onDeleteDismiss: { selectedGameID = nil }
                                )
                                .modifier(GrowZoomDestination(
                                    sourceID: zoomsFromCards ? id : nil,
                                    namespace: zoomNamespace
                                ))
                            } else {
                                ContentUnavailableView("Game Not Found", systemImage: "gamecontroller")
                            }
                        }
                }
                #if os(iOS)
                .environment(\.gvZoomNamespace, zoomsFromCards ? zoomNamespace : nil)
                #endif
            }
        }
        .environment(growSources)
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
}

private struct GrowZoomDestination: ViewModifier {
    let sourceID: UUID?
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        #if os(iOS)
        if let sourceID {
            content.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// Keeps the cards still while a page starts to zoom back into one. iOS works out the way back before the title bar
/// has returned and with the cards still shrunk, then corrects itself in one frame, and the page visibly jumps.
private struct GrowZoomRoot: ViewModifier {
    let isOn: Bool

    @State private var top: CGFloat?
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        #if os(iOS)
        if isOn {
            content
                // The bar's height as a fixed inset, so the bar can come and go without moving the cards.
                .safeAreaPadding(.top, top ?? 0)
                .ignoresSafeArea(.container, edges: top == nil ? [] : .top)
                .background { ShrinkDecoy().ignoresSafeArea() }
                .background {
                    Color.clear.onGeometryChange(for: CGSize.self) {
                        CGSize(width: $0.size.width, height: $0.safeAreaInsets.top)
                    } action: { size in
                        // Lower at the same width only means that the bar is away for a moment.
                        guard size.width != width || size.height > (top ?? 0) else { return }
                        width = size.width
                        top = size.height
                    }
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if os(iOS)
/// iOS shrinks the first scroll view it finds behind a zoomed page. This empty one takes that instead of the cards.
private struct ShrinkDecoy: UIViewRepresentable {
    func makeUIView(context: Context) -> UIScrollView {
        let view = UIScrollView()
        view.isUserInteractionEnabled = false
        view.scrollsToTop = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: UIScrollView, context: Context) {}
}
#endif

/// Fades the page, not its navigation bar, so the toolbar and the Duo's side strip stay exactly as they are.
private struct GrowPageFade: ViewModifier {
    let sources: GrowSources

    func body(content: Content) -> some View {
        content
            .opacity(sources.isPageHidden ? 0 : 1)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { sources.pageTop = $0 }
            .background(Color.gvBackground.ignoresSafeArea())
    }
}

#if os(macOS)
private struct MacFloatingTabBar: View {
    @Binding var selectedTab: AppTab

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredTab: AppTab?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = selectedTab == tab
                let isHovered = hoveredTab == tab

                Button {
                    guard selectedTab != tab else { return }
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.76))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.09))
                            } else if isHovered {
                                Capsule()
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
    }
}
#endif
