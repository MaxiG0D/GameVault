import SwiftData
import SwiftUI

struct LogSessionSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case addSession = "Add Session"
        case setTotal = "Set Total"
        var id: String { rawValue }
    }

    @Bindable var game: GameEntry

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var mode: Mode = .addSession
    @State private var hours: Int = 1
    @State private var minutes: Int = 0
    @State private var sessionDate: Date = .now
    @State private var note: String = ""
    @State private var totalHoursText: String = ""

    private let quickPresets: [(label: String, minutes: Int)] = [
        ("+30m", 30),
        ("+1h", 60),
        ("+1.5h", 90),
        ("+2h", 120)
    ]

    init(game: GameEntry) {
        self.game = game
        _totalHoursText = State(initialValue: String(format: "%.1f", game.totalPlaytimeHours))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if mode == .addSession {
                    Section("Duration") {
                        HStack(spacing: 8) {
                            ForEach(quickPresets, id: \.label) { preset in
                                Button {
                                    applyPreset(minutes: preset.minutes)
                                } label: {
                                    Text(preset.label)
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.bordered)
                                .tint(selectedMinutesTotal == preset.minutes ? .primary : .secondary)
                            }
                        }

                        Stepper(value: $hours, in: 0...24) {
                            HStack {
                                Text("Hours")
                                Spacer()
                                Text("\(hours)")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Stepper(value: $minutes, in: 0...55, step: 5) {
                            HStack {
                                Text("Minutes")
                                Spacer()
                                Text("\(minutes)")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Section("Details") {
                        DatePicker("Date", selection: $sessionDate, displayedComponents: .date)
                        TextField("Note (Optional)", text: $note)
                    }
                } else {
                    Section("Total Playtime") {
                        HStack {
                            Text("Hours")
                            Spacer()
                            TextField("0.0", text: $totalHoursText)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                #if os(iOS)
                                .keyboardType(.decimalPad)
                                #endif
                        }
                        Text("Currently \(DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds)) logged across sessions and adjustments.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(game.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 360)
        #endif
        .presentationDetents([.medium])
    }

    private var selectedMinutesTotal: Int {
        hours * 60 + minutes
    }

    private var canSave: Bool {
        switch mode {
        case .addSession:
            return selectedMinutesTotal > 0
        case .setTotal:
            guard let val = Double(totalHoursText.trimmingCharacters(in: .whitespaces)) else { return false }
            return val >= 0
        }
    }

    private func applyPreset(minutes total: Int) {
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            hours = total / 60
            minutes = total % 60
        }
    }

    private func save() {
        withAnimation(Motion.resolve(Motion.heroPromote, reduceMotion: reduceMotion)) {
            switch mode {
            case .addSession:
                game.logSession(
                    durationSeconds: selectedMinutesTotal * 60,
                    date: sessionDate,
                    note: note,
                    in: modelContext
                )
            case .setTotal:
                if let hoursValue = Double(totalHoursText.trimmingCharacters(in: .whitespaces)) {
                    game.setTotalPlaytime(seconds: Int((hoursValue * 3600).rounded()))
                }
            }
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
        dismiss()
    }
}
