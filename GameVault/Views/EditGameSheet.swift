import SwiftData
import SwiftUI

struct EditGameSheet: View {
    @Bindable var game: GameEntry

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppCoordinator.self) private var coordinator

    @State private var title: String
    @State private var developer: String
    @State private var genres: String
    @State private var releaseYearText: String
    @State private var summary: String
    @State private var coverURLText: String
    @State private var ttbHoursText: String
    @State private var hasReleaseDate: Bool
    @State private var releaseDate: Date

    @State private var igdbId: Int?
    @State private var ttbHastilySeconds: Int?
    @State private var ttbNormallySeconds: Int?
    @State private var ttbCompletelySeconds: Int?
    @State private var isRefreshingIGDB = false
    @State private var showingIGDBMatchPicker = false
    @State private var igdbStatusText: String?
    @State private var igdbErrorMessage: String?

    init(game: GameEntry) {
        self.game = game
        _title = State(initialValue: game.title)
        _developer = State(initialValue: game.developer)
        _genres = State(initialValue: game.genres)
        _releaseYearText = State(initialValue: game.releaseYear.map(String.init) ?? "")
        _summary = State(initialValue: game.summary)
        _coverURLText = State(initialValue: game.coverURLString ?? "")
        _ttbHoursText = State(
            initialValue: game.ttbCustomSeconds.flatMap { $0 > 0 ? String(format: "%.1f", Double($0) / 3600.0) : nil } ?? ""
        )
        _hasReleaseDate = State(initialValue: game.releaseDate != nil)
        _releaseDate = State(initialValue: game.releaseDate ?? .now)
        _igdbId = State(initialValue: game.igdbId)
        _ttbHastilySeconds = State(initialValue: game.ttbHastilySeconds)
        _ttbNormallySeconds = State(initialValue: game.ttbNormallySeconds)
        _ttbCompletelySeconds = State(initialValue: game.ttbCompletelySeconds)
    }

    private var ttbSummaryText: String? {
        var parts: [String] = []
        if let h = ttbHastilySeconds, h > 0 {
            parts.append("Main \(DurationFormatter.estimatedHours(seconds: h))")
        }
        if let n = ttbNormallySeconds, n > 0 {
            parts.append("Normally \(DurationFormatter.estimatedHours(seconds: n))")
        }
        if let c = ttbCompletelySeconds, c > 0 {
            parts.append("100% \(DurationFormatter.estimatedHours(seconds: c))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section("IGDB Metadata") {
                    LabeledContent("Linked Entry") {
                        Text(igdbId.map { "IGDB #\($0)" } ?? "Not linked")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    if let ttbSummaryText {
                        LabeledContent("IGDB Time to Beat") {
                            Text(ttbSummaryText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    Button {
                        refreshFromIGDB()
                    } label: {
                        HStack {
                            Text("Refresh Metadata from IGDB")
                            if isRefreshingIGDB {
                                Spacer()
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                    }
                    .disabled(isRefreshingIGDB)

                    if igdbId != nil {
                        Button("Change IGDB Match…") {
                            showingIGDBMatchPicker = true
                        }
                        .disabled(isRefreshingIGDB)
                    }

                    if let igdbStatusText {
                        Text(igdbStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Game") {
                    LabeledContent("Title") {
                        TextField("Title", text: $title)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Developer") {
                        TextField("Developer", text: $developer)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Genres") {
                        TextField("Genres", text: $genres)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Release Year") {
                        TextField("Release Year", text: $releaseYearText)
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    }
                    Toggle("Track Release Date", isOn: $hasReleaseDate)
                    if hasReleaseDate {
                        DatePicker("Release Date", selection: $releaseDate, displayedComponents: .date)
                    }
                }

                Section("Media & Estimate") {
                    LabeledContent("Cover URL") {
                        TextField("https://", text: $coverURLText)
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            #endif
                    }
                    LabeledContent("Hours to Beat") {
                        TextField("Automatic", text: $ttbHoursText)
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                    }
                }

                Section("About") {
                    TextField("Summary", text: $summary, axis: .vertical)
                        .lineLimit(3...8)
                }
                }
                .gvGroupedRowBackground()
            }
            .gvGroupedFormStyle()
            .navigationTitle("Edit Game")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveChanges() }
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .sheet(isPresented: $showingIGDBMatchPicker) {
                IGDBMatchPickerSheet(
                    initialQuery: title,
                    currentIGDBId: igdbId
                ) { metadata in
                    applyMetadataToForm(metadata, status: "Matched IGDB #\(metadata.id). Tap Save to keep changes.")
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
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 540)
        #endif
        .presentationBackground(Color.gvBackground)
    }

    private func refreshFromIGDB() {
        guard let igdbId else {
            showingIGDBMatchPicker = true
            return
        }

        isRefreshingIGDB = true
        igdbStatusText = nil

        Task { @MainActor in
            defer { isRefreshingIGDB = false }
            do {
                let metadata = try await IGDBClient.shared.fetchGame(id: igdbId)
                applyMetadataToForm(metadata, status: "Updated from IGDB. Tap Save to keep changes.")
            } catch {
                igdbErrorMessage = error.localizedDescription
            }
        }
    }

    private func applyMetadataToForm(_ metadata: IGDBGameMetadata, status: String) {
        igdbId = metadata.id
        if !metadata.developer.isEmpty {
            developer = metadata.developer
        }
        if !metadata.genres.isEmpty {
            genres = metadata.genres
        }
        if !metadata.summary.isEmpty {
            summary = metadata.summary
        }
        if let coverURL = metadata.coverURLString, !coverURL.isEmpty {
            coverURLText = coverURL
        }
        if let year = metadata.releaseYear {
            releaseYearText = String(year)
        }
        if let date = metadata.releaseDate {
            hasReleaseDate = true
            releaseDate = date
        }
        if let hastily = metadata.ttbHastilySeconds, hastily > 0 {
            ttbHastilySeconds = hastily
        }
        if let normally = metadata.ttbNormallySeconds, normally > 0 {
            ttbNormallySeconds = normally
        }
        if let completely = metadata.ttbCompletelySeconds, completely > 0 {
            ttbCompletelySeconds = completely
        }
        igdbStatusText = status
    }

    private func saveChanges() {
        game.igdbId = igdbId
        game.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        game.developer = developer.trimmingCharacters(in: .whitespacesAndNewlines)
        game.genres = genres.trimmingCharacters(in: .whitespacesAndNewlines)
        game.releaseYear = Int(releaseYearText.trimmingCharacters(in: .whitespaces))
        game.releaseDate = hasReleaseDate ? releaseDate : nil
        game.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)

        let trimmedCover = coverURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        game.coverURLString = trimmedCover.isEmpty ? nil : trimmedCover

        game.ttbHastilySeconds = ttbHastilySeconds
        game.ttbNormallySeconds = ttbNormallySeconds
        game.ttbCompletelySeconds = ttbCompletelySeconds

        let trimmedTTB = ttbHoursText.trimmingCharacters(in: .whitespaces)
        if trimmedTTB.isEmpty {
            game.ttbCustomSeconds = nil
        } else if let hours = Double(trimmedTTB), hours > 0 {
            game.ttbCustomSeconds = Int((hours * 3600).rounded())
        }

        game.updatedAt = .now
        try? modelContext.save()

        if let coverURL = game.coverURLString {
            CoverImageCache.shared.prefetch(urlStrings: [coverURL])
        }
        SharedModelContainer.reloadWidgets()
        dismiss()
    }
}
