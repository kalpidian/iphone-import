import SwiftUI
import ImportCore

struct TileGrid: View {
    @Environment(AppModel.self) private var model
    private let columns = [GridItem(.adaptive(minimum: 120, maximum: 180), spacing: 8)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 8, pinnedViews: [.sectionHeaders]) {
                ForEach(model.library.groups) { group in
                    Section {
                        ForEach(group.items) { item in Tile(item: item) }
                    } header: {
                        DayHeader(group: group)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
        }
    }
}

struct DayHeader: View {
    @Environment(AppModel.self) private var model
    let group: DayGroup

    var body: some View {
        let allSelected = group.items.allSatisfy { model.library.selected.contains($0.id) }
        HStack {
            Text(group.id.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                .font(Type.ui(15, .bold))
            Spacer()
            Button(allSelected ? "Clear day" : "Select day") { model.library.selectDay(group.id) }
                .buttonStyle(.plain)
                .foregroundStyle(Ocean.accentDeep)
                .font(Type.ui(13, .medium))
        }
        .padding(.top, 14).padding(.bottom, 8)
        .background(Ocean.surface)
    }
}

struct Tile: View {
    @Environment(AppModel.self) private var model
    let item: DeviceItem
    @State private var image: CGImage?

    var body: some View {
        let selected = model.library.selected.contains(item.id)
        Button { model.library.toggle(item.id) } label: {
            ZStack(alignment: .bottomTrailing) {
                Rectangle()
                    .fill(Ocean.tiles[abs(item.id.hashValue) % Ocean.tiles.count])
                    .overlay {
                        if let image {
                            Image(decorative: image, scale: 1).resizable().scaledToFill()
                        }
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topLeading) {
                        if item.kind == .video {
                            Text("Video").font(Type.ui(11, .medium))
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill(Ocean.surface))
                                .padding(6)
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(Ocean.accent, lineWidth: selected ? 3 : 0)
                    }
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Ocean.accentInk, Ocean.accent)
                        .padding(6)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.kind == .video ? "Video" : "Photo") \(item.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: item.id) { image = await model.source.thumbnail(for: item.id) }
    }
}
