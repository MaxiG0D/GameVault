import SwiftData
import SwiftUI

struct AddGameSheet: View {
    private enum Mode {
        case search
        case form
    }

    let initialStatus: GameStatus

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var mode: Mode
    @State private var isIGDBConfigured: Bool

    // Search state
    @State private var searchQuery = ""
    @State private var searchResults: [IGDBGameMetadata] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var searchError: String?
    @State private var searchRetryToken = 0

    // Selected IGDB metadata
    @State private var selectedMatch: IGDBGameMetadata?
    @State private var igdbId: Int?
    @State private var ttbHastilySeconds: Int?
    @State private var ttbNormallySeconds: Int?
    @State private var ttbCompletelySeconds: Int?
    @State private var preferredTTBMode: TimeToBeatMode = .normally

    // Form fields
    @State private var title = ""
    @State private var platform = "PS5"
    @State private var status: GameStatus
    @State private var developer = ""
    @State private var genres = ""
    @State private var releaseYearText = ""
    @State private var summary = ""
    @State private var ttbHoursText = ""
    @State private var initialHoursText = ""
    @State private var coverURLText = ""
    @State private var hasReleaseDate = false
    @State private var releaseDate = Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now

    private let commonPlatforms = ["PS5", "Switch 2", "Switch", "Steam Deck", "PC", "Mac", "Xbox Series X", "iOS"]

    init(initialStatus: GameStatus = .queued) {
        self.initialStatus = initialStatus
        let configured = IGDBCredentialStore.shared.resolveCredentials().source != .missing
        _isIGDBConfigured = State(initialValue: configured)
        _mode = State(initialValue: configured ? .search : .form)
        _status = State(initialValue: initialStatus)
    }

    private var existingIGDBIDs: Set<Int> {
        Set(allGames.compactMap(\.igdbId))
    }

    private var hasAnyIGDBTTB: Bool {
        ttbHastilySeconds != nil || ttbNormallySeconds != nil || ttbCompletelySeconds != nil
    }

    private var availableTTBModes: [TimeToBeatMode] {
        TimeToBeatMode.allCases.filter { ttbSeconds(for: $0) != nil }
    }

    private var platformChips: [String] {
        var result: [String] = []
        var seen = Set<String>()

        func appendUnique(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }

        if let matchPlatforms = selectedMatch?.platforms {
            for item in matchPlatforms {
                appendUnique(item)
                if item == "PC" {
                    appendUnique("Steam Deck")
                }
            }
        }

        for preset in commonPlatforms {
            appendUnique(preset)
        }
        return result
    }

    var body: some View {
        NavigationStack {
            Group {
                if mode == .search {
                    searchView
                } else {
                    formView
                }
            }
            .background(Color.gvBackground)
            .navigationTitle("Add Game")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if mode == .search {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add Manually") {
                            clearSelectedMatch()
                            mode = .form
                        }
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") { saveGame() }
                            .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 540)
        #endif
        .onAppear {
            let configured = IGDBCredentialStore.shared.resolveCredentials().source != .missing
            isIGDBConfigured = configured
            if !configured && mode == .search {
                mode = .form
            }
        }
        .task(id: "\(mode == .search)|\(searchQuery)|\(searchRetryToken)") {
            guard mode == .search else { return }
            await performDebouncedSearch()
        }
    }

    // MARK: - Search Mode

    private var searchView: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

            Divider()

            searchContent
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField("Search IGDB…", text: $searchQuery)
                .textFieldStyle(.plain)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                #endif

