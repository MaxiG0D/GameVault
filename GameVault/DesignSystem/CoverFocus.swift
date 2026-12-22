import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Where the interesting parts of a cover are, so a wide crop can show the hero instead of the logo or the sky.
struct CoverFocus: Codable, Equatable, Sendable {
    private static let columns = 12
    private static let rows = 36
    /// Bump when the reading changes, so saved ones are redone.
    fileprivate static let version = 2

    /// Row by row from the top. Faces count most, then whatever draws the eye. Lettering counts against.
    private let weights: [Float]
    /// Where each figure that matters starts, as a share of the cover's height.
    private let figureTops: [CGFloat]

    /// Takes a moment: call off the main actor, or read a saved one from `CoverFocusStore`.
    /// Throws when Vision can't look for what draws the eye, which can pass.
    init(_ image: CGImage) throws {
        let faceRequest = VNDetectFaceRectanglesRequest()
        let peopleRequest = VNDetectHumanRectanglesRequest()
        peopleRequest.upperBodyOnly = false
        let attentionRequest = VNGenerateAttentionBasedSaliencyImageRequest()
        let objectRequest = VNGenerateObjectnessBasedSaliencyImageRequest()
        let wordRequest = VNRecognizeTextRequest()
        wordRequest.usesLanguageCorrection = false
        let letteringRequest = VNDetectTextRectanglesRequest()
        let figureRequest = VNGenerateForegroundInstanceMaskRequest()

        try VNImageRequestHandler(cgImage: image).perform([
            faceRequest, peopleRequest, attentionRequest, objectRequest, wordRequest, letteringRequest, figureRequest
        ])

        let faces = (faceRequest.results ?? []).filter { $0.confidence > 0.6 }.map(\.boundingBox)

        var lettering = [Float](repeating: 0, count: Self.columns * Self.rows)
        let words = (wordRequest.results ?? []).filter { $0.confidence >= 0.3 }.map(\.boundingBox)
        // Shapes that only look like letters turn up on faces.
        let shapes = (letteringRequest.results ?? []).map(\.boundingBox)
            .filter { shape in !faces.contains { $0.intersects(shape) } }
        for box in words + shapes {
            for (cell, share) in Self.cells(in: box) { lettering[cell] = max(lettering[cell], share) }
        }

        var weights = [Float](repeating: 0, count: lettering.count)
        for map in [attentionRequest.results?.first, objectRequest.results?.first] {
            guard let map = map as? VNSaliencyImageObservation, let eye = Self.grid(map.pixelBuffer) else { continue }
            for cell in weights.indices { weights[cell] += eye[cell] * (1 - 0.9 * lettering[cell]) }
        }
        let total = weights.reduce(0, +)
        if total > 0 {
            for cell in weights.indices { weights[cell] /= total }
        }

        var figureTops: [CGFloat] = []
        if let mask = figureRequest.results?.first?.instanceMask {
            let figures = Self.figures(mask, eye: weights, lettering: lettering)
            for cell in weights.indices { weights[cell] += figures.weights[cell] }
            figureTops = figures.tops
        }

        func add(_ boxes: [CGRect], weight: Float) {
            // Bigger ones matter more, but not by their whole area.
            let sizes = boxes.map { Float(sqrt($0.width * $0.height)) }
            let sum = sizes.reduce(0, +)
            for (box, size) in zip(boxes, sizes) {
                let cells = Self.cells(in: box)
                let area = cells.reduce(0) { $0 + $1.share }
                guard area > 0 else { continue }
                for (cell, share) in cells { weights[cell] += weight * size / sum * share / area }
            }
        }
        if faces.isEmpty {
            let heads = (peopleRequest.results ?? []).map(\.boundingBox).map {
                CGRect(x: $0.minX, y: $0.maxY - $0.height * 0.3, width: $0.width, height: $0.height * 0.3)
            }
            add(heads, weight: 0.6)
        } else {
            add(faces, weight: 1.2)
        }

        for cell in weights.indices { weights[cell] -= 0.004 * lettering[cell] }
        self.weights = weights
        self.figureTops = figureTops
    }

