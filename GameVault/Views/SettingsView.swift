import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var allGames: [GameEntry]

    @State private var showingClearConfirm = false

    var body: some View {
        Form {
            Section("Library") {
                LabeledContent("Games Tracked") {
                    Text("\(allGames.count)")
                        .monospacedDigit()
                }
                LabeledContent("Storage") {
                    Text(SharedModelContainer.isUsingAppGroupStorage ? "Shared App Group" : "Local")
                        .foregroundStyle(.secondary)
                }
                Button("Load Sample Library") {
                    SampleDataSeeder.seed(in: modelContext)
                }
                Button("Clear Library", role: .destructive) {
                    showingClearConfirm = true
                }
                .disabled(allGames.isEmpty)
            }

            Section("Coming in Next Phases") {
                LabeledContent("IGDB Search & Time to Beat", value: "Phase 2")
                LabeledContent("GameTrack CSV Import", value: "Phase 5")
                LabeledContent("JSON & CSV Backup Export", value: "Phase 5")
            }

            Section("About") {
                LabeledContent("Version", value: "0.1.0")
                LabeledContent("Sync Container") {
                    Text(AppConstants.cloudKitContainerID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .confirmationDialog(
            "Clear all \(allGames.count) games?",
            isPresented: $showingClearConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear Library", role: .destructive) {
                SampleDataSeeder.clearAllGames(in: modelContext)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes all games, sessions, and reviews from your device.")
        }
    }
}
