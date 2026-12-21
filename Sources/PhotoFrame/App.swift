import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct PhotoFrameApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        WindowGroup("Photo Frame") {
            ContentView()
                .frame(minWidth: 640, minHeight: 460)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// MARK: - Model

struct Photo: Identifiable {
    enum Status: Equatable { case pending, working, done, failed(String) }

    let id = UUID()
    let url: URL
    var thumbnail: CGImage?
    var status: Status = .pending
}

@MainActor
final class Store: ObservableObject {
    @Published var photos: [Photo] = []
    @Published var format: OutputFormat = .original
    /// Border on each side, in percent of the photo's long edge. Remembered between launches.
    @Published var paddingPercent: Double =
        UserDefaults.standard.object(forKey: "paddingPercent") as? Double ?? Framer.defaultPaddingRatio * 100 {
        didSet { UserDefaults.standard.set(paddingPercent, forKey: "paddingPercent") }
    }
    var paddingRatio: CGFloat { paddingPercent / 100 }
    @Published var isExporting = false
    @Published var progress = 0.0
    @Published var lastOutputDir: URL?

    func add(_ urls: [URL]) {
        var known = Set(photos.map(\.url))
        for url in expand(urls) where !known.contains(url) {
            known.insert(url)
            let photo = Photo(url: url)
            photos.append(photo)
            let id = photo.id
            Task.detached(priority: .utility) {
                let thumb = Framer.thumbnail(url)
                await MainActor.run { self.update(id) { $0.thumbnail = thumb } }
            }
        }
    }

    func remove(_ id: Photo.ID) { photos.removeAll { $0.id == id } }

    func clear() {
        photos.removeAll()
        lastOutputDir = nil
    }

    func export(to dir: URL) async {
        isExporting = true
        progress = 0
        let jobs = photos.map { ($0.id, $0.url) }
        let fmt = format
        let ratio = paddingRatio
        for (i, (id, url)) in jobs.enumerated() {
            update(id) { $0.status = .working }
            let result = await Task.detached(priority: .userInitiated) {
                Result { try autoreleasepool { try Framer.frame(url, into: dir, format: fmt, paddingRatio: ratio) } }
            }.value
            switch result {
            case .success: update(id) { $0.status = .done }
            case .failure(let err): update(id) { $0.status = .failed(err.localizedDescription) }
            }
            progress = Double(i + 1) / Double(jobs.count)
        }
        isExporting = false
        lastOutputDir = dir
    }

    private func update(_ id: Photo.ID, _ change: (inout Photo) -> Void) {
        if let i = photos.firstIndex(where: { $0.id == id }) { change(&photos[i]) }
    }

    /// Files pass through if they are images; folders contribute their image files (not recursive).
    private func expand(_ urls: [URL]) -> [URL] {
        urls.flatMap { url -> [URL] in
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            if isDir.boolValue {
                let items = (try? FileManager.default.contentsOfDirectory(
                    at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                return items.filter(Framer.isImage).sorted { $0.lastPathComponent < $1.lastPathComponent }
            }
            return Framer.isImage(url) ? [url] : []
        }
    }
}

// MARK: - Views

struct ContentView: View {
    @StateObject private var store = Store()
    @State private var dropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 16)]

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                if store.photos.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(store.photos) { photo in
                                PhotoCell(photo: photo, paddingRatio: store.paddingRatio)
                                    .contextMenu {
                                        Button("Show in Finder") {
                                            NSWorkspace.shared.activateFileViewerSelecting([photo.url])
                                        }
                                        Button("Remove") { store.remove(photo.id) }
                                            .disabled(store.isExporting)
                                    }
                            }
                        }
                        .padding(20)
                    }
                }
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .padding(8)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard !store.isExporting else { return false }
                store.add(urls)
                return true
            } isTargeted: { dropTargeted = $0 }
            Divider()
            footer
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Button {
                pickPhotos()
            } label: {
                Label("Add Photos…", systemImage: "plus")
            }
            .keyboardShortcut("o")
            Button("Clear") { store.clear() }
                .disabled(store.photos.isEmpty)
            Spacer()
            Text("Square").foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Text("Border")
                TextField("Border", value: $store.paddingPercent,
                          format: .number.precision(.fractionLength(0...2)))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 44)
                Text("%")
                Stepper("Border", value: $store.paddingPercent, in: 0...25, step: 0.5)
                    .labelsHidden()
            }
            .help("White border on each side, as % of the photo's long edge")
            Picker("Format", selection: $store.format) {
                ForEach(OutputFormat.allCases) { Text($0.rawValue).tag($0) }
            }
            .fixedSize()
        }
        .disabled(store.isExporting)
        .padding(12)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Drop photos or folders here")
                .font(.title3)
            Button("Add Photos…") { pickPhotos() }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if store.isExporting {
                ProgressView(value: store.progress).frame(maxWidth: 240)
                Text("Framing…").foregroundStyle(.secondary)
            } else if let dir = store.lastOutputDir {
                let failed = store.photos.filter { if case .failed = $0.status { true } else { false } }.count
                Text(failed == 0 ? "Done." : "Done, \(failed) failed.")
                    .foregroundStyle(failed == 0 ? Color.secondary : Color.red)
                Button("Show in Finder") { NSWorkspace.shared.open(dir) }
            } else {
                Text("\(store.photos.count) photo\(store.photos.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                exportPhotos()
            } label: {
                Text("Frame \(store.photos.count) Photo\(store.photos.count == 1 ? "" : "s")…")
            }
            .keyboardShortcut(.defaultAction)
            .disabled(store.photos.isEmpty || store.isExporting)
        }
        .padding(12)
    }

    private func pickPhotos() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image]
        panel.prompt = "Add"
        if panel.runModal() == .OK { store.add(panel.urls) }
    }

    private func exportPhotos() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Save Here"
        panel.message = "Choose where to save the framed photos"
        panel.directoryURL = store.photos.first?.url.deletingLastPathComponent()
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        Task { await store.export(to: dir) }
    }
}

struct PhotoCell: View {
    let photo: Photo
    let paddingRatio: CGFloat
    private let size: CGFloat = 160

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Rectangle().fill(.white)
                if let thumb = photo.thumbnail {
                    // Same proportions as the real output.
                    let r = max(0, paddingRatio)
                    Image(decorative: thumb, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(size * r / (1 + 2 * r))
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .overlay(alignment: .topTrailing) { badge.padding(6) }

            Text(photo.url.lastPathComponent)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: size)
        }
        .help(helpText)
    }

    @ViewBuilder private var badge: some View {
        switch photo.status {
        case .pending: EmptyView()
        case .working: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, .green)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white, .red)
        }
    }

    private var helpText: String {
        if case .failed(let msg) = photo.status { return msg }
        return photo.url.path
    }
}
