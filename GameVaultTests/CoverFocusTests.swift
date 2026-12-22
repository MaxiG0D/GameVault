import CoreGraphics
import Foundation
import Testing
@testable import GameVault

struct CoverFocusTests {
    /// A cover's reading with everything of interest in one row, out of 36.
    private func focus(row: Int, figureTops: [Double] = []) throws -> CoverFocus {
        var weights = [Float](repeating: 0, count: 12 * 36)
        for column in 0..<12 { weights[row * 12 + column] = 1 / 12 }
        let data = try JSONSerialization.data(withJSONObject: ["weights": weights, "figureTops": figureTops])
        return try JSONDecoder().decode(CoverFocus.self, from: data)
    }

    private func top(_ focus: CoverFocus, window: CGFloat = 0.4) -> CGFloat {
        focus.cropTop(window: window, clear: 0.25...0.62, fadeEnd: 0.92, trailing: 0.14)
    }

    @Test(arguments: [0, 10, 18, 28]) func cropStaysOnTheCover(row: Int) throws {
        let top = top(try focus(row: row))
        #expect(top >= 0 && top <= 0.6)
    }

    @Test(arguments: [10, 18, 22]) func subjectLandsInTheClearPart(row: Int) throws {
        let position = ((CGFloat(row) + 0.5) / 36 - top(try focus(row: row))) / 0.4
        #expect(position >= 0.25 && position <= 0.62)
    }

    @Test func subjectAtTheTopKeepsTheTop() throws {
        #expect(top(try focus(row: 2)) == 0)
    }

    @Test func figureTopComesOutFromUnderTheBar() throws {
        // The weight alone would put the figure's top, at 0.45, under the bar.
        let focus = try focus(row: 20, figureTops: [0.45])
        #expect((0.45 - top(focus)) / 0.4 >= 0.249)
    }

    @Test func farAwayFigureTopIsLeftAlone() throws {
        #expect(top(try focus(row: 28, figureTops: [0.1])) == top(try focus(row: 28)))
    }

    @Test func wholeCoverIsNotMoved() throws {
        #expect(top(try focus(row: 30), window: 1) == 0)
    }
}
