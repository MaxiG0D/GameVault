import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import GameVault

@MainActor
struct TrailerTests {
    private func temporaryFile() -> URL {
        URL.temporaryDirectory.appending(path: "Trailers-\(UUID().uuidString).json")
    }

    @Test func rankingKeepsOnlyTrailersBestFirst() {
        let ranked = GameTrailer.ranked([
            GameTrailer(id: "diary", name: "Dev Diary"),
            GameTrailer(id: "accolades", name: "Accolades Trailer"),
            GameTrailer(id: "gameplay", name: "Gameplay Trailer"),
            GameTrailer(id: "plain", name: "Trailer"),
            GameTrailer(id: "announce", name: "Announcement Trailer"),
            GameTrailer(id: "launch", name: "Launch Trailer"),
            GameTrailer(id: "launch", name: "Launch Trailer"),
            GameTrailer(id: "x');alert(1)", name: "Trailer")
        ])
        #expect(ranked.map(\.id) == ["launch", "announce", "plain", "gameplay", "accolades"])
    }

    @Test func videosDecodeWithMissingFields() throws {
        let json = #"[{"id":7,"videos":[{"id":1,"name":"Trailer","video_id":"abc"},{"id":2,"name":"Trailer"}]},{"id":8}]"#
        let games = try JSONDecoder().decode([IGDBVideosDTO].self, from: Data(json.utf8))
        #expect(games[0].trailers == [GameTrailer(id: "abc", name: "Trailer")])
        #expect(games[1].trailers.isEmpty)
    }

    @Test func storeRemembersTrailersAndBlockedVideos() async {
        let file = temporaryFile()
        let first = GameTrailer(id: "one", name: "Launch Trailer")
        let second = GameTrailer(id: "two", name: "Trailer")
        let store = TrailerStore(fileURL: file, fetch: { _ in [5: GameMedia(trailers: [first, second])] })
        await store.refresh([5])
        store.markBlocked(first)

        let reopened = TrailerStore(fileURL: file, fetch: { _ in throw URLError(.notConnectedToInternet) })
        #expect(reopened.trailers(for: 5) == [second])
        await reopened.refresh([5, 6])
        #expect(reopened.trailers(for: 5) == [second])
        #expect(reopened.trailers(for: nil).isEmpty)
        try? FileManager.default.removeItem(at: file)
    }

    @Test func storeKnowsGamesThatHaveNothing() async {
        let file = temporaryFile()
        let store = TrailerStore(fileURL: file, fetch: { _ in [:] })
        #expect(!store.knows(5))
        await store.refresh([5])
        #expect(store.knows(5))
        #expect(store.media(for: 5).isEmpty)
        try? FileManager.default.removeItem(at: file)
    }

    @Test func picturesThatDidNotLoadLeaveNoGap() {
        let trailer = GameTrailer(id: "one", name: "Trailer")
        var media = DetailMedia(trailers: [trailer], screenshots: ["a", "b"])
        media.keep { $0 != .trailer(trailer) }
        #expect(media.items == [.screenshot("a"), .screenshot("b")])
        media.keep { _ in false }
        #expect(media.items.isEmpty)
    }

    @Test func screenshotFitsItsScreen() {
        let shot = CGSize(width: 1920, height: 1080)
        #expect(ScreenshotViewer.fit(shot, in: CGSize(width: 480, height: 800)) == CGRect(x: 0, y: 265, width: 480, height: 270))
        #expect(ScreenshotViewer.fit(shot, in: CGSize(width: 1600, height: 450)) == CGRect(x: 400, y: 0, width: 800, height: 450))
    }

    @Test func storeAsksAgainOnlyAfterADay() async {
        let file = temporaryFile()
        let clock = TestClock()
        let calls = TestCalls()
        let store = TrailerStore(fileURL: file, fetch: { ids in calls.add(ids); return [:] }, now: { clock.date })
        await store.refresh([5])
        await store.refresh([5])
        #expect(calls.all == [[5]])
        clock.date += 25 * 3600
        await store.refresh([5])
        #expect(calls.all == [[5], [5]])
        try? FileManager.default.removeItem(at: file)
    }

    @Test func titlesKeepOnlyWhatSetsATrailerApart() {
        let cases: [(title: String, game: String, igdb: String, short: String)] = [
            ("Fable - Official Announce Trailer", "Fable", "Announcement Trailer", "Announcement"),
            ("Tomb Raider: Legacy of Atlantis – Story Trailer – Nintendo Switch 2", "Tomb Raider: Legacy of Atlantis", "Trailer", "Story"),
            ("FINAL FANTASY VII REVELATION | The Planet’s Crisis Trailer", "Final Fantasy VII Revelation", "Trailer", "The Planet's Crisis"),
            ("Phantom Blade Zero – State of Play Gameplay Deep Dive | PS5 Games", "Phantom Blade Zero", "Trailer", "Gameplay Deep Dive"),
            ("Grand Theft Auto VI Trailer 2", "Grand Theft Auto VI", "Release Date Trailer", "Trailer 2"),
            ("Pragmata World Premiere Trailer from The Game Awards 2025", "Pragmata", "Announcement Trailer", "World Premiere"),
            ("Hades II - Xbox & PlayStation Trailer", "Hades II", "Trailer", "Trailer"),
            ("Cairn（ケルン） [Indie World 2026.10.28]", "Cairn", "Trailer", "Trailer"),
            ("Something Else Entirely", "", "Launch Trailer", "Something Else Entirely")
        ]
        for item in cases {
            #expect(TrailerTitle.short(youTubeTitle: item.title, game: item.game, igdbName: item.igdb) == item.short)
        }
        #expect(TrailerTitle.short(igdbName: "Release Date Trailer") == "Release Date")
        #expect(TrailerTitle.short(igdbName: "Trailer") == "Trailer")
    }

