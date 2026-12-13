import SwiftUI
import ImportCore

struct MainWindow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            Divider().overlay(Ocean.rule)
            if let ledger = model.unfinishedLedger, showsGrid, !model.importing, model.report == nil {
                ResumeBanner(ledger: ledger).padding(.horizontal, 16).padding(.top, 10)
            }
            ZStack {
                Ocean.surface
                content
            }
            if showsGrid {
                Divider().overlay(Ocean.rule)
                ImportTray()
            }
        }
        .background(Ocean.surface)
        .foregroundStyle(Ocean.ink)
        .font(Type.ui(13))
        .onChange(of: model.session.files.count) { model.filesChanged() }
    }

    private var showsGrid: Bool { !model.library.items.isEmpty }

    @ViewBuilder private var content: some View {
        if let report = model.report, !model.importing {
            FinishedScreen(report: report)
        } else if model.importing {
            ImportingScreen()
        } else if showsGrid {
            TileGrid()
        } else {
            StateScreen(state: model.session.state)
        }
    }
}

struct TopBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var library = model.library
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                Text(model.session.deviceName ?? "No iPhone").font(Type.ui(13, .medium))
                Text(statusText).foregroundStyle(Ocean.accentDeep).font(Type.ui(12))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Picker("Show", selection: $library.filter) {
                Text("All").tag(Filter.all)
                Text("Photos").tag(Filter.photos)
                Text("Videos").tag(Filter.videos)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
            Text(countText)
                .font(Type.ui(12).monospacedDigit())
                .foregroundStyle(Ocean.muted)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Ocean.surface)
    }

    private var statusText: String {
        switch model.session.state {
        case .noPhone: ""
        case .connecting: "Connecting"
        case .locked: "Locked"
        case .listing: "Loading"
        case .ready: "Connected"
        case .reconnecting: "Reconnecting"
        }
    }

    private var countText: String {
        let n = model.library.shownCount
        switch model.library.filter {
        case .all: return "\(n.formatted()) items"
        case .photos: return "\(n.formatted()) photos"
        case .videos: return "\(n.formatted()) videos"
        }
    }
}
