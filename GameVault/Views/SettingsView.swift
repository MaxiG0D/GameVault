import CloudKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppCoordinator.self) private var coordinator
    #if os(macOS)
    @EnvironmentObject private var updater: Updater
    #endif
    @Query private var allGames: [GameEntry]

    @AppStorage(TrailerSettings.showsTitlesKey) private var showsTrailerTitles = true
    @AppStorage(DetailCardStyle.key) private var cardStyle = DetailCardStyle.artwork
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
    @State private var credentialSource: IGDBCredentialSource = IGDBCredentialStore.shared.resolveCredentials().source
    @State private var igdbClientID = IGDBCredentialStore.shared.customClientID()
    @State private var igdbClientSecret = ""
    @State private var showingIGDBCredentials = IGDBCredentialStore.shared.resolveCredentials().source == .missing
    @State private var isTestingIGDB = false
    @State private var isBackfillingIGDB = false
    @State private var backfillProgressText: String?
    @State private var iCloudStatusText = "Checking…"

    private var gamesNeedingIGDBBackfill: [GameEntry] {
        allGames.filter { game in
            guard game.igdbId != nil else { return false }
            let missingDev = game.developer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let missingCover = (game.coverURLString ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let missingSummary = game.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let missingGenres = game.genres.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let missingTTB = (game.ttbHastilySeconds ?? 0) <= 0
                && (game.ttbNormallySeconds ?? 0) <= 0
                && (game.ttbCompletelySeconds ?? 0) <= 0
            return missingDev || missingCover || missingSummary || missingGenres || missingTTB
        }
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        Form {
            Group {
            if let statusBanner {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(GameStatus.completed.tintColor)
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

            Section("Game Card") {
                Picker("Layout", selection: $cardStyle) {
                    ForEach(DetailCardStyle.allCases) { style in
                        Text(style.displayName).tag(style)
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

            Section("Cover Backdrop") {
                ForEach(CoverBackdropStyle.allCases) { style in
                    Button {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            coordinator.coverBackdropStyle = style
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

                            if coordinator.coverBackdropStyle == style {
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

            Section("Trailers") {
                Toggle("Show Titles", isOn: $showsTrailerTitles)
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

            Section("IGDB Database") {
                LabeledContent("Status") {
                    Text(credentialSource.displayLabel)
                        .foregroundStyle(.secondary)
                }

                Button {
                    testIGDBConnection()
                } label: {
                    HStack {
                        Text("Test Connection")
                        if isTestingIGDB {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .disabled(credentialSource == .missing || isTestingIGDB || isBackfillingIGDB)

                Button {
                    backfillMissingIGDBMetadata()
                } label: {
                    HStack {
                        let count = gamesNeedingIGDBBackfill.count
                        Text(count > 0 ? "Backfill Missing Metadata (\(count))" : "Backfill Missing Metadata")
                        Spacer()
                        if isBackfillingIGDB {
                            if let backfillProgressText {
                                Text(backfillProgressText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .disabled(
                    credentialSource == .missing
                        || isTestingIGDB
                        || isBackfillingIGDB
                        || gamesNeedingIGDBBackfill.isEmpty
                )

                DisclosureGroup("Twitch Credentials", isExpanded: $showingIGDBCredentials) {
                    TextField("Client ID", text: $igdbClientID)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif

                    SecureField("Client Secret", text: $igdbClientSecret)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif

                    Button("Save Credentials") {
                        saveIGDBCredentials()
                    }
                    .disabled(
                        igdbClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || igdbClientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )

                    if credentialSource == .customOverride {
                        Button("Remove Custom Credentials", role: .destructive) {
                            removeIGDBCredentials()
                        }
                    }

                    Text("Credentials can also be supplied at build time via gitignored Secrets.xcconfig.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("About") {
                LabeledContent("Version", value: appVersionDisplay)
                #if os(macOS)
                if updater.isConfigured {
                    Toggle("Automatically Check for Updates", isOn: $updater.automaticallyChecksForUpdates)
                    Button("Check for Updates…") {
                        updater.check()
                    }
                    .disabled(!updater.canCheck)
                }
                #endif
                LabeledContent("iCloud Sync") {
                    Text("\(iCloudStatusText) · \(SharedModelContainer.cloudKitEnvironmentLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Sync Container") {
                    Text(AppConstants.cloudKitContainerID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            }
            .gvGroupedRowBackground()
        }
        .gvGroupedFormStyle()
        .navigationTitle("Settings")
        .onAppear {
            credentialSource = IGDBCredentialStore.shared.resolveCredentials().source
            igdbClientID = IGDBCredentialStore.shared.customClientID()
        }
        .task {
            await checkICloudStatus()
        }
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
            .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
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

    private var appVersionDisplay: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let build, !build.isEmpty {
            return "\(short) (\(build))"
        }
        return short
    }

    private func todayStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: .now)
    }

    private func testIGDBConnection() {
        isTestingIGDB = true
        statusBanner = nil

        Task { @MainActor in
            defer { isTestingIGDB = false }
            do {
                try await IGDBClient.shared.verifyConnection()
                statusBanner = "Connected to IGDB."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func backfillMissingIGDBMetadata() {
        let targets = gamesNeedingIGDBBackfill
        guard !targets.isEmpty else { return }

        isBackfillingIGDB = true
        statusBanner = nil
        backfillProgressText = "Updating 1 of \(targets.count)…"

        Task { @MainActor in
            defer {
                isBackfillingIGDB = false
                backfillProgressText = nil
            }
            var updatedCount = 0
            var coverURLs: [String?] = []

            for (index, game) in targets.enumerated() {
                guard let igdbId = game.igdbId else { continue }
                backfillProgressText = "Updating \(index + 1) of \(targets.count)…"
                do {
                    let metadata = try await IGDBClient.shared.fetchGame(id: igdbId)
                    game.applyIGDBMetadata(metadata)
                    updatedCount += 1
                    coverURLs.append(game.coverURLString)
                } catch {
                    continue
                }
            }

            try? modelContext.save()
            if !coverURLs.isEmpty {
                CoverImageCache.shared.prefetch(urlStrings: coverURLs)
            }
            SharedModelContainer.reloadWidgets()
            statusBanner = "Updated \(updatedCount) of \(targets.count) games from IGDB."
        }
    }

    private func saveIGDBCredentials() {
        do {
            try IGDBCredentialStore.shared.saveCustomCredentials(
                clientID: igdbClientID,
                clientSecret: igdbClientSecret
            )
            igdbClientSecret = ""
            credentialSource = IGDBCredentialStore.shared.resolveCredentials().source
            showingIGDBCredentials = false
            statusBanner = "Saved IGDB credentials."
            Task {
                await IGDBClient.shared.invalidateCachedToken()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeIGDBCredentials() {
        IGDBCredentialStore.shared.clearCustomCredentials()
        igdbClientID = ""
        igdbClientSecret = ""
        credentialSource = IGDBCredentialStore.shared.resolveCredentials().source
        statusBanner = "Removed custom IGDB credentials."
        Task {
            await IGDBClient.shared.invalidateCachedToken()
        }
    }

    private func checkICloudStatus() async {
        do {
            let status = try await CKContainer(identifier: AppConstants.cloudKitContainerID).accountStatus()
            switch status {
            case .available:
                iCloudStatusText = "Signed In"
            case .noAccount:
                iCloudStatusText = "Not Signed In"
            case .restricted:
                iCloudStatusText = "Restricted"
            case .temporarilyUnavailable:
                iCloudStatusText = "Temporarily Unavailable"
            default:
                iCloudStatusText = "Unavailable"
            }
        } catch {
            iCloudStatusText = "Unavailable"
        }
    }
}

private struct PreviewWrapper: Identifiable {
    let id = UUID()
    let preview: GameTrackImportPreview
}