            if isSearching {
                ProgressView()
                    .controlSize(.small)
            } else if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.gvBorder, lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private var searchContent: some View {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        if let searchError {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.secondary)
                Text("Search failed")
                    .font(.headline)
                Text(searchError)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                HStack(spacing: 10) {
                    Button("Retry") {
                        searchRetryToken += 1
                    }
                    .buttonStyle(.bordered)
                    Button("Add Manually") {
                        title = trimmed
                        clearSelectedMatch()
                        mode = .form
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .font(.subheadline.weight(.medium))
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if trimmed.count < 2 {
            VStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.secondary)
                Text("Search IGDB")
                    .font(.headline)
                Text("Find cover art, release info, and Time to Beat estimates automatically.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if hasSearched && searchResults.isEmpty && !isSearching {
            VStack(spacing: 12) {
                Image(systemName: "gamecontroller")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.secondary)
                Text("No Results")
                    .font(.headline)
                Text("Try another title or add this game manually.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Add \"\(trimmed)\" Manually") {
                    clearSelectedMatch()
                    title = trimmed
                    mode = .form
                }
                .buttonStyle(.bordered)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(searchResults) { match in
                        Button {
                            applyMatch(match)
                            mode = .form
                        } label: {
                            searchResultRow(match)
                        }
                        .buttonStyle(.plain)

                        if match.id != searchResults.last?.id {
                            Divider()
                                .padding(.leading, 72)
                        }
                    }
                }
                .padding(.bottom, 16)
            }
        }
    }

