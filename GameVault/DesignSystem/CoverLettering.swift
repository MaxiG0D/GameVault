import CoreGraphics
import Vision

/// Finds a cover's title and paints it out, so what is left to look at is the picture.
enum CoverLettering {
    /// The cover without its lettering, and the boxes it was in, counted from the bottom left like Vision does.
    static func erase(from image: CGImage) throws -> (image: CGImage, boxes: [CGRect]) {
        let wordRequest = VNRecognizeTextRequest()
        wordRequest.usesLanguageCorrection = false
        let shapeRequest = VNDetectTextRectanglesRequest()
        let faceRequest = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: image).perform([wordRequest, shapeRequest, faceRequest])

        // Shapes that only look like letters turn up on faces.
        let faces = (faceRequest.results ?? []).filter { $0.confidence > 0.6 }.map(\.boundingBox)
        let boxes = (wordRequest.results ?? []).filter { $0.confidence >= 0.3 }.map(\.boundingBox)
            + (shapeRequest.results ?? []).map(\.boundingBox).filter { shape in !faces.contains { $0.intersects(shape) } }

        let width = image.width, height = image.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return (image, boxes) }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)

        // Every cover has a title. With hardly any found, it must be painted.
        let found = boxes.reduce(0) { $0 + $1.width * $1.height }
        var isLettering = found < 0.02
            ? brushwork(pixels, width: width, height: height)
            : [Bool](repeating: false, count: width * height)
        let margin = CGFloat(width) * 0.012
        for box in boxes {
            let area = CGRect(
                x: box.minX * CGFloat(width), y: (1 - box.maxY) * CGFloat(height),
                width: box.width * CGFloat(width), height: box.height * CGFloat(height)
            ).insetBy(dx: -margin, dy: -margin).integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
            guard !area.isNull, !area.isEmpty else { continue }
            for y in Int(area.minY)..<Int(area.maxY) {
                for x in Int(area.minX)..<Int(area.maxX) { isLettering[y * width + x] = true }
            }
        }
        guard isLettering.contains(true) else { return (image, boxes) }
        fill(pixels, where: isLettering, width: width, height: height)
        return (context.makeImage() ?? image, boxes)
    }

    /// Painted white titles that Vision can't read. Strokes are thin, which tells them from white figures.
    private static func brushwork(_ pixels: UnsafeMutablePointer<UInt8>, width: Int, height: Int) -> [Bool] {
        var isLettering = [Bool](repeating: false, count: width * height)
        let isWhite = (0..<width * height).map { min(pixels[$0 * 4], pixels[$0 * 4 + 1], pixels[$0 * 4 + 2]) > 215 }

        // How far each white pixel is from the nearest one that isn't, in steps along the grid.
        var depth = isWhite.map { $0 ? Int32.max / 2 : 0 }
        for y in 0..<height {
            for x in 0..<width where depth[y * width + x] > 0 {
                let above = y > 0 ? depth[(y - 1) * width + x] : 0, left = x > 0 ? depth[y * width + x - 1] : 0
                depth[y * width + x] = min(above, left) + 1
            }
        }
        for y in (0..<height).reversed() {
            for x in (0..<width).reversed() where depth[y * width + x] > 0 {
                let below = y < height - 1 ? depth[(y + 1) * width + x] : 0, right = x < width - 1 ? depth[y * width + x + 1] : 0
                depth[y * width + x] = min(depth[y * width + x], min(below, right) + 1)
            }
        }

        var isSeen = [Bool](repeating: false, count: width * height)
        let reach = max(1, width / 100)
        for start in isWhite.indices where isWhite[start] && !isSeen[start] {
            var stroke = [start], next = 0
            isSeen[start] = true
            var left = width, right = 0, top = height, bottom = 0
            while next < stroke.count {
                let x = stroke[next] % width, y = stroke[next] / width
                next += 1
                (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
                for (x, y) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where x >= 0 && y >= 0 && x < width && y < height && isWhite[y * width + x] && !isSeen[y * width + x] {
                    isSeen[y * width + x] = true
                    stroke.append(y * width + x)
                }
            }
            let touchesEdge = left == 0 || top == 0 || right == width - 1 || bottom == height - 1
            let isBig = stroke.count > width * height / 100
            let deepest = stroke.reduce(0) { max($0, depth[$1]) }
            guard !touchesEdge, isBig, Int(deepest) < width * 6 / 100, stroke.count * 100 < (right - left + 1) * (bottom - top + 1) * 40 else { continue }
            for pixel in stroke {
                let x = pixel % width, y = pixel / width
                for y in max(0, y - reach)...min(height - 1, y + reach) {
                    for x in max(0, x - reach)...min(width - 1, x + reach) { isLettering[y * width + x] = true }
                }
            }
        }
        return isLettering
    }

    /// Fills the marked pixels with the average of what surrounds them, looking wider until there is enough of it.
    private static func fill(_ pixels: UnsafeMutablePointer<UInt8>, where isMarked: [Bool], width: Int, height: Int) {
        struct Level { var width: Int, height: Int, sums: [SIMD4<Float>] }
        var levels = [Level(width: width, height: height, sums: isMarked.indices.map {
            isMarked[$0] ? .zero : SIMD4(Float(pixels[$0 * 4]), Float(pixels[$0 * 4 + 1]), Float(pixels[$0 * 4 + 2]), 1)
        })]
        while let last = levels.last, max(last.width, last.height) > 1 {
            var half = Level(width: (last.width + 1) / 2, height: (last.height + 1) / 2, sums: [])
            half.sums = Array(repeating: .zero, count: half.width * half.height)
            for y in 0..<last.height {
                for x in 0..<last.width { half.sums[y / 2 * half.width + x / 2] += last.sums[y * last.width + x] }
            }
            levels.append(half)
        }
        for y in 0..<height {
            for x in 0..<width where isMarked[y * width + x] {
                for (step, level) in levels.enumerated() {
                    let sum = level.sums[(y >> step) * level.width + (x >> step)]
                    // At least a quarter of the square has to be picture.
                    guard sum.w > 0, sum.w >= Float(1 << (2 * step)) / 4 || step == levels.count - 1 else { continue }
                    for channel in 0..<3 { pixels[(y * width + x) * 4 + channel] = UInt8(sum[channel] / sum.w) }
                    break
                }
            }
        }
    }
}
