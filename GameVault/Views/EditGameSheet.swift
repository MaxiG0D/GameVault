import SwiftData
import SwiftUI

struct EditGameSheet: View {
    @Bindable var game: GameEntry

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var title: String
    @State private var platform: String
    @State private var developer: String
    @State private var genres: String
    @State private var releaseYearText: String
    @State private var summary: String
    @State private var coverURLText: String
    @State private var ttbHoursText: String
    @State private var hasReleaseDate: Bool
    @State private var releaseDate: Date

    init(game: GameEntry) {
        self.game = game
        _title = State(initialValue: game.title)
        _platform = State(initialValue: game.platform)
        _developer = State(initialValue: game.developer)
        _genres = State(initialValue: game.genres)
        _releaseYearText = State(initialValue: game.releaseYear.map(String.init) ?? "")
        _summary = State(initialValue: game.summary)
        _coverURLText = State(initialValue: game.coverURLString ?? "")
        _ttbHoursText = State(initialValue: game.effectiveTTBHours.map { String(format: "%.1f", $0) } ?? "")
        _hasReleaseDate = State(initialValue: game.releaseDate != nil)
        _releaseDate = State(initialValue: game.releaseDate ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Game") {
                    TextField("Title", text: $title)
                    TextField("Platform", text: $platform)
                    TextField("Developer", text: $developer)
                    TextField("Genres", text: $genres)
                    TextField("Release Year", text: $releaseYearText)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    Toggle("Track Release Date", isOn: $hasReleaseDate)
                    if hasReleaseDate {
                        DatePicker("Release Date", selection: $releaseDate, displayedComponents: .date)
                    }
                }

                Section("Media & Estimate") {
                    TextField("Cover Image URL", text: $coverURLText)
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif
                    TextField("Custom Time to Beat (Hours)", text: $ttbHoursText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }

                Section("About") {
                    TextField("Summary", text: $summary, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .formStyle(.grouped)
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
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 500)
        #endif
    }

    private func saveChanges() {
        game.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        game.platform = platform.trimmingCharacters(in: .whitespacesAndNewlines)
        game.developer = developer.trimmingCharacters(in: .whitespacesAndNewlines)
        game.genres = genres.trimmingCharacters(in: .whitespacesAndNewlines)
        game.releaseYear = Int(releaseYearText.trimmingCharacters(in: .whitespaces))
        game.releaseDate = hasReleaseDate ? releaseDate : nil
        game.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)

        let trimmedCover = coverURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        game.coverURLString = trimmedCover.isEmpty ? nil : trimmedCover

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
