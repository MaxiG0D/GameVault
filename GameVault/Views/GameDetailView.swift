import SwiftData
import SwiftUI

struct GameDetailView: View {
    @Bindable var game: GameEntry
    var isExpandedLayout: Bool = false
    var presentsOwnSheets: Bool = false
    var onDeleteDismiss: (() -> Void)? = nil
    var onCloseInspector: (() -> Void)? = nil
    var onInspectorDragChanged: ((CGFloat) -> Void)? = nil
    var onInspectorDragEnded: ((CGFloat, CGFloat) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @FocusState private var isReviewFocused: Bool
    @State private var isSummaryExpanded = false
    @State private var isReviewUnlocked = false
    @State private var showingDeleteConfirm = false
    @State private var showingCustomTTB = false
    @State private var customTTBHoursText = ""
    @State private var isRefreshingIGDB = false
    @State private var showingIGDBMatchPicker = false
    @State private var igdbFeedbackMessage: String?
    @State private var igdbErrorMessage: String?
    @State private var refreshTask: Task<Void, Never>?
    @State private var showingLocalLogSession = false
    @State private var showingLocalEditGame = false

    private var trimmedSummary: String {
        game.summary.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedGenres: String {
        game.genres.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedReview: String {
        game.reviewText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasAboutContent: Bool {
        !trimmedSummary.isEmpty || !trimmedGenres.isEmpty
    }

    private var showsRatingAndReview: Bool {
        game.status == .completed
            || game.rating != nil
            || !trimmedReview.isEmpty
            || isReviewUnlocked
    }

    var body: some View {
        VStack(spacing: 0) {
            if let onCloseInspector {
                inspectorHeaderBar(onClose: onCloseInspector)
                Divider()
            }

            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear
                            .frame(height: 0)
                            .id("detailTop")

                        if let igdbFeedbackMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(igdbFeedbackMessage)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .padding(.bottom, 12)
                            .transition(.opacity)
                        }

                        headerBlock
                            .padding(.bottom, isExpandedLayout ? 22 : 18)

                        metricsBar

                        actionStrip
                            .padding(.bottom, 16)

                        if showsRatingAndReview {
                            ratingSection

                            myReviewSection
                                .padding(.top, 18)

                            Divider()
                                .padding(.vertical, 16)
                        }

                        sessionsSection

                        if hasAboutContent {
                            Divider()
                                .padding(.vertical, 16)

                            aboutGameSection
                        }
                    }
                    .padding(.horizontal, isExpandedLayout ? 24 : 20)
                    .padding(.top, isExpandedLayout ? 14 : 12)
                    .padding(.bottom, 36)
                    .frame(maxWidth: isExpandedLayout ? 700 : 640, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: game.id) { _, _ in
                    isSummaryExpanded = false
                    isReviewFocused = false
                    isReviewUnlocked = false
                    refreshTask?.cancel()
                    refreshTask = nil
                    isRefreshingIGDB = false
                    igdbFeedbackMessage = nil
                    scrollProxy.scrollTo("detailTop", anchor: .top)
                }
            }
        }
        .background(Color.gvBackground)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if onCloseInspector == nil {
                ToolbarItem(placement: .primaryAction) {
                    optionsMenuButton
                }
            }
        }
        .sheet(isPresented: $showingIGDBMatchPicker) {
            IGDBMatchPickerSheet(
                initialQuery: game.title,
                currentIGDBId: game.igdbId
            ) { metadata in
                applyIGDBRefresh(metadata, banner: "Matched and updated from IGDB")
            }
            .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
        }
        .alert(
            "IGDB Update Failed",
            isPresented: Binding(
                get: { igdbErrorMessage != nil },
                set: { if !$0 { igdbErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(igdbErrorMessage ?? "")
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
                onDeleteDismiss?()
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
        .sheet(isPresented: $showingLocalLogSession) {
            LogSessionSheet(game: game)
                .environment(\.gvDarkTheme, coordinator.darkTheme)
                .preferredColorScheme(coordinator.appAppearance.colorScheme)
        }
        .sheet(isPresented: $showingLocalEditGame) {
            EditGameSheet(game: game)
                .environment(\.gvDarkTheme, coordinator.darkTheme)
                .preferredColorScheme(coordinator.appAppearance.colorScheme)
        }
    }

    private func inspectorHeaderBar(onClose: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text("Details")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            Spacer()

            optionsMenuButton
                .foregroundStyle(.secondary)
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(Rectangle())

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Color.gvSecondaryBackground, in: Circle())
            }
            .buttonStyle(TactileButtonStyle(pressedScale: 0.92))
            .accessibilityLabel("Close Details")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .background(Color.gvBackground)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    if abs(value.translation.width) > abs(value.translation.height) {
                        onInspectorDragChanged?(value.translation.width)
                    }
                }
                .onEnded { value in
                    onInspectorDragEnded?(value.translation.width, value.predictedEndTranslation.width)
                }
        )
    }

