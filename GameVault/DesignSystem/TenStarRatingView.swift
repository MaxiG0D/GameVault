import SwiftUI

struct TenStarRatingView: View {
    @Binding var rating: Int?
    var starSize: CGFloat = 19
    var onChange: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var poppedStar: Int?
    @State private var isDragging = false

    private let maxStars = 10

    var body: some View {
        GeometryReader { proxy in
            let slotWidth = proxy.size.width / CGFloat(maxStars)

            HStack(spacing: 0) {
                ForEach(1...maxStars, id: \.self) { star in
                    let isFilled = (rating ?? 0) >= star
                    let isPopped = poppedStar == star

                    Button {
                        selectStar(star, allowClear: true)
                    } label: {
                        Image(systemName: "star.fill")
                            .font(.system(size: starSize, weight: .regular))
                            .foregroundStyle(isFilled ? Color.gvStar : Color.primary.opacity(0.16))
                            .scaleEffect(isPopped && !reduceMotion ? 1.24 : 1.0)
                            .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: isFilled)
                            .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: isPopped)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(star) out of 10 stars")
                    .accessibilityAddTraits(rating == star ? .isSelected : [])
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        isDragging = true
                        let index = Int((value.location.x / max(1, slotWidth)).rounded(.down)) + 1
                        let clamped = min(maxStars, max(1, index))
                        if rating != clamped {
                            selectStar(clamped, allowClear: false)
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
        }
        .frame(height: max(30, starSize + 12))
        #if os(iOS)
        .sensoryFeedback(.selection, trigger: rating)
        #endif
    }

    private func selectStar(_ star: Int, allowClear: Bool) {
        let next: Int? = (allowClear && !isDragging && rating == star) ? nil : star
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            rating = next
            poppedStar = next
        }
        onChange?()
        if next != nil {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                if poppedStar == next {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        poppedStar = nil
                    }
                }
            }
        }
    }
}

struct ReadOnlyStarsView: View {
    let rating: Int
    var starSize: CGFloat = 11
    var spacing: CGFloat = 1.5

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(1...10, id: \.self) { star in
                Image(systemName: "star.fill")
                    .font(.system(size: starSize))
                    .foregroundStyle(star <= rating ? Color.gvStar : Color.primary.opacity(0.14))
            }
        }
        .accessibilityLabel("\(rating) out of 10 stars")
    }
}
