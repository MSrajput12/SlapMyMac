import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var model: AppModel
    @State private var confirmingClear = false

    var body: some View {
        Page(title: "Diagnostics", subtitle: "Status and a privacy-safe event log.") {
            Card("Status") {
                ForEach(model.diagnosticRows, id: \.0) { row in
                    ValueRow(label: row.0, value: row.1)
                }
            }
            HStack {
                Button("Export Log…") { model.exportDiagnostics() }
                    .buttonStyle(.borderedProminent)
                Button("Retry Detection") { model.monitoring.retryNow() }
                Button("Clear Log") { confirmingClear = true }
                    .disabled(model.diagnostics.entries.isEmpty)
            }
            Card("Recent events") {
                if model.diagnostics.entries.isEmpty {
                    Text("No events recorded.").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(model.diagnostics.entries.suffix(40).reversed())) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: symbol(entry.level))
                                .foregroundStyle(color(entry.level))
                                .accessibilityLabel(entry.level.rawValue)
                            Text(entry.date.formatted(date: .omitted, time: .standard))
                                .monospacedDigit().foregroundStyle(.secondary)
                            Text(entry.message).textSelection(.enabled)
                        }
                        .font(.callout)
                    }
                }
            }
        }
        .confirmationDialog("Clear the diagnostic log?", isPresented: $confirmingClear) {
            Button("Clear Log", role: .destructive) { model.diagnostics.clear() }
        }
    }

    private func symbol(_ level: LogLevel) -> String {
        switch level {
        case .info: return "info.circle"
        case .warning: return "exclamationmark.triangle"
        case .error: return "xmark.octagon"
        }
    }

    private func color(_ level: LogLevel) -> Color {
        switch level {
        case .info: return .secondary
        case .warning: return .orange
        case .error: return .red
        }
    }
}
