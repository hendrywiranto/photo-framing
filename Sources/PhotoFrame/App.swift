import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct PhotoFrameApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        WindowGroup("Photo Frame") {
            ContentView()
                .frame(minWidth: 680, minHeight: 500)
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
    var longEdge: Int?
    var status: Status = .pending
}

@MainActor
final class Store: ObservableObject {
    @Published var photos: [Photo] = []
    @Published var format: OutputFormat = .original
    /// Instagram mode and its settings. Remembered between launches.
    @Published var instagramMode = UserDefaults.standard.bool(forKey: "instagramMode") {
        didSet { UserDefaults.standard.set(instagramMode, forKey: "instagramMode") }
    }
    @Published var instagram = Store.savedInstagramOptions() {
        didSet {
            UserDefaults.standard.set(instagram.ratio.rawValue, forKey: "instagramRatio")
            UserDefaults.standard.set(instagram.sharpness, forKey: "instagramSharpness")
        }
    }
    @Published var isExporting = false
    @Published var progress = 0.0
    @Published var lastOutputDir: URL?
    /// Where framed photos are saved. Remembered between launches; nil until chosen once.
    @Published var outputDir: URL? = Store.savedOutputDir() {
        didSet { UserDefaults.standard.set(outputDir?.path, forKey: "outputDir") }
    }

    private static func savedInstagramOptions() -> InstagramOptions {
        var options = InstagramOptions()
        let defaults = UserDefaults.standard
        if let ratio = defaults.string(forKey: "instagramRatio").flatMap(InstagramRatio.init) { options.ratio = ratio }
        if let value = defaults.object(forKey: "instagramSharpness") as? Double {
            options.sharpness = min(max(value, 0), 1)
        }
        return options
    }

    private static func savedOutputDir() -> URL? {
        guard let path = UserDefaults.standard.string(forKey: "outputDir") else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    func add(_ urls: [URL]) {
        var known = Set(photos.map(\.url))
        var added: [(Photo.ID, URL)] = []
        for url in expand(urls) where !known.contains(url) {
            known.insert(url)
            let photo = Photo(url: url)
            photos.append(photo)
            added.append((photo.id, url))
        }
        // Load thumbnails one at a time at low priority, so adding many photos doesn't hog the machine.
        Task.detached(priority: .utility) {
            for (id, url) in added {
                let (thumb, long) = autoreleasepool {
                    (Framer.thumbnail(url), Framer.pixelSize(url).map { max($0.width, $0.height) })
                }
                await MainActor.run { self.update(id) { $0.thumbnail = thumb; $0.longEdge = long } }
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
        let igOptions = instagramMode ? instagram : nil
        for (i, (id, url)) in jobs.enumerated() {
            update(id) { $0.status = .working }
            // Low priority: the system and other apps stay responsive while a batch runs.
            let result = await Task.detached(priority: .utility) {
                Result {
                    try autoreleasepool {
                        if let igOptions {
                            try InstagramExporter.export(url, into: dir, options: igOptions)
                        } else {
                            try Framer.frame(url, into: dir, format: fmt)
                        }
                    }
                }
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
            instagramBar
            Divider()
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                if store.photos.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(store.photos) { photo in
                                PhotoCell(photo: photo, instagramRatio: store.instagramMode ? store.instagram.ratio : nil)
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
            if store.instagramMode {
                Text(verbatim: "\(InstagramExporter.outputWidth) × \(store.instagram.ratio.outputHeight) px · JPEG")
                    .foregroundStyle(.secondary)
            } else {
                Text("Square · \(Framer.borderPixels)px border").foregroundStyle(.secondary)
                Picker("Format", selection: $store.format) {
                    ForEach(OutputFormat.allCases) { Text($0.rawValue).tag($0) }
                }
                .fixedSize()
            }
        }
        .disabled(store.isExporting)
        .padding(12)
    }

    private var instagramBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Optimize for Instagram (1080px, sRGB, Lanczos + light sharpen)", isOn: $store.instagramMode)
            if store.instagramMode {
                HStack(spacing: 20) {
                    Picker("Aspect ratio", selection: $store.instagram.ratio) {
                        ForEach(InstagramRatio.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    HStack(spacing: 8) {
                        Text("Output sharpening")
                        Slider(value: $store.instagram.sharpness, in: 0...1)
                            .frame(width: 140)
                            .accessibilityLabel("Output sharpening")
                        Text("\(Int((store.instagram.sharpness * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                    .help("Applied to the photo after resizing. 20–50% is subtle; higher can leave halos.")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(store.isExporting)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
            if let dir = store.outputDir {
                Label(dir.lastPathComponent, systemImage: "folder")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help("Saving to \(dir.path)")
            }
            Button(store.outputDir == nil ? "Choose Output Folder…" : "Change…") { chooseOutputDir() }
                .disabled(store.isExporting)
            Button {
                exportPhotos()
            } label: {
                Text("Frame \(store.photos.count) Photo\(store.photos.count == 1 ? "" : "s")\(store.outputDir == nil ? "…" : "")")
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
        // Only ask for a folder the first time (or if the saved one was deleted/unmounted).
        if store.outputDir == nil || !FileManager.default.fileExists(atPath: store.outputDir!.path) {
            store.outputDir = nil
            chooseOutputDir()
        }
        guard let dir = store.outputDir else { return }
        Task { await store.export(to: dir) }
    }

    /// Opens at the current output folder (or Pictures), never the photos' folder,
    /// so the panel doesn't have to preview a folder full of large images.
    private func chooseOutputDir() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Save Here"
        panel.message = "Choose where to save the framed photos"
        panel.directoryURL = store.outputDir
            ?? FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        if panel.runModal() == .OK, let dir = panel.url { store.outputDir = dir }
    }
}

struct PhotoCell: View {
    let photo: Photo
    /// Set when exporting for Instagram; nil means the original-resolution square frame.
    let instagramRatio: InstagramRatio?
    private let size: CGFloat = 160

    private var height: CGFloat {
        guard let instagramRatio else { return size }
        return size * CGFloat(instagramRatio.outputHeight) / CGFloat(InstagramExporter.outputWidth)
    }

    /// Same proportions as the real output.
    private var border: CGFloat {
        if instagramRatio != nil {
            return size * CGFloat(InstagramExporter.borderPixels) / CGFloat(InstagramExporter.outputWidth)
        }
        let long = CGFloat(photo.longEdge ?? 4000)
        let pixels = CGFloat(Framer.borderPixels)
        return size * pixels / (long + 2 * pixels)
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Rectangle().fill(.white)
                if let thumb = photo.thumbnail {
                    Image(decorative: thumb, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(border)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: size, height: height)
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
