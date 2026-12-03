import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlaybackEngine

    @State private var query = ""
    @State private var format: String?
    @State private var sort = LibrarySortOrder.newest
    @State private var focusedID: UUID?
    @State private var renaming: AudioItem?
    @State private var newTitle = ""
    @State private var deleting: AudioItem?
    @State private var switching: AudioItem?
    @State private var isDropTarget = false

    private var visibleItems: [AudioItem] {
        LibraryFilter.apply(model.library.items, query: query, format: format, sort: sort)
    }

    private var focusedItem: AudioItem? {
        (player.playingID ?? focusedID).flatMap { model.library.item($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if let error = model.libraryError {
                ContentUnavailableView {
                    Label("Library Unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { model.loadLibrary() }
                }
            } else if model.library.items.isEmpty {
                ContentUnavailableView {
                    Label("No Audio Yet", systemImage: "waveform.badge.plus")
                } description: {
                    Text("Drag audio files or folders here, or use the import buttons.")
                } actions: {
                    Button("Import Audio…") { model.chooseFiles() }
                    Button("Import Folder…") { model.chooseFolder() }
                }
            } else {
                if model.library.activeItem == nil {
                    Label("Select one voice to play when you tap your Mac.", systemImage: "hand.point.down")
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 20).padding(.vertical, 8)
                }
                list
                if let item = focusedItem { preview(item) }
                Divider()
                Label("Drop audio files or folders anywhere in this window area to import them",
                      systemImage: "arrow.down.doc")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: isDropTarget)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTarget) { model.handleDrop($0) }
        .alert("Rename Voice", isPresented: presented($renaming), presenting: renaming) { item in
            TextField("Title", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { model.rename(item, to: newTitle) }
                .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
        } message: { _ in
            Text("Only the title shown in Slap My Mac changes.")
        }
        .confirmationDialog("Delete this voice?", isPresented: presented($deleting), presenting: deleting) { item in
            Button("Delete “\(item.title)”", role: .destructive) { model.delete(item) }
        } message: { item in
            Text(item.id == model.library.activeID
                 ? "This is the active voice. You will need to select another. Your original file is not touched."
                 : "Slap My Mac's copy is removed. Your original file is not touched.")
        }
        .confirmationDialog("Switch active voice?", isPresented: presented($switching), presenting: switching) { item in
            Button("Use “\(item.title)”") { model.select(item) }
        } message: { item in
            Text("“\(item.title)” will replace “\(model.library.activeItem?.title ?? "")”.")
        }
    }

    private func presented(_ value: Binding<AudioItem?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil },
                set: { if !$0 { value.wrappedValue = nil } })
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Audio Library").font(.largeTitle.bold())
                Spacer()
                if model.pendingImports > 0 {
                    ProgressView().controlSize(.small)
                    Text("Importing…").foregroundStyle(.secondary)
                }
                Button("Import Audio…") { model.chooseFiles() }
                Button("Import Folder…") { model.chooseFolder() }
            }
            HStack {
                TextField("Search titles", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("Format", selection: $format) {
                    Text("All formats").tag(String?.none)
                    ForEach(Array(Set(model.library.items.map(\.format))).sorted(), id: \.self) {
                        Text($0).tag(String?.some($0))
                    }
                }
                .frame(width: 170)
                Picker("Sort", selection: $sort) {
                    ForEach(LibrarySortOrder.allCases) { Text($0.label).tag($0) }
                }
                .frame(width: 170)
            }
        }
        .padding(20)
    }

    @ViewBuilder private var list: some View {
        let items = visibleItems
        if items.isEmpty {
            ContentUnavailableView {
                Label("No Matches", systemImage: "magnifyingglass")
            } description: {
                Text("Try another search or format.")
            } actions: {
                Button("Clear Filters") { query = ""; format = nil }
            }
        } else {
            List(items, selection: $focusedID) { item in
                row(item).tag(item.id)
            }
            .listStyle(.inset)
        }
    }

    private func row(_ item: AudioItem) -> some View {
        let isActive = item.id == model.library.activeID
        return HStack(spacing: 12) {
            Button {
                if isActive { return }
                if model.library.activeItem == nil {
                    model.select(item)
                } else {
                    switching = item
                }
            } label: {
                Image(systemName: isActive ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
            }
            .help(isActive ? "Active voice" : "Use as active voice")
            .accessibilityLabel(isActive ? "\(item.title) is the active voice" : "Use \(item.title)")

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                Text("\(item.format) · \(item.formattedDuration) · \(ByteCountFormatter.string(fromByteCount: item.byteSize, countStyle: .file))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if isActive {
                Text("Active").font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.18), in: Capsule())
            }
            Button {
                focusedID = item.id
                model.togglePreview(item)
            } label: {
                Image(systemName: player.playingID == item.id ? "stop.fill" : "play.fill").frame(width: 18)
            }
            .help(player.playingID == item.id ? "Stop preview" : "Preview")
            .accessibilityLabel(player.playingID == item.id ? "Stop preview" : "Preview \(item.title)")
            Button {
                newTitle = item.title
                renaming = item
            } label: {
                Image(systemName: "pencil")
            }
            .help("Rename")
            .accessibilityLabel("Rename \(item.title)")
            Button {
                deleting = item
            } label: {
                Image(systemName: "trash")
            }
            .help("Delete")
            .accessibilityLabel("Delete \(item.title)")
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }

    private func preview(_ item: AudioItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.title).font(.headline).lineLimit(1)
            if let bars = model.waveforms[item.id] {
                WaveformView(bars: bars, progress: player.playingID == item.id ? player.progress : 0)
                    .frame(height: 48)
            } else if model.failedWaveforms.contains(item.id) {
                ProgressView(value: player.playingID == item.id ? player.progress : 0)
                Text("No waveform for this format").font(.caption).foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small).frame(height: 48)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: item.id) { model.loadWaveform(item) }
    }
}
