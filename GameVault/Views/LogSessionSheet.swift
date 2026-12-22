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
        ("30m", 30),
        ("1h", 60),
        ("1.5h", 90),
        ("2h", 120)
    ]

    init(game: GameEntry) {
        self.game = game
        _totalHoursText = State(initialValue: String(format: "%.1f", game.totalPlaytimeHours))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    gameHeader

                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    if mode == .addSession {
                        addSessionContent
                    } else {
                        setTotalContent
                    }

                    primaryActionButton
                        .padding(.top, 2)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.gvBackground)
            .navigationTitle("Log Playtime")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: selectedMinutesTotal)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 440, minHeight: 480)
        #endif
        .presentationBackground(Color.gvBackground)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var gameHeader: some View {
        HStack(spacing: 12) {
            CoverPosterView(title: game.title, urlString: game.coverURLString, width: 38, cornerRadius: 6)

            VStack(alignment: .leading, spacing: 5) {
                Text(game.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(playtimePreviewText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())

                if let fraction = projectedProgressFraction {
                    ThinProgressBar(fraction: fraction, height: 2.5)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var addSessionContent: some View {
        VStack(spacing: 14) {
            Text(formattedSelectedDuration)
                .font(.largeTitle.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(selectedMinutesTotal > 0 ? Color.primary : Color.secondary)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)

            HStack(spacing: 8) {
                ForEach(quickPresets, id: \.label) { preset in
                    let isSelected = selectedMinutesTotal == preset.minutes
                    Button {
                        applyPreset(minutes: preset.minutes)
                    } label: {
                        Text(preset.label)
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? Color.gvBackground : Color.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                isSelected ? Color.primary : Color.gvSecondaryBackground,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isSelected ? Color.primary : Color.gvBorder, lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(TactileButtonStyle())
                }
            }

            HStack(spacing: 0) {
                stepperColumn(
                    title: "Hours",
                    valueText: "\(hours)h",
                    canDecrement: hours > 0,
                    canIncrement: hours < 24,
                    onDecrement: { adjustHours(-1) },
                    onIncrement: { adjustHours(1) }
                )

                Rectangle()
                    .fill(Color.gvSeparator.opacity(0.45))
                    .frame(width: 0.5, height: 28)

                stepperColumn(
                    title: "Minutes",
                    valueText: "\(minutes)m",
                    canDecrement: minutes > 0 || hours > 0,
                    canIncrement: minutes < 55 || hours < 24,
                    onDecrement: { adjustMinutes(-5) },
                    onIncrement: { adjustMinutes(5) }
                )
            }
            .padding(.vertical, 12)
            .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.gvBorder.opacity(0.6), lineWidth: 0.5)
            )

            VStack(spacing: 0) {
                DatePicker("Date", selection: $sessionDate, displayedComponents: .date)
                    .font(.subheadline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                Divider()
                    .padding(.leading, 14)

                TextField("Session note (optional)", text: $note)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
            }
            .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.gvBorder.opacity(0.6), lineWidth: 0.5)
            )
        }
    }

    private func stepperColumn(
        title: String,
        valueText: String,
        canDecrement: Bool,
        canIncrement: Bool,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                stepperButton(systemImage: "minus", isEnabled: canDecrement, action: onDecrement)
                    .accessibilityLabel("Decrease \(title)")

                Text(valueText)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .frame(minWidth: 38)

                stepperButton(systemImage: "plus", isEnabled: canIncrement, action: onIncrement)
                    .accessibilityLabel("Increase \(title)")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func stepperButton(
        systemImage: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.4))
                .frame(width: 32, height: 32)
                .background(Color.gvBackground, in: Circle())
                .overlay(Circle().strokeBorder(Color.gvBorder, lineWidth: 0.5))
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.90))
        .disabled(!isEnabled)
    }

    private var setTotalContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    TextField("0.0", text: $totalHoursText)
                        .textFieldStyle(.plain)
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif

                    Text("hours")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    totalNudgeButton(label: "-1h", delta: -1)
                    totalNudgeButton(label: "+1h", delta: 1)
                }
            }
            .padding(14)
            .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.gvBorder.opacity(0.6), lineWidth: 0.5)
            )

            Text("Currently \(DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds)) logged across sessions and adjustments.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private func totalNudgeButton(label: String, delta: Double) -> some View {
        Button {
            let current = parsedTotalHours ?? game.totalPlaytimeHours
            let updated = max(0, current + delta)
            withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                totalHoursText = String(format: "%.1f", updated)
            }
        } label: {
            Text(label)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Color.gvBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.gvBorder, lineWidth: 0.5)
                )
        }
        .buttonStyle(TactileButtonStyle())
    }

    private var primaryActionButton: some View {
        Button {
            save()
        } label: {
            Text(primaryButtonTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(canSave ? Color.white : Color.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    canSave ? GameStatus.playing.solidFillColor : Color.gvSecondaryBackground,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
        }
        .buttonStyle(TactileButtonStyle())
        .disabled(!canSave)
        .keyboardShortcut(.defaultAction)
    }

    private var selectedMinutesTotal: Int {
        hours * 60 + minutes
    }

    private var parsedTotalHours: Double? {
        Double(totalHoursText.trimmingCharacters(in: .whitespaces))
    }

    private var projectedTotalSeconds: Int {
        switch mode {
        case .addSession:
            return game.totalPlaytimeSeconds + selectedMinutesTotal * 60
        case .setTotal:
            guard let val = parsedTotalHours, val >= 0 else { return game.totalPlaytimeSeconds }
            return Int((val * 3600).rounded())
        }
    }

    private var projectedProgressFraction: Double? {
        guard let ttb = game.effectiveTTBSeconds, ttb > 0 else { return nil }
        return min(1.0, max(0.0, Double(projectedTotalSeconds) / Double(ttb)))
    }

    private var playtimePreviewText: String {
        let current = DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds)
        let projected = DurationFormatter.hoursShort(seconds: projectedTotalSeconds)
        var text = current == projected ? current : "\(current) → \(projected)"
        if let fraction = projectedProgressFraction {
            text += " · \(Int((fraction * 100).rounded()))%"
        }
        return text
    }

    private var formattedSelectedDuration: String {
        if hours > 0 && minutes > 0 {
            return "\(hours)h \(minutes)m"
        }
        if hours > 0 {
            return "\(hours)h"
        }
        return "\(minutes)m"
    }

    private var primaryButtonTitle: String {
        switch mode {
        case .addSession:
            return selectedMinutesTotal > 0 ? "Log \(formattedSelectedDuration)" : "Select Duration"
        case .setTotal:
            return "Update Playtime"
        }
    }

    private var canSave: Bool {
        switch mode {
        case .addSession:
            return selectedMinutesTotal > 0
        case .setTotal:
            guard let val = parsedTotalHours else { return false }
            return val >= 0
        }
    }

    private func applyPreset(minutes total: Int) {
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            hours = total / 60
            minutes = total % 60
        }
    }

    private func adjustHours(_ delta: Int) {
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            hours = min(24, max(0, hours + delta))
        }
    }

    private func adjustMinutes(_ delta: Int) {
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            let total = min(24 * 60 + 55, max(0, selectedMinutesTotal + delta))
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
                if let hoursValue = parsedTotalHours {
                    game.setTotalPlaytime(seconds: Int((hoursValue * 3600).rounded()))
                }
            }
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
        dismiss()
    }
}
