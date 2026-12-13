import Foundation
import Observation

public enum Filter: Sendable { case all, photos, videos }

public struct DayGroup: Identifiable {
    public let id: Date
    public let items: [DeviceItem]
}

/// What the grid shows and what the user selected. Selection is kept across filter changes.
@Observable public final class Library {
    public private(set) var items: [DeviceItem]
    public var filter: Filter = .all
    public private(set) var selected: Set<String> = []

    public init(items: [DeviceItem] = []) { self.items = items }

    private var shown: [DeviceItem] {
        switch filter {
        case .all: items
        case .photos: items.filter { $0.kind == .photo }
        case .videos: items.filter { $0.kind == .video }
        }
    }

    public var groups: [DayGroup] {
        let byDay = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.primary.created) }
        return byDay.keys.sorted(by: >).map { day in
            DayGroup(id: day, items: byDay[day]!.sorted { $0.primary.created > $1.primary.created })
        }
    }

    public var shownCount: Int { shown.count }

    public var selectedItems: [DeviceItem] { items.filter { selected.contains($0.id) } }

    public func replaceItems(_ newItems: [DeviceItem]) {
        items = newItems
        selected.formIntersection(newItems.map(\.id))
    }

    public func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    public func selectDay(_ day: Date) {
        let ids = Set(groups.first { $0.id == day }?.items.map(\.id) ?? [])
        if ids.isSubset(of: selected) { selected.subtract(ids) } else { selected.formUnion(ids) }
    }

    public func selectAllShown() { selected.formUnion(shown.map(\.id)) }

    public func clearSelection() { selected.removeAll() }
}
