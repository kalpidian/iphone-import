import Foundation
import Testing
@testable import ImportCore

@Test func demoPhoneHasPhotosVideosAndALivePhotoOverSeveralDays() async {
    let demo = DemoSource(now: day0)
    let items = pairLivePhotos(await demo.list() ?? [])
    #expect(items.count == 48)
    #expect(items.filter { $0.kind == .video }.count == 6)
    #expect(items.contains { $0.liveClip != nil })
    #expect(Set(items.map { Calendar.current.startOfDay(for: $0.primary.created) }).count == 4)
}

@Test func demoThumbnailIsAnImage() async {
    let demo = DemoSource(now: day0)
    let first = (await demo.list() ?? [])[0]
    let img = await demo.thumbnail(for: first.id)
    #expect(img != nil)
    #expect(img?.width == 240)
}