    private func searchResultRow(_ match: IGDBGameMetadata) -> some View {
        let alreadyInLibrary = existingIGDBIDs.contains(match.id)

        return HStack(spacing: 12) {
            CoverPosterView(
                title: match.title,
                urlString: match.coverURLString,
                width: 44,
                cornerRadius: 6
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(match.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    if !match.byline.isEmpty {
                        Text(match.byline)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if alreadyInLibrary {
                        Text("In Library")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.gvSecondaryBackground, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.gvBorder, lineWidth: 0.5)
                            )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let ttb = match.preferredTTBSeconds {
                Text(DurationFormatter.estimatedHours(seconds: ttb))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    // MARK: - Form Mode

    private var formView: some View {
        Form {
            if !isIGDBConfigured {
                Section {
                    Text("Add Twitch credentials in Settings to search IGDB automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let selectedMatch {
                Section {
                    HStack(spacing: 12) {
                        CoverPosterView(
                            title: selectedMatch.title,
                            urlString: selectedMatch.coverURLString,
                            width: 46,
                            cornerRadius: 6
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(selectedMatch.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            if !selectedMatch.byline.isEmpty {
                                Text(selectedMatch.byline)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Button("Change") {
                            mode = .search
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("Game") {
                TextField("Title", text: $title)
                TextField("Platform", text: $platform)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(platformChips, id: \.self) { preset in
                            Button(preset) {
                                platform = preset
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(platform == preset ? .primary : .secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                Picker("Status", selection: $status) {
                    ForEach(GameStatus.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
            }

            Section("Time") {
                if hasAnyIGDBTTB {
                    Picker("Time to Beat Mode", selection: $preferredTTBMode) {
                        ForEach(availableTTBModes) { mode in
                            if let secs = ttbSeconds(for: mode) {
                                Text("\(mode.displayName) · \(DurationFormatter.estimatedHours(seconds: secs))")
                                    .tag(mode)
                            }
                        }
                    }
                    TextField("Custom Override (Hours)", text: $ttbHoursText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                } else {
                    TextField("Estimated Hours to Beat", text: $ttbHoursText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
                TextField("Hours Already Played", text: $initialHoursText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
            }

            Section("Details") {
                TextField("Developer (Optional)", text: $developer)
                TextField("Genres (Optional)", text: $genres)
                TextField("Release Year (Optional)", text: $releaseYearText)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                Toggle("Track Release Date", isOn: $hasReleaseDate)
                if hasReleaseDate {
                    DatePicker("Release Date", selection: $releaseDate, displayedComponents: .date)
                }
                TextField("Cover Image URL (Optional)", text: $coverURLText)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif
                TextField("Summary (Optional)", text: $summary, axis: .vertical)
                    .lineLimit(2...6)
            }

            if isIGDBConfigured && selectedMatch == nil {
                Section {
                    Button("Search IGDB Instead") {
                        if searchQuery.isEmpty {
                            searchQuery = title
                        }
                        mode = .search
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Actions

    private func performDebouncedSearch() async {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            isSearching = false
            hasSearched = false
            searchResults = []
            searchError = nil
            return
        }

        searchError = nil
        do {
            try await Task.sleep(for: .milliseconds(350))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }

        isSearching = true
        defer {
            if !Task.isCancelled {
                isSearching = false
            }
        }

        do {
            let matches = try await IGDBClient.shared.searchGames(query: trimmed)
            guard !Task.isCancelled else { return }
            searchResults = matches
            hasSearched = true
            searchError = nil
        } catch is CancellationError {
            return
        } catch let error as IGDBError where error == .missingCredentials {
            guard !Task.isCancelled else { return }
            isIGDBConfigured = false
            mode = .form
        } catch {
            guard !Task.isCancelled else { return }
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            searchError = error.localizedDescription
            hasSearched = true
        }
    }

    private func applyMatch(_ match: IGDBGameMetadata) {
        selectedMatch = match
        igdbId = match.id
        title = match.title
        developer = match.developer
        genres = match.genres
        summary = match.summary
        coverURLText = match.coverURLString ?? ""
        releaseYearText = match.releaseYear.map(String.init) ?? ""

        if let date = match.releaseDate {
            hasReleaseDate = true
            releaseDate = date
        } else {
            hasReleaseDate = false
        }

        if let firstPlatform = match.platforms.first {
            platform = firstPlatform
        }

        ttbHastilySeconds = match.ttbHastilySeconds
        ttbNormallySeconds = match.ttbNormallySeconds
        ttbCompletelySeconds = match.ttbCompletelySeconds
        ttbHoursText = ""

        if match.ttbNormallySeconds != nil {
            preferredTTBMode = .normally
        } else if match.ttbHastilySeconds != nil {
            preferredTTBMode = .hastily
        } else if match.ttbCompletelySeconds != nil {
            preferredTTBMode = .completely
        } else {
            preferredTTBMode = .normally
        }
    }

    private func clearSelectedMatch() {
        selectedMatch = nil
        igdbId = nil
        ttbHastilySeconds = nil
        ttbNormallySeconds = nil
        ttbCompletelySeconds = nil
        preferredTTBMode = .normally
    }

    private func ttbSeconds(for mode: TimeToBeatMode) -> Int? {
        switch mode {
        case .hastily: ttbHastilySeconds
        case .normally: ttbNormallySeconds
        case .completely: ttbCompletelySeconds
        }
    }

    private func saveGame() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let nextQueueOrder = (allGames.filter { $0.status == .queued }.map(\.queueOrder).max() ?? -1) + 1
        let parsedTTB = Double(ttbHoursText.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? Int(($0 * 3600).rounded()) : nil }
        let parsedPlayed = Double(initialHoursText.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? Int(($0 * 3600).rounded()) : nil } ?? 0
        let parsedYear = Int(releaseYearText.trimmingCharacters(in: .whitespaces))
        let trimmedCover = coverURLText.trimmingCharacters(in: .whitespacesAndNewlines)

        let entry = GameEntry(
            igdbId: igdbId,
            title: trimmedTitle,
            platform: platform.trimmingCharacters(in: .whitespacesAndNewlines),
            status: status,
            releaseYear: parsedYear ?? (hasReleaseDate ? Calendar.current.component(.year, from: releaseDate) : nil),
            releaseDate: hasReleaseDate ? releaseDate : nil,
            developer: developer.trimmingCharacters(in: .whitespacesAndNewlines),
            genres: genres.trimmingCharacters(in: .whitespacesAndNewlines),
            summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
            coverURLString: trimmedCover.isEmpty ? nil : trimmedCover,
            ttbHastilySeconds: ttbHastilySeconds,
            ttbNormallySeconds: ttbNormallySeconds,
            ttbCompletelySeconds: ttbCompletelySeconds,
            ttbCustomSeconds: parsedTTB,
            preferredTTBMode: preferredTTBMode,
            manualPlaytimeAdjustmentSeconds: parsedPlayed,
            queueOrder: status == .queued ? nextQueueOrder : 0,
            startedAt: (status == .playing || status == .completed || parsedPlayed > 0) ? .now : nil,
            finishedAt: status == .completed ? .now : nil,
            lastPlayedAt: (status == .playing || parsedPlayed > 0) ? .now : nil
        )

        modelContext.insert(entry)
        try? modelContext.save()

        if let coverURL = entry.coverURLString {
            CoverImageCache.shared.prefetch(urlStrings: [coverURL])
        }
        SharedModelContainer.reloadWidgets()
        coordinator.selectedGameID = entry.id
        dismiss()
    }
}
