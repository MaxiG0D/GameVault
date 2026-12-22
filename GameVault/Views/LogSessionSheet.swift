import SwiftData
import SwiftUI

struct LogSessionSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case addSession = "Add Session"
        case setTotal = "Set Total"
        var id: String { rawValue }
    }

    /// The room inside the safe area, and the safe area around it.
    private struct Canvas: Equatable {
        var size: CGSize = .zero
        var insets = EdgeInsets()

        var fullWidth: CGFloat { size.width + insets.leading + insets.trailing }
        var fullHeight: CGFloat { size.height + insets.top + insets.bottom }
        /// Wider than tall: the art fills the leading side. Otherwise it fills the top.
        var isSide: Bool { fullWidth > fullHeight }
        var isShort: Bool { fullHeight < 480 }
        var isRoomy: Bool { isSide ? !isShort : fullWidth >= 540 }
        var margin: CGFloat { isRoomy ? 28 : 20 }
        /// The whole cover when there is room for it.
        var sideArtWidth: CGFloat { min(fullHeight * 2 / 3, fullWidth * 0.46) }
        /// Clear of the bar down the side of a closed Duo.
        var trailing: CGFloat { insets.trailing > 40 ? insets.trailing + 6 : insets.trailing + margin }
    }

    private enum Field { case total, note }

    /// The crop chosen when the sheet took this shape. Kept between modes, so the art holds still while its room grows.
    private final class Framing {
        var canvas = Canvas()
        var top: CGFloat = 0
    }

    @Bindable var game: GameEntry

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppCoordinator.self) private var coordinator

    @State private var mode: Mode = .addSession
    @State private var hours: Int = 1
    @State private var minutes: Int = 0
    @State private var sessionDate: Date = .now
    @State private var note: String = ""
    @State private var totalHoursText: String = ""
    @State private var showsCalendar = false
    @State private var art: (image: PlatformImage, tone: CoverTone, focus: CoverFocus?)?
    @State private var canvas = Canvas()
    @State private var framing = Framing()
    @FocusState private var focus: Field?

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
        ZStack {
            Color.gvBackground
                .ignoresSafeArea()

            if let art, coordinator.coverBackdropStyle != .off, !reduceTransparency {
                ChosenBackdrop(image: Image(platformImage: art.image), tone: art.tone, continuesArt: true)
                    .transition(.opacity)
            }

            // Measured first, so nothing is laid out twice as the sheet rises.
            if canvas.size.width > 0 {
                if canvas.isSide {
                    sideLayout
                } else {
                    stackedLayout
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        // The art runs edge to edge, so the layouts add the insets themselves. The keyboard still counts.
        .ignoresSafeArea(.container)
        .background {
            Color.clear
                .onGeometryChange(for: Canvas.self) { proxy in
                    Canvas(size: proxy.size, insets: proxy.safeAreaInsets)
                } action: { canvas = $0 }
                .ignoresSafeArea(.keyboard)
        }
        .onAppear {
            // Already in memory from the screen behind, so the sheet rises with its art.
            if let image = CoverImageCache.shared.cachedImage(for: game.coverURLString),
               let cgImage = Self.cgImage(image), let tone = CoverTone(cgImage),
               let focus = CoverFocusStore.savedFocus(for: game.coverURLString) {
                art = (image, tone, focus)
            }
        }
        .task { await loadArt() }
        #if os(macOS)
        .frame(width: 740, height: 500)
        #else
        .sensoryFeedback(.selection, trigger: selectedMinutesTotal)
        .background { SheetWidthFollowsSizing().frame(width: 0, height: 0) }
        .presentationSizing(AddGameSheet.WideSizing(
            isPad: UIDevice.current.userInterfaceIdiom == .pad, width: 740, padHeight: 540
        ))
        .presentationDragIndicator(.visible)
        #endif
        .presentationBackground(Color.gvBackground)
    }

    // MARK: - Layout

    private var stackedLayout: some View {
        let top = max(canvas.insets.top, canvas.isRoomy ? 20 : 16)
        let bottom = max(canvas.insets.bottom + 4, 20)

        return ScrollView {
            VStack(spacing: 0) {
                // Takes whatever height the controls leave.
                Color.clear
                    .frame(minHeight: 150, maxHeight: .infinity)
                    .background(alignment: .top) { topArt }

                controls
                    .padding(.leading, canvas.insets.leading + canvas.margin)
                    .padding(.trailing, canvas.trailing)
                    .frame(maxWidth: canvas.isRoomy ? 640 : .infinity)
                    .padding(.bottom, bottom)
            }
            .frame(width: canvas.fullWidth)
            .frame(minHeight: canvas.fullHeight)
        }
        .modifier(ChosenScroll(isTyping: focus != nil))
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .top) {
            topBar
                .padding(.leading, canvas.insets.leading + canvas.margin)
                .padding(.trailing, canvas.trailing)
                .padding(.top, top)
        }
    }

    private var sideLayout: some View {
        let top = max(canvas.insets.top, canvas.isShort ? 16 : 24)
        let bottom = max(canvas.insets.bottom, canvas.isShort ? 16 : 28)
        let artWidth = canvas.sideArtWidth
        let leading = artWidth + canvas.margin

        return ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: canvas.isShort ? 10 : 20)
                controls
            }
            .padding(.top, top + barHeight)
            .padding(.bottom, bottom)
            .frame(width: canvas.fullWidth - leading - canvas.trailing)
            .frame(minHeight: canvas.fullHeight)
        }
        .modifier(ChosenScroll(isTyping: focus != nil))
        .scrollDismissesKeyboard(.interactively)
        .frame(width: canvas.fullWidth - leading - canvas.trailing)
        .padding(.leading, leading)
        .frame(width: canvas.fullWidth, alignment: .leading)
        .background(alignment: .topLeading) { sideArt(width: artWidth) }
        .overlay(alignment: .top) {
            modePicker
                .frame(height: barHeight)
                .padding(.leading, leading)
                .padding(.trailing, canvas.trailing)
                .padding(.top, top)
        }
        .overlay(alignment: .topLeading) {
            closeButton
                .padding(.leading, max(16, canvas.insets.leading))
                .padding(.top, top)
        }
    }

    /// The part of the cover worth seeing, dissolving into its own blur.
    private var topArt: some View {
        GeometryReader { proxy in
            let height = proxy.size.height + 24
            let coverHeight = max(height, canvas.fullWidth * coverAspect)
            artImage
                .frame(width: canvas.fullWidth, height: coverHeight)
                .offset(y: -coverHeight * artTop(height: height, coverHeight: coverHeight))
                .frame(width: canvas.fullWidth, height: height, alignment: .top)
                .clipped()
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.56),
                            .init(color: .black.opacity(0.72), location: 0.70),
                            .init(color: .black.opacity(0.24), location: 0.86),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var coverAspect: CGFloat {
        guard let size = art?.image.size, size.width > 0 else { return 1.5 }
        return size.height / size.width
    }

    private func artTop(height: CGFloat, coverHeight: CGFloat) -> CGFloat {
        guard let focus = art?.focus, height > 0 else { return 0 }
        let window = height / coverHeight
        guard framing.canvas != canvas else { return min(framing.top, 1 - window) }
        let bar = max(canvas.insets.top, canvas.isRoomy ? 20 : 16) + barHeight + 8
        framing.top = focus.cropTop(
            window: window,
            clear: min(bar / height, 0.5)...0.62,
            fadeEnd: 0.92,
            trailing: canvas.insets.trailing / canvas.fullWidth
        )
        framing.canvas = canvas
        return framing.top
    }

    private func sideArt(width: CGFloat) -> some View {
        artImage
            .frame(width: width, height: canvas.fullHeight)
            .clipped()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.72),
                        .init(color: .black.opacity(0.5), location: 0.88),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .leading, endPoint: .trailing
                )
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var artImage: some View {
        if let art {
            Image(platformImage: art.image)
                .resizable()
                .scaledToFill()
                .transition(.opacity)
        } else {
            Color.gvSecondaryBackground
                .overlay {
                    if game.coverURLString?.isEmpty ?? true {
                        Image(systemName: "gamecontroller")
                            .font(.system(size: 72))
                            .foregroundStyle(.tertiary)
                    }
                }
        }
    }

    // MARK: - Top bar

    private var barHeight: CGFloat {
        #if os(macOS)
        AddCornerButton.size
        #else
        44
        #endif
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            closeButton
            modePicker
        }
        .frame(height: barHeight)
    }

    private var closeButton: some View {
        #if os(macOS)
        AddCornerButton(title: "Cancel", systemImage: "xmark") { dismiss() }
            .keyboardShortcut(.cancelAction)
        #else
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: barHeight, height: barHeight)
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cancel")
        #endif
    }

    private var modePicker: some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases) { item in
                let isActive = mode == item
                Button {
                    focus = nil
                    withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) { mode = item }
                } label: {
                    Text(item.rawValue)
                        .font(AddControl.font(.callout, mac: 14).weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isActive ? AddControl.onSelection(colorScheme) : Color.primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if isActive {
                                Capsule()
                                    .fill(AddControl.selection(colorScheme))
                                    .matchedGeometryEffect(id: "mode", in: selection)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(height: barHeight)
        // Tinted, so the unselected name reads over bright art.
        .glassEffect(.regular.tint(colorScheme == .dark ? .black.opacity(0.35) : .white.opacity(0.3)), in: .capsule)
    }

    @Namespace private var selection

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 0) {
            heading
                .modifier(FadesUnderBar(limit: barHeight + 24, over: 24))

            gap

            // The buttons stay put between modes; only the number inside changes.
            HStack(spacing: 8) {
                stepButton(
                    "minus",
                    label: mode == .addSession ? "Less Time" : "One Hour Less",
                    isEnabled: mode == .addSession ? selectedMinutesTotal > 0 : (parsedTotalHours ?? 0) > 0
                ) {
                    if mode == .addSession { adjustMinutes(-5) } else { adjustTotal(-1) }
                }
                ZStack {
                    if mode == .addSession {
                        durationText
                            .transition(.opacity)
                    } else {
                        totalField
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity)
                stepButton(
                    "plus",
                    label: mode == .addSession ? "More Time" : "One Hour More",
                    isEnabled: mode == .setTotal || selectedMinutesTotal < Self.maxMinutes
                ) {
                    if mode == .addSession { adjustMinutes(5) } else { adjustTotal(1) }
                }
            }
            .frame(height: numberSize)
            // Moves as one: without it the digits jump ahead of the row.
            .geometryGroup()
            .modifier(FadesUnderBar(limit: barHeight + 24, over: 12))

            gap

            if mode == .addSession {
                VStack(spacing: canvas.isShort ? 10 : 14) {
                    presetRow
                        .modifier(FadesUnderBar(limit: barHeight + 24, over: 12))
                    detailsRow
                }
                .geometryGroup()
                // Out before the number slides over it, in once the number has left.
                .transition(.asymmetric(
                    insertion: .opacity.animation(.easeOut(duration: 0.18).delay(reduceMotion ? 0 : 0.16)),
                    removal: .opacity.animation(.easeOut(duration: 0.07))
                ))

                gap
            }

            Button(mode == .addSession ? "Log Session" : "Set Total") { save() }
                .buttonStyle(AddPrimaryButtonStyle())
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
        }
    }

    /// Beside the art the rows share out the full height. Under it they stay together and the art takes the rest.
    @ViewBuilder
    private var gap: some View {
        if canvas.isSide {
            Spacer(minLength: canvas.isShort ? 12 : 18)
        } else {
            Color.clear.frame(height: 18)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(game.title)
                .font(.system(size: canvas.isRoomy ? 36 : 28, weight: .bold))
                .lineLimit(canvas.isShort ? 1 : 2)
                .minimumScaleFactor(0.7)
                // Takes its height from the art instead of shrinking.
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            HStack {
                Text(playtimePreviewText)
                    .contentTransition(.numericText())
                Spacer(minLength: 8)
                if let fraction = projectedProgressFraction {
                    Text("\(Int((fraction * 100).rounded()))%")
                        .contentTransition(.numericText())
                }
            }
            .font(AddControl.font(.body, mac: 16).weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)

            if let fraction = projectedProgressFraction {
                ThinProgressBar(fraction: fraction, height: 6, tint: GameStatus.playing.tintColor)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .geometryGroup()
    }

    private var numberSize: CGFloat { canvas.isShort ? 54 : canvas.isSide ? 68 : 58 }

    private var durationText: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("\(hours)")
                .contentTransition(.numericText(value: Double(hours)))
            unit("h")
                .padding(.trailing, 8)
            Text(String(format: "%02d", minutes))
                .contentTransition(.numericText(value: Double(selectedMinutesTotal)))
            unit("m")
        }
        .font(.system(size: numberSize, weight: .bold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .opacity(selectedMinutesTotal > 0 ? 1 : 0.45)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DurationFormatter.sessionDuration(seconds: selectedMinutesTotal * 60))
    }

    private func unit(_ text: String) -> some View {
        Text(text)
            .font(.system(size: numberSize * 0.5, weight: .semibold))
            .padding(.leading, 2)
    }

    private var totalField: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            TextField("0", text: $totalHoursText)
                .textFieldStyle(.plain)
                .font(.system(size: numberSize, weight: .bold))
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .fixedSize()
                .focused($focus, equals: .total)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .accessibilityLabel("Total Hours")
            unit("h")
        }
        .contentShape(.rect)
        .onTapGesture { focus = .total }
    }

    /// Hold to keep going.
    private func stepButton(
        _ systemImage: String, label: LocalizedStringKey, isEnabled: Bool, action: @escaping () -> Void
    ) -> some View {
        HoldButton(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(isEnabled ? 1 : 0.3))
                .frame(width: 58, height: 58)
                .background(AddControl.neutral(colorScheme), in: .circle)
                .contentShape(.circle)
        }
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    private var presetRow: some View {
        HStack(spacing: 8) {
            ForEach(quickPresets, id: \.label) { preset in
                let isSelected = selectedMinutesTotal == preset.minutes
                Button {
                    applyPreset(minutes: preset.minutes)
                } label: {
                    Text(preset.label)
                        .font(AddControl.font(.body, mac: 15).weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isSelected ? AddControl.onSelection(colorScheme) : Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            isSelected ? AddControl.selection(colorScheme) : AddControl.neutral(colorScheme),
                            in: .capsule
                        )
                        .contentShape(.capsule)
                }
                .buttonStyle(TactileButtonStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var detailsRow: some View {
        HStack(spacing: 8) {
            Button {
                focus = nil
                showsCalendar = true
            } label: {
                Label(dateLabel, systemImage: "calendar")
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .background(AddControl.neutral(colorScheme), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(TactileButtonStyle())
            .fixedSize()
            .accessibilityLabel("Date, \(dateLabel)")
            .popover(isPresented: $showsCalendar) {
                DatePicker("Date", selection: $sessionDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(12)
                    #if os(iOS)
                    .frame(width: 320)
                    #endif
                    .presentationCompactAdaptation(.popover)
            }
            .onChange(of: sessionDate) { showsCalendar = false }

            TextField("Note", text: $note, prompt: Text("Note").foregroundStyle(Color.primary.opacity(0.55)))
                .textFieldStyle(.plain)
                .focused($focus, equals: .note)
                .submitLabel(.done)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(AddControl.neutral(colorScheme), in: .capsule)
                .contentShape(.capsule)
                .onTapGesture { focus = .note }
        }
        .font(AddControl.font(.body, mac: 15).weight(.medium))
        .foregroundStyle(.primary)
    }

    private var dateLabel: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(sessionDate) { return "Today" }
        if calendar.isDateInYesterday(sessionDate) { return "Yesterday" }
        if calendar.isDate(sessionDate, equalTo: .now, toGranularity: .year) {
            return sessionDate.formatted(.dateTime.month(.abbreviated).day())
        }
        return sessionDate.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private static func cgImage(_ image: PlatformImage) -> CGImage? {
        #if os(iOS)
        image.cgImage
        #else
        image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }

    private func loadArt() async {
        guard art == nil, let coverURL = game.coverURLString,
              let image = await CoverImageCache.shared.loadImage(from: coverURL),
              let cgImage = Self.cgImage(image) else { return }
        let tone = await Task.detached { CoverTone(cgImage) }.value
        // Before the art shows, so it never moves once it is on screen. The first reading ever can take
        // much longer than the rest, so past a second the art shows from its top.
        Task.detached { await CoverFocusStore.shared.focus(for: coverURL, image: cgImage) }
        var focus = CoverFocusStore.savedFocus(for: coverURL)
        for _ in 0..<20 where focus == nil {
            try? await Task.sleep(for: .milliseconds(50))
            focus = CoverFocusStore.savedFocus(for: coverURL)
        }
        guard !Task.isCancelled, let tone else { return }
        withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
            art = (image, tone, focus)
        }
    }

    // MARK: - Values

    private static let maxMinutes = 24 * 60 + 55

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
        let current = DurationFormatter.hoursCompact(seconds: game.totalPlaytimeSeconds)
        let projected = DurationFormatter.hoursCompact(seconds: projectedTotalSeconds)
        return current == projected ? current : "\(current) → \(projected)"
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

    private func adjustMinutes(_ delta: Int) {
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            let total = min(Self.maxMinutes, max(0, selectedMinutesTotal + delta))
            hours = total / 60
            minutes = total % 60
        }
    }

    private func adjustTotal(_ delta: Double) {
        let updated = max(0, (parsedTotalHours ?? game.totalPlaytimeHours) + delta)
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            totalHoursText = String(format: "%.1f", updated)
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

/// Gone before typing pushes a row under the buttons at the top.
private struct FadesUnderBar: ViewModifier {
    let limit: CGFloat
    let over: CGFloat

    func body(content: Content) -> some View {
        content.visualEffect { [limit, over] content, proxy in
            let y = proxy.frame(in: .scrollView).minY
            return content.opacity(min(1, max(0, (y - limit + over) / over)))
        }
    }
}

/// One step per tap, then a quick run while held. The system's repeating button crawls.
private struct HoldButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label

    @State private var isPressed = false
    @State private var didRepeat = false

    var body: some View {
        Button {
            // Lifting after a run is not one more tap.
            if !didRepeat { action() }
            didRepeat = false
        } label: {
            label
        }
        .buttonStyle(Style(isPressed: $isPressed))
        .onChange(of: isPressed) { _, pressed in
            if pressed { didRepeat = false }
        }
        .task(id: isPressed) {
            guard isPressed else { return }
            try? await Task.sleep(for: .milliseconds(400))
            while !Task.isCancelled {
                didRepeat = true
                action()
                try? await Task.sleep(for: .milliseconds(90))
            }
        }
    }

    private struct Style: ButtonStyle {
        @Binding var isPressed: Bool

        func makeBody(configuration: Configuration) -> some View {
            TactileButtonStyle(pressedScale: 0.92)
                .makeBody(configuration: configuration)
                .onChange(of: configuration.isPressed) { _, pressed in isPressed = pressed }
        }
    }
}
