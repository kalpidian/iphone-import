import Foundation
import Testing
@testable import ImportCore

@Test func photoWithMovSidecarBecomesOneLivePhotoItem() {
    let items = pairLivePhotos([jpg("IMG_4412", sidecars: [mov("IMG_4412", seconds: 2.9), aae("IMG_4412")])])
    #expect(items.count == 1)
    #expect(items[0].kind == .photo)
    #expect(items[0].liveClip?.name == "IMG_4412.MOV")
}

@Test func allSidecarsTravelWithTheirPhoto() {
    let items = pairLivePhotos([jpg("IMG_4412", sidecars: [mov("IMG_4412", seconds: 2.9), aae("IMG_4412")])])
    #expect(items[0].files.map(\.name) == ["IMG_4412.JPG", "IMG_4412.MOV", "IMG_4412.AAE"])
}

@Test func twoFilesWithTheSameNameAreTwoItems() {
    let items = pairLivePhotos([heic("IMG_0001", size: 10, id: "a"), heic("IMG_0001", size: 20, id: "b")])
    #expect(Set(items.map(\.id)) == ["a", "b"])
}

@Test func photoAndShortClipWithSameBaseNameBecomeOneItem() {
    let items = pairLivePhotos([heic("IMG_0412"), mov("IMG_0412", seconds: 2.9)])
    #expect(items.count == 1)
    #expect(items[0].kind == .photo)
    #expect(items[0].liveClip?.name == "IMG_0412.MOV")
}

@Test func longVideoWithSameBaseNameStaysAVideo() {
    let items = pairLivePhotos([heic("IMG_0500"), mov("IMG_0500", seconds: 12)])
    #expect(items.count == 2)
    #expect(items.filter { $0.kind == .video }.count == 1)
}

@Test func standaloneVideoIsAVideo() {
    #expect(pairLivePhotos([mov("IMG_0600", seconds: 30)])[0].kind == .video)
}

@Test func totalBytesIncludesTheClip() {
    let items = pairLivePhotos([heic("IMG_0412", size: 2_000_000, sidecars: [mov("IMG_0412", seconds: 2.9, size: 3_000_000)])])
    #expect(items[0].totalBytes == 5_000_000)
}

@Test func itemsAreNewestFirst() {
    let older = jpg("IMG_1", created: day0)
    let newer = jpg("IMG_2", created: day0.addingTimeInterval(60))
    #expect(pairLivePhotos([older, newer]).map(\.id) == ["IMG_2.JPG", "IMG_1.JPG"])
}