    /// Where a full-width crop should start, as a share of the cover's height.
    /// - Parameters:
    ///   - window: The crop's height as a share of the cover's height.
    ///   - clear: The part of the crop nothing covers, from its top.
    ///   - fadeEnd: Where the crop has faded away.
    ///   - trailing: The share of the width that something else covers.
    func cropTop(window: CGFloat, clear: ClosedRange<CGFloat>, fadeEnd: CGFloat, trailing: CGFloat) -> CGFloat {
        let lines = (0..<Self.rows).map { row in
            (0..<Self.columns).reduce(CGFloat(0)) { sum, column in
                let isCovered = (CGFloat(column) + 0.5) / CGFloat(Self.columns) > 1 - trailing
                return sum + CGFloat(weights[row * Self.columns + column]) * (isCovered ? 0.4 : 1)
            }
        }
        guard window > 0, window < 1 else { return 0 }
        func visibility(_ position: CGFloat) -> CGFloat {
            if position < 0 || position >= fadeEnd { return 0 }
            if position < clear.lowerBound { return 0.1 }
            if position <= clear.upperBound { return 1 }
            return (fadeEnd - position) / (fadeEnd - clear.upperBound)
        }

        func score(_ top: CGFloat) -> CGFloat {
            lines.enumerated().reduce(0) { sum, line in
                sum + line.element * visibility(((CGFloat(line.offset) + 0.5) / CGFloat(Self.rows) - top) / window)
            }
        }

        var best = (score: -CGFloat.infinity, top: CGFloat(0))
        let steps = 60
        for step in 0...steps {
            let top = (1 - window) * CGFloat(step) / CGFloat(steps)
            let score = score(top)
            // Ties stay near the top of the cover.
            if score > best.score + 0.0005 { best = (score, top) }
        }

        // A small shift that brings the top of a figure into view is worth losing a little below.
        for figureTop in figureTops {
            let top = max(0, figureTop - clear.lowerBound * window)
            if top < best.top, best.top - top <= 0.25 * window, score(top) >= 0.84 * best.score { return top }
        }
        return best.top
    }

    // MARK: - Reading Vision's results

    /// The cells a box touches, and how much of each. Vision counts from the bottom, the grid from the top.
    private static func cells(in box: CGRect) -> [(cell: Int, share: Float)] {
        let width = 1 / CGFloat(columns), height = 1 / CGFloat(rows)
        return (0..<rows * columns).compactMap { cell in
            let rect = CGRect(
                x: CGFloat(cell % columns) * width, y: 1 - CGFloat(cell / columns + 1) * height,
                width: width, height: height
            )
            let overlap = rect.intersection(box)
            guard !overlap.isNull, !overlap.isEmpty else { return nil }
            return (cell, Float(overlap.width * overlap.height / (width * height)))
        }
    }

