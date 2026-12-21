import SwiftData
import SwiftUI

struct AddGameSheet: View {
    let initialStatus: GameStatus

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var title = ""
    @State private var platform = "PS5"
    @State private var status: GameStatus
    @State private var developer = ""
    @State private var genres = ""
    @State private var releaseYearText = ""
    @State private var ttbHoursText = ""
    @State private var initialHoursText = ""
    @State private var coverURLText = ""
    @State private var isUnreleased = false
    @State private var releaseDate = Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now

    private let commonPlatforms = ["PS5", "Switch 2", "Switch", "Steam Deck", "PC", "Mac", "Xbox Series X", "iOS"]

    init(initialStatus: GameStatus = .queued) {
        self.initialStatus = initialStatus
        _status = State(initialValue: initialStatus)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Game") {
                    TextField("Title", text: $title)
                    TextField("Platform", text: $platform)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(commonPlatforms, id: \.self) { preset in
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

                Section("Details") {
                    TextField("Developer (Optional)", text: $developer)
                    TextField("Genre (Optional)", text: $genres)
                    TextField("Release Year (Optional)", text: $releaseYearText)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    Toggle("Unreleased", isOn: $isUnreleased)
                    if isUnreleased {
                        DatePicker("Release Date", selection: $releaseDate, displayedComponents: .date)
                    }
                    TextField("Cover Image URL (Optional)", text: $coverURLText)
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif
                }

                Section("Time") {
                    TextField("Estimated Hours to Beat", text: $ttbHoursText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                    TextField("Hours Already Played", text: $initialHoursText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add Game")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { saveGame() }
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 500)
        #endif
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
            title: trimmedTitle,
            platform: platform.trimmingCharacters(in: .whitespacesAndNewlines),
            status: status,
            releaseYear: parsedYear ?? (isUnreleased ? Calendar.current.component(.year, from: releaseDate) : nil),
            releaseDate: isUnreleased ? releaseDate : nil,
            developer: developer.trimmingCharacters(in: .whitespacesAndNewlines),
            genres: genres.trimmingCharacters(in: .whitespacesAndNewlines),
            coverURLString: trimmedCover.isEmpty ? nil : trimmedCover,
            ttbCustomSeconds: parsedTTB,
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
