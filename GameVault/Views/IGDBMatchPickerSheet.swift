import SwiftUI

struct IGDBMatchPickerSheet: View {
    let initialQuery: String
    var currentIGDBId: Int? = nil
    let onSelect: (IGDBGameMetadata) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var searchText: String
    @State private var results: [IGDBGameMetadata] = []
    @State private var isLoading = false
    @State private var hasSearched = false
    @State private var errorMessage: String?
    @State private var isMissingCredentials = false
    @State private var retryToken = 0

    init(
        initialQuery: String,
        currentIGDBId: Int? = nil,
        onSelect: @escaping (IGDBGameMetadata) -> Void
    ) {
        self.initialQuery = initialQuery
        self.currentIGDBId = currentIGDBId
        self.onSelect = onSelect
        _searchText = State(initialValue: initialQuery)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchHeader
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                Divider()

                contentArea
            }
            .background(Color.gvBackground)
            .navigationTitle("Match on IGDB")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 500)
        #endif
        .presentationBackground(Color.gvBackground)
        .task(id: "\(searchText)|\(retryToken)") {
            await performDebouncedSearch()
        }
    }

    private var searchHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField("Search IGDB…", text: $searchText)
                .textFieldStyle(.plain)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                #endif

            if isLoading {
                ProgressView()
                    .controlSize(.small)
            } else if !searchText.isEmpty {
                Button {
                    searchText = ""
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
    private var contentArea: some View {
        if isMissingCredentials {
            ContentUnavailableView(
                "IGDB Not Configured",
                systemImage: "key",
                description: Text("Add your Twitch Client ID and Client Secret in Settings to search IGDB.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.secondary)
                Text("Could not search IGDB")
                    .font(.headline)
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Button("Retry") {
                    retryToken += 1
                }
                .buttonStyle(.bordered)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if searchText.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
            ContentUnavailableView(
                "Search IGDB",
                systemImage: "magnifyingglass",
                description: Text("Type at least 2 characters to find a matching game.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if hasSearched && results.isEmpty && !isLoading {
            ContentUnavailableView(
                "No Matches",
                systemImage: "gamecontroller",
                description: Text("Try a shorter or alternate game title.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(results) { game in
                        Button {
                            onSelect(game)
                            dismiss()
                        } label: {
                            resultRow(for: game)
                        }
                        .buttonStyle(.plain)

                        if game.id != results.last?.id {
                            Divider()
                                .padding(.leading, 72)
                        }
                    }
                }
                .padding(.bottom, 16)
            }
        }
    }

    private func resultRow(for game: IGDBGameMetadata) -> some View {
        HStack(spacing: 12) {
            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: 44,
                cornerRadius: 6
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(game.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !game.byline.isEmpty {
                    Text(game.byline)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                if let ttb = game.preferredTTBSeconds {
                    Text(DurationFormatter.estimatedHours(seconds: ttb))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if game.id == currentIGDBId {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func performDebouncedSearch() async {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard IGDBCredentialStore.shared.resolveCredentials().source != .missing else {
            isMissingCredentials = true
            isLoading = false
            results = []
            errorMessage = nil
            return
        }
        isMissingCredentials = false

        guard trimmed.count >= 2 else {
            isLoading = false
            hasSearched = false
            results = []
            errorMessage = nil
            return
        }

        errorMessage = nil
        do {
            try await Task.sleep(for: .milliseconds(350))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }

        isLoading = true
        defer {
            if !Task.isCancelled {
                isLoading = false
            }
        }

        do {
            let matches = try await IGDBClient.shared.searchGames(query: trimmed)
            guard !Task.isCancelled else { return }
            results = matches
            hasSearched = true
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch let error as IGDBError where error == .missingCredentials {
            guard !Task.isCancelled else { return }
            isMissingCredentials = true
            results = []
        } catch {
            guard !Task.isCancelled else { return }
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            errorMessage = error.localizedDescription
            hasSearched = true
        }
    }
}
