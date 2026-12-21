import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var showingClearConfirm = false
    @State private var showingImporter = false
    @State private var importPreview: GameTrackImportPreview?
    @State private var statusBanner: String?
    @State private var errorMessage: String?

    @State private var exportDocument: GameVaultExportDocument?
    @State private var exportContentType: UTType = .json
    @State private var exportFilename = "GameVault_Backup"
    @State private var showingExporter = false
    @State private var selectedIcon: AppIconChoice = AppIconChoice.current()

    var body: some View {
        @Bindable var coordinator = coordinator

        Form {
            if let statusBanner {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                        Text(statusBanner)
                            .font(.subheadline)
                    }
                }
            }

            Section("Appearance") {
                Picker("Mode", selection: $coordinator.appAppearance) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Dark Style") {
                ForEach(DarkTheme.allCases) { theme in
                    Button {
                        withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                            coordinator.darkTheme = theme
                        }
                    } label: {
                        HStack(spacing: 12) {
                            darkThemeSwatch(for: theme)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(theme.displayName)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(theme.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if coordinator.darkTheme == theme {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("Wide Screen Detail") {
                ForEach(DetailPresentationStyle.allCases) { style in
                    Button {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            coordinator.detailPresentationStyle = style
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: style.systemImage)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .center)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(style.displayName)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(style.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if coordinator.detailPresentationStyle == style {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("App Icon") {
                ForEach(AppIconChoice.allCases) { choice in
                    Button {
                        selectIcon(choice)
                    } label: {
                        HStack(spacing: 12) {
                            Image(choice.previewAssetName)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(Color.gvBorder, lineWidth: 0.5)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(choice.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(choice.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if selectedIcon == choice {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selectedIcon == choice ? .isSelected : [])
                }
            }

            Section("Library") {
                LabeledContent("Games Tracked") {
                    Text("\(allGames.count)")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                LabeledContent("Storage") {
                    Text(SharedModelContainer.isUsingAppGroupStorage ? "Shared App Group" : "Local")
                        .foregroundStyle(.secondary)
                }
                Button("Load Sample Library") {
                    SampleDataSeeder.seed(in: modelContext)
                    statusBanner = "Loaded sample games."
                }
                Button("Clear Library", role: .destructive) {
                    showingClearConfirm = true
                }
                .disabled(allGames.isEmpty)
            }

            Section("Import & Backup") {
                Button("Import from GameTrack…") {
                    statusBanner = nil
                    showingImporter = true
                }
                Button("Export JSON Backup…") {
                    prepareJSONExport()
                }
                .disabled(allGames.isEmpty)
                Button("Export CSV…") {
                    prepareCSVExport()
                }
                .disabled(allGames.isEmpty)
            }

            Section("Coming Next") {
                LabeledContent("IGDB Search & Time to Beat", value: "Phase 2")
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
                statusBanner = "Cleared library."
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes all games, sessions, and reviews from your device.")
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.zip, .commaSeparatedText, .folder],
            allowsMultipleSelection: false
        ) { result in
            handleImportSelection(result)
        }
        .sheet(item: Binding(
            get: { importPreview.map(PreviewWrapper.init) },
            set: { if $0 == nil { importPreview = nil } }
        )) { wrapper in
            GameTrackImportSheet(
                preview: wrapper.preview,
                existingCount: allGames.count
            ) { result in
                let skippedNote = result.skippedCount > 0 ? ", skipped \(result.skippedCount) duplicates" : ""
                statusBanner = "Imported \(result.importedCount) games and \(result.sessionsImportedCount) sessions\(skippedNote)."
            }
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: exportDocument,
            contentType: exportContentType,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case .success:
                statusBanner = exportContentType == .json ? "Exported JSON backup." : "Exported CSV file."
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
            exportDocument = nil
        }
        .alert(
            "Import or Export Error",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func selectIcon(_ choice: AppIconChoice) {
        let previous = selectedIcon
        selectedIcon = choice
        Task { @MainActor in
            do {
                try await choice.apply()
            } catch {
                selectedIcon = previous
                errorMessage = "Could not change app icon: \(error.localizedDescription)"
            }
        }
    }

    private func handleImportSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                importPreview = try GameTrackImporter.parsePreview(from: url)
            } catch {
                errorMessage = error.localizedDescription
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func prepareJSONExport() {
        do {
            let data = try LibraryExporter.exportJSONData(games: allGames)
            exportContentType = .json
            exportFilename = "GameVault_Backup_\(todayStamp())"
            exportDocument = GameVaultExportDocument(data: data, contentType: .json)
            showingExporter = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func prepareCSVExport() {
        let data = LibraryExporter.exportCSVData(games: allGames)
        exportContentType = .commaSeparatedText
        exportFilename = "GameVault_Library_\(todayStamp())"
        exportDocument = GameVaultExportDocument(data: data, contentType: .commaSeparatedText)
        showingExporter = true
    }

    private func darkThemeSwatch(for theme: DarkTheme) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(theme.darkBackgroundColor)
                .frame(width: 34, height: 24)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.gvBorder, lineWidth: 0.5)
                )

            HStack(spacing: 3) {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 4, height: 4)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(theme.darkSecondaryBackgroundColor)
                    .frame(width: 16, height: 10)
            }
            .padding(.leading, 5)
        }
    }

    private func todayStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: .now)
    }
}

private struct PreviewWrapper: Identifiable {
    let id = UUID()
    let preview: GameTrackImportPreview
}
