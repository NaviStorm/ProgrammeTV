import Foundation
import Testing
import UIKit
@testable import ProgrammeTV

private actor Counter {
    private(set) var calls: [String] = []
    func add(_ call: String) { calls.append(call) }
}

@MainActor
struct StoreTests {
    private let now = ParisTime.parse("2026-12-29T22:00:00+01:00")!

    @Test func keepsSchedulesReady() async throws {
        let counter = Counter()
        let store = ScheduleStore { slug, refresh in
            await counter.add("\(slug) \(refresh)")
            return ChannelSchedule(broadcasts: [Broadcast(title: slug, start: .distantPast)], upcomingEvenings: [])
        }
        #expect(store.known("tf1", now: now) == nil)
        async let first = store.schedule("tf1", now: now)
        async let second = store.schedule("tf1", now: now)
        #expect(try await first == second)
        _ = try await store.schedule("tf1", now: now.addingTimeInterval(60))
        #expect(await counter.calls == ["tf1 false"])
        #expect(store.known("tf1", now: now.addingTimeInterval(3600)) != nil)
        #expect(store.known("tf1", now: now.addingTimeInterval(3 * 3600)) == nil)

        store.invalidate(refresh: true)
        #expect(store.known("tf1", now: now) != nil)
        _ = try await store.schedule("tf1", now: now)
        #expect(await counter.calls == ["tf1 false", "tf1 true"])
    }

    @Test func keepsImagesReadyAndSkipsDeadLinks() async throws {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 900, height: 600)) }
        let counter = Counter()
        let store = ImageStore { url in
            await counter.add(url.lastPathComponent)
            if url.lastPathComponent == "coupure.jpg" { throw URLError(.notConnectedToInternet) }
            return url.lastPathComponent == "bonne.jpg" ? picture : Data()
        }
        func url(_ name: String) -> URL { URL(string: "https://images.test/\(name)")! }
        let request = ImageRequest(imageURL: url("morte.jpg"), title: "Rox", complement: XMLTVEntry(start: now, title: "Rox", imageURL: url("bonne.jpg")))
        #expect(store.cached(request, size: .thumbnail) == nil)
        let image = try #require(await store.image(for: request, size: .thumbnail))
        #expect(max(image.size.width, image.size.height) == 480)
        #expect(store.cached(request, size: .thumbnail) === image)
        _ = await store.image(for: request, size: .thumbnail)
        #expect(await counter.calls == ["morte.jpg", "bonne.jpg"])

        let lost = ImageRequest(imageURL: url("coupure.jpg"), title: "Coupure")
        #expect(await store.image(for: lost, size: .thumbnail) == nil && !store.isMissing(lost))
        let none = ImageRequest(imageURL: url("morte.jpg"), title: "Rien")
        #expect(await store.image(for: none, size: .thumbnail) == nil && store.isMissing(none))
    }
}
