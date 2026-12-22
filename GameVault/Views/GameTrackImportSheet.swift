import SwiftData
import SwiftUI

struct GameTrackImportSheet: View {
    let preview: GameTrackImportPreview
    let existingCount: Int
    let onImported: (GameTrackImportResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var includeSteamCollection = false
    @State private var replaceExistingLibrary: Bool
    @State private var isImporting = false
    @State private var errorMessage: String?

    init(
        preview: GameTrackImportPreview,
        existingCount: Int,
        onImported: @escaping (GameTrackImportResult) -> Void
    ) {
        self.preview = preview
        self.existingCount = existingCount
        self.onImported = onImported
        _replaceExistingLibrary = State(initialValue: existingCount <= 12)
    }

    private var filteredCount: Int {
        preview.filteredGames(includeSteamCollection: includeSteamCollection).count
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section("Export Source") {
                    LabeledContent("File") {
                        Text(preview.sourceName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                    }
                    if let exportDate = preview.exportDate {
                        LabeledContent("Exported") {
                            Text(exportDate.formatted(date: .abbreviated, time: .shortened))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let appVersion = preview.appVersion, !appVersion.isEmpty {
                        LabeledContent("GameTrack Version") {
                            Text(appVersion)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("To Import") {
                    countRow("Playing", value: preview.count(for: .playing, includeSteamCollection: includeSteamCollection))
                    countRow("Queued", value: preview.count(for: .queued, includeSteamCollection: includeSteamCollection))
                    let onHoldCount = preview.count(for: .onHold, includeSteamCollection: includeSteamCollection)
                    if onHoldCount > 0 {
                        countRow("On Hold", value: onHoldCount)
                    }
                    countRow("Completed", value: preview.count(for: .completed, includeSteamCollection: includeSteamCollection))
                    countRow("Dropped", value: preview.count(for: .dropped, includeSteamCollection: includeSteamCollection))
                    countRow("Reviews", value: preview.reviewCount(includeSteamCollection: includeSteamCollection))
                    countRow("Sessions", value: preview.sessionCount(includeSteamCollection: includeSteamCollection))
                }

                Section("Options") {
                    if preview.steamSyncedCollectionCount > 0 {
                        Toggle(isOn: $includeSteamCollection.animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion))) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Include Steam collection")
                                Text("\(preview.steamSyncedCollectionCount) unplayed Steam-synced entries with no review or rating.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if existingCount > 0 {
                        Toggle(isOn: $replaceExistingLibrary) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Replace existing library")
                                Text(replaceExistingLibrary
                                     ? "Removes your current \(existingCount) games before importing."
                                     : "Keeps your current library and skips duplicates.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                }
                .gvGroupedRowBackground()
            }
            .gvGroupedFormStyle()
            .navigationTitle("Import GameTrack")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isImporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(filteredCount == 1 ? "Import 1 Game" : "Import \(filteredCount) Games") {
                        runImport()
                    }
                    .disabled(filteredCount == 0 || isImporting)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 500)
        #endif
        .presentationBackground(Color.gvBackground)
    }

    private func countRow(_ title: String, value: Int) -> some View {
        LabeledContent(title) {
            Text("\(value)")
                .monospacedDigit()
                .fontWeight(.medium)
                .contentTransition(.numericText())
        }
    }

    private func runImport() {
        isImporting = true
        errorMessage = nil
        do {
            let options = GameTrackImportOptions(
                includeSteamCollection: includeSteamCollection,
                replaceExistingLibrary: replaceExistingLibrary
            )
            let result = try GameTrackImporter.commit(preview: preview, options: options, into: modelContext)
            onImported(result)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isImporting = false
        }
    }
}