    /// The figures cut out from their background, weighted to their upper part, where the head is.
    /// They count for less when they are only a small part of the cover.
    private static func figures(_ mask: CVPixelBuffer, eye: [Float], lettering: [Float]) -> (weights: [Float], tops: [CGFloat]) {
        var figures = [Float](repeating: 0, count: rows * columns)
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
              let base = CVPixelBufferGetBaseAddress(mask) else { return (figures, []) }
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        let stride = CVPixelBufferGetBytesPerRow(mask)
        let pixels = base.assumingMemoryBound(to: UInt8.self)

        // Each pixel holds the number of the figure it belongs to, 0 for the background.
        var parts: [UInt8: [Float]] = [:]
        var starts: [UInt8: CGFloat] = [:]
        for y in 0..<height {
            for x in 0..<width where pixels[y * stride + x] != 0 {
                parts[pixels[y * stride + x], default: figures][y * rows / height * columns + x * columns / width] += 1
                if starts[pixels[y * stride + x]] == nil { starts[pixels[y * stride + x]] = CGFloat(y) / CGFloat(height) }
            }
        }
        let covered = parts.values.reduce(0) { $0 + $1.reduce(0, +) } / Float(width * height)
        let weight = 0.7 * min(1, covered / 0.04)
        var tops: [CGFloat] = []
        for (number, var part) in parts {
            // One that runs off the top of the cover is a close-up, with no top to show.
            guard let start = starts[number], start > 0.05 else { continue }
            let cellSize = Float(width * height) / Float(rows * columns)
            let pull = part.indices.reduce(0) { $0 + eye[$1] * part[$1] / cellSize }
            if pull > 0.1 { tops.append(start) }
            for cell in part.indices { part[cell] *= 1 - 0.9 * lettering[cell] }
            let size = part.reduce(0, +)
            guard size > 0 else { continue }
            // By how much of the figure is above, so a raised sword isn't taken for the head.
            var above: Float = 0
            for row in 0..<rows {
                let cells = row * columns..<(row + 1) * columns
                let share = part[cells].reduce(0, +) / size
                let upper = max(0, 1 - (above + share / 2) / 0.9)
                for cell in cells { figures[cell] += part[cell] / size * upper * pull }
                above += share
            }
        }
        let total = figures.reduce(0, +)
        return (total > 0 ? figures.map { $0 / total * weight } : figures, tops.sorted())
    }

    private static func grid(_ buffer: CVPixelBuffer) -> [Float]? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer) / MemoryLayout<Float>.stride
        let pixels = base.assumingMemoryBound(to: Float.self)

        var grid = [Float](repeating: 0, count: rows * columns)
        for y in 0..<height {
            for x in 0..<width {
                grid[y * rows / height * columns + x * columns / width] += pixels[y * stride + x]
            }
        }

        // A figure's head is at its top, so the top of each bright column counts more than its feet.
        let peak = grid.max() ?? 0
        for column in 0..<columns {
            let bright = (0..<rows).filter { grid[$0 * columns + column] > peak * 0.25 }
            guard let first = bright.first, let last = bright.last, last > first else { continue }
            for row in first...last {
                grid[row * columns + column] *= 1.5 - Float(row - first) / Float(last - first)
            }
        }
        let total = grid.reduce(0, +)
        guard total > 0 else { return nil }
        return grid.map { $0 / total }
    }
}

/// Reads each cover once and keeps the answer next to it, so art never moves after it appears.
actor CoverFocusStore {
    static let shared = CoverFocusStore()

    private struct Saved: Codable {
        let version: Int
        let focus: CoverFocus
    }

    private nonisolated static func fileURL(for urlString: String) -> URL {
        CoverImageCache.shared.fileURL(for: urlString).deletingPathExtension().appendingPathExtension("focus")
    }

    nonisolated static func savedFocus(for urlString: String?) -> CoverFocus? {
        guard let urlString, let data = try? Data(contentsOf: fileURL(for: urlString)),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              saved.version == CoverFocus.version else { return nil }
        return saved.focus
    }

    /// Nil when the cover can't be read now. That isn't kept, so the next look tries again.
    func focus(for urlString: String, image: CGImage) -> CoverFocus? {
        if let saved = Self.savedFocus(for: urlString) { return saved }
        guard let focus = try? CoverFocus(image) else { return nil }
        if let data = try? JSONEncoder().encode(Saved(version: CoverFocus.version, focus: focus)) {
            try? data.write(to: Self.fileURL(for: urlString), options: .atomic)
        }
        return focus
    }

    /// Reads the covers already on this device, one at a time in the background.
    nonisolated func prepare(urlStrings: [String?]) {
        let urls = urlStrings.compactMap(\.self).filter { !$0.isEmpty }
        Task.detached(priority: .utility) {
            for url in urls where Self.savedFocus(for: url) == nil {
                // Past the shared image cache, which this would fill with every cover.
                guard let source = CGImageSourceCreateWithURL(CoverImageCache.shared.fileURL(for: url) as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
                // If one can't be read now, neither can the rest.
                guard await self.focus(for: url, image: image) != nil else { return }
            }
        }
    }
}
