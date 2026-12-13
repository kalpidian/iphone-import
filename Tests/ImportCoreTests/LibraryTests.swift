import Foundation
import Testing
@testable import ImportCore

private let hour: TimeInterval = 3600
private let cal = Calendar.current
private let today = cal.startOfDay(for: day0).addingTimeInterval(12 * hour)
private let yesterday = today.addingTimeInterval(-24 * hour)

private func sample() -> [DeviceItem] {
    pairLivePhotos([
        jpg("IMG_1", created: today),
        jpg("IMG_2", created: today.addingTimeInterval(60), sidecars: [mov("IMG_2", seconds: 2.5)]),
        mov("IMG_3", seconds: 30, created: today.addingTimeInterval(120)),
        jpg("IMG_4", created: yesterday),
        mov("IMG_5", seconds: 10, created: yesterday.addingTimeInterval(60)),
    ])
}

@Test func photosFilterHidesVideos() {
    let lib = Library(items: sample()); lib.filter = .photos
    #expect(lib.groups.flatMap(\.items).allSatisfy { $0.kind == .photo })
    #expect(lib.shownCount == 3)
}

@Test func videosFilterShowsNoLiveClips() {
    let lib = Library(items: sample()); lib.filter = .videos
    #expect(lib.groups.flatMap(\.items).map(\.id).sorted() == ["IMG_3.MOV", "IMG_5.MOV"])
}

@Test func groupsAreByCalendarDayNewestFirst() {
    let lib = Library(items: sample())
    #expect(lib.groups.map(\.id) == [cal.startOfDay(for: today), cal.startOfDay(for: yesterday)])
    #expect(lib.groups[0].items.count == 3)
}

@Test func selectDayTogglesOnlyShownItemsOfThatDay() {
    let lib = Library(items: sample()); lib.filter = .photos
    lib.selectDay(cal.startOfDay(for: today))
    #expect(lib.selected == ["IMG_1.JPG", "IMG_2.JPG"])
    lib.selectDay(cal.startOfDay(for: today))
    #expect(lib.selected.isEmpty)
}

@Test func selectAllShownSelectsOnlyFilteredItems() {
    let lib = Library(items: sample()); lib.filter = .videos
    lib.selectAllShown()
    #expect(lib.selected == ["IMG_3.MOV", "IMG_5.MOV"])
}

@Test func selectionSurvivesFilterChange() {
    let lib = Library(items: sample())
    lib.toggle("IMG_3.MOV")
    lib.filter = .photos
    #expect(lib.selectedItems.count == 1)
    #expect(lib.selectedItems[0].id == "IMG_3.MOV")
}

@Test func replaceItemsDropsSelectionForRemovedItems() {
    let lib = Library(items: sample())
    lib.toggle("IMG_1.JPG"); lib.toggle("IMG_4.JPG")
    lib.replaceItems(sample().filter { $0.id != "IMG_4.JPG" })
    #expect(lib.selected == ["IMG_1.JPG"])
}