    private var optionsMenuButton: some View {
        HStack(spacing: 8) {
            if isRefreshingIGDB {
                ProgressView()
                    .controlSize(.small)
            }
            Menu {
                Button("Edit Details", systemImage: "pencil") {
                    openEditDetails()
                }
                Button("Log Session…", systemImage: "clock") {
                    openLogSession()
                }
                Button("Refresh Metadata from IGDB", systemImage: "arrow.clockwise") {
                    triggerIGDBRefresh()
                }
                .disabled(isRefreshingIGDB)
                if !showsRatingAndReview {
                    Button("Rate & Review", systemImage: "star") {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            isReviewUnlocked = true
                        }
                    }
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

    private func openLogSession() {
        if presentsOwnSheets {
            showingLocalLogSession = true
        } else {
            coordinator.openLogSession(for: game.id)
        }
    }

    private func openEditDetails() {
        if presentsOwnSheets {
            showingLocalEditGame = true
        } else {
            coordinator.editingGameID = game.id
        }
    }

    private var headerBlock: some View {
        HStack(alignment: .top, spacing: isExpandedLayout ? 18 : 16) {
            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: isExpandedLayout ? 126 : 96,
                cornerRadius: isExpandedLayout ? 10 : 8,
                badgeText: game.releaseCountdownLabel
            )

            VStack(alignment: .leading, spacing: isExpandedLayout ? 6 : 4) {
                Text(game.title)
                    .font(isExpandedLayout ? .title.weight(.bold) : .title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if !game.byline.isEmpty {
                    Text(game.byline)
                        .font(isExpandedLayout ? .callout : .subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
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
                            .font(isExpandedLayout ? .subheadline.weight(.medium) : .caption.weight(.medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: isExpandedLayout ? 10 : 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, isExpandedLayout ? 12 : 10)
                    .padding(.vertical, isExpandedLayout ? 6 : 5)
                    .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, isExpandedLayout ? 6 : 4)
            }
            .padding(.top, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var metricsBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                Button {
                    openLogSession()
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
                                let isActive = game.ttbCustomSeconds == nil && game.preferredTTBMode == mode
                                if isActive {
                                    Label(
                                        "\(mode.displayName) · \(DurationFormatter.hoursCompact(seconds: secs))",
                                        systemImage: "checkmark"
                                    )
                                } else {
                                    Text("\(mode.displayName) · \(DurationFormatter.hoursCompact(seconds: secs))")
                                }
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
                .font(isExpandedLayout ? .title3.weight(.semibold) : .headline)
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
                    openLogSession()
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

    private var ratingSection: some View {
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
                starSize: isExpandedLayout ? 22 : 19,
                onChange: {
                    try? modelContext.save()
                }
            )
        }
    }

    private var myReviewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("My Review")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if isReviewFocused {
                    Button("Done") {
                        isReviewFocused = false
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                } else if !trimmedReview.isEmpty, let updated = game.reviewUpdatedAt {
                    Text("Updated \(DurationFormatter.shortDay(from: updated))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            TextField(
                "Write your review or notes…",
                text: Binding(
                    get: { game.reviewText },
                    set: { newValue in
                        guard game.reviewText != newValue else { return }
                        game.reviewText = newValue
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        game.reviewUpdatedAt = trimmed.isEmpty ? nil : .now
                        game.updatedAt = .now
                        try? modelContext.save()
                    }
                ),
                axis: .vertical
            )
            .focused($isReviewFocused)
            .textFieldStyle(.plain)
            .font(.subheadline)
            .foregroundStyle(.primary)
            .lineSpacing(4)
            .lineLimit(3...14)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                Color.gvSecondaryBackground,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isReviewFocused ? Color.accentColor.opacity(0.45) : Color.gvBorder.opacity(0.6),
                        lineWidth: isReviewFocused ? 1 : 0.5
                    )
            )
            .animation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion), value: isReviewFocused)
        }
    }

    private var aboutGameSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("About the Game")
                .font(.subheadline.weight(.semibold))

            if !trimmedSummary.isEmpty {
                Text(trimmedSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3.5)
                    .lineLimit(isSummaryExpanded ? nil : 4)

                if trimmedSummary.count > 180 || trimmedSummary.contains("\n") {
                    Button(isSummaryExpanded ? "Show Less" : "Show More") {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            isSummaryExpanded.toggle()
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                }
            }

            if !trimmedGenres.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Genres")
                        .foregroundStyle(.tertiary)
                    Text(trimmedGenres)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .padding(.top, trimmedSummary.isEmpty ? 0 : 2)
            }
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

    private func triggerIGDBRefresh() {
        guard let igdbId = game.igdbId else {
            showingIGDBMatchPicker = true
            return
        }

        let targetGameID = game.id
        refreshTask?.cancel()
        isRefreshingIGDB = true
        igdbFeedbackMessage = nil

        refreshTask = Task { @MainActor in
            defer {
                if game.id == targetGameID {
                    isRefreshingIGDB = false
                }
            }
            do {
                let metadata = try await IGDBClient.shared.fetchGame(id: igdbId)
                guard !Task.isCancelled, game.id == targetGameID else { return }
                applyIGDBRefresh(metadata, banner: "Metadata updated from IGDB")
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, game.id == targetGameID else { return }
                if let urlError = error as? URLError, urlError.code == .cancelled {
                    return
                }
                igdbErrorMessage = error.localizedDescription
            }
        }
    }

    private func applyIGDBRefresh(_ metadata: IGDBGameMetadata, banner: String) {
        withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
            game.applyIGDBMetadata(metadata)
            try? modelContext.save()
            igdbFeedbackMessage = banner
        }
        if let coverURL = game.coverURLString {
            CoverImageCache.shared.prefetch(urlStrings: [coverURL])
        }
        SharedModelContainer.reloadWidgets()

        let expectedBanner = banner
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.5))
            if igdbFeedbackMessage == expectedBanner {
                withAnimation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion)) {
                    igdbFeedbackMessage = nil
                }
            }
        }
    }
}
