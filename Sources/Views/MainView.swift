import SwiftUI

struct MainView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                PlaybackBar(model: model, player: model.player)
            }
        }
        .frame(minWidth: 780, minHeight: 540)
        .alert(item: $model.alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message),
                  dismissButton: .default(Text("OK")))
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: Binding<AppSection?>(
                get: { model.section },
                set: { if let value = $0 { model.section = value } })
            ) {
                ForEach(AppSection.allCases) { section in
                    Label(section.title, systemImage: section.symbol).tag(section)
                }
            }
            .listStyle(.sidebar)
            HStack(spacing: 8) {
                StatusDot(status: model.monitoring.status)
                Text(model.statusTitle).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
        }
        .frame(width: 200)
    }

    @ViewBuilder private var detail: some View {
        switch model.section {
        case .dashboard: DashboardView(model: model)
        case .library: LibraryView(model: model, player: model.player)
        case .detection: DetectionView(model: model)
        case .settings: SettingsView(model: model)
        case .diagnostics: DiagnosticsView(model: model)
        case .about: AboutView()
        }
    }
}