    @Test func storeRemembersTitlesAndReadsFilesWithoutThem() async throws {
        let file = temporaryFile()
        let trailer = GameTrailer(id: "one", name: "Trailer")
        let old = #"{"games":{"5":{"trailers":[{"id":"one","name":"Trailer"}],"fetchedAt":0}},"blocked":["two"]}"#
        try Data(old.utf8).write(to: file)
        let store = TrailerStore(fileURL: file, fetchTitle: { _ in "Fable - Story Trailer" })
        #expect(store.trailers(for: 5) == [trailer])
        #expect(store.title(for: trailer) == "Trailer")
        await store.refreshTitles([trailer], game: "Fable")

        let reopened = TrailerStore(fileURL: file, fetchTitle: { _ in throw URLError(.notConnectedToInternet) })
        await reopened.refreshTitles([trailer], game: "Fable")
        #expect(reopened.title(for: trailer) == "Story")
        try? FileManager.default.removeItem(at: file)
    }

    @Test func layoutFitsEveryScreen() {
        // Closed Duo upright and sideways, open Duo, iPad both ways, small and large Mac windows.
        let sizes: [CGSize] = [
            CGSize(width: 382, height: 640), CGSize(width: 590, height: 420), CGSize(width: 866, height: 640),
            CGSize(width: 834, height: 1100), CGSize(width: 1210, height: 760), CGSize(width: 1040, height: 628),
            CGSize(width: 1600, height: 980), CGSize(width: 440, height: 300)
        ]
        for size in sizes {
            for (count, titleHeight) in [(1, 0), (7, 0), (1, 26), (7, 26)] as [(Int, CGFloat)] {
                let layout = TrailerLayout(size: size, count: count, titleHeight: titleHeight)
                #expect(layout.videoWidth <= size.width + 0.5)
                #expect(layout.videoHeight <= size.height + 0.5)
                // YouTube's minimum player size.
                #expect(layout.videoWidth >= 200 && layout.videoHeight >= 130)
                switch layout.others {
                case .none: #expect(count == 1)
                case .row(let height): #expect(layout.videoHeight + height + 2 * TrailerLayout.gap <= size.height + 0.5)
                case .column(let width): #expect(layout.videoWidth + width + 2 * TrailerLayout.gap <= size.width + 0.5)
                case .grid: #expect(layout.videoHeight < size.height * 0.7)
                }
            }
        }
    }
}

private final class TestClock {
    var date = Date(timeIntervalSince1970: 1_760_000_000)
}

private final class TestCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [[Int]] = []
    var all: [[Int]] { lock.withLock { calls } }
    func add(_ ids: [Int]) { lock.withLock { calls.append(ids) } }
}

struct DetailMediaTests {
    @Test func trailerLeadsAndScreenshotsFillTheSmallPlaces() {
        let one = GameTrailer(id: "one", name: "Launch Trailer")
        let two = GameTrailer(id: "two", name: "Trailer")

        let both = DetailMedia(trailers: [one, two], screenshots: ["a", "b", "c"])
        #expect(both.large == .trailer(one))
        #expect(both.small == [.screenshot("a"), .screenshot("b")])

        let noShots = DetailMedia(trailers: [one, two], screenshots: [])
        #expect(noShots.small == [.trailer(two)])

        let noTrailer = DetailMedia(trailers: [], screenshots: ["a", "b"])
        #expect(noTrailer.large == .screenshot("a"))
        #expect(noTrailer.small == [.screenshot("b")])

        #expect(DetailMedia(trailers: [], screenshots: []).large == nil)
    }
}

@MainActor
@Suite struct ScreenshotFlightTests {
    /// IGDB crops these sizes, so the picture would jump when the full screen version takes over.
    @Test func tilesNeverUseACroppedScreenshot() {
        for url in DetailMedia.urls(for: .screenshot("abc")) {
            #expect(["/t_720p/", "/t_1080p/", "/t_original/"].contains { url.contains($0) }, "\(url)")
        }
    }

    @Test func onlyTheVisiblePartOfATileFlies() {
        func cut(_ visible: CGRect) -> EdgeInsets {
            OpenScreenshots(ids: ["a"], start: "a", image: nil, frame: CGRect(x: 50, y: 700, width: 350, height: 160), visible: visible).cut
        }
        #expect(cut(CGRect(x: 50, y: 700, width: 350, height: 160)) == EdgeInsets())
        #expect(cut(CGRect(x: 50, y: 700, width: 350, height: 145)) == EdgeInsets(top: 0, leading: 0, bottom: 15, trailing: 0))
        #expect(cut(CGRect(x: 60, y: 720, width: 340, height: 140)) == EdgeInsets(top: 20, leading: 10, bottom: 0, trailing: 0))
        #expect(cut(.null) == EdgeInsets())
    }

    @Test func fullScreenPictureKeepsItsShape() {
        let fitted = ScreenshotViewer.fit(CGSize(width: 1920, height: 1040), in: CGSize(width: 900, height: 1300))
        #expect(abs(fitted.width / fitted.height - 1920.0 / 1040) < 0.001)
        #expect(fitted.width == 900)
    }
}
