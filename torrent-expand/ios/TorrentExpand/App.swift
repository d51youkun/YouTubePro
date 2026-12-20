// Torrent展開: import a .torrent file, download it, then handle the
// contents by file type (video -> share sheet, zip -> extract in-app,
// image/audio/pdf -> preview/play + share).
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AVKit
import QuickLook

// MARK: - Store

final class TorrentItem: Identifiable {
    let id: String            // infohash hex
    let meta: TorrentMeta
    let dir: URL              // Documents/Torrents/<infohash>/
    let engine: TorrentEngine
    var snapshot: EngineSnapshot
    init(meta: TorrentMeta, dir: URL) {
        self.id = meta.infoHash.hexString
        self.meta = meta
        self.dir = dir
        self.engine = TorrentEngine(
            meta: meta,
            dataDir: dir.appendingPathComponent("data"),
            stateFile: dir.appendingPathComponent("state.json"))
        self.snapshot = engine.snapshot()
    }
    var dataDir: URL { dir.appendingPathComponent("data") }
}

@MainActor
final class Store: ObservableObject {
    @Published var items: [TorrentItem] = []
    @Published var errorMessage: String? = nil
    private var timer: Timer? = nil

    var docsDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    var baseDir: URL { docsDir.appendingPathComponent("Torrents") }

    init() {
        loadExisting()
        scanDocuments(manual: false)
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        var changed = false
        for item in items {
            let snap = item.engine.snapshot()
            if snap.progress != item.snapshot.progress
                || snap.peerCount != item.snapshot.peerCount
                || snap.status != item.snapshot.status
                || snap.isRunning != item.snapshot.isRunning
                || snap.speedBps != item.snapshot.speedBps
                || snap.dhtStatus != item.snapshot.dhtStatus
                || snap.nextAnnounceSeconds != item.snapshot.nextAnnounceSeconds
                || snap.trackerStatuses.map(\.state) != item.snapshot.trackerStatuses.map(\.state) {
                item.snapshot = snap
                changed = true
            }
        }
        if changed { objectWillChange.send() }
    }

    func loadExisting() {
        let fm = FileManager.default
        try? fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        let dirs = (try? fm.contentsOfDirectory(at: baseDir,
                                                includingPropertiesForKeys: nil)) ?? []
        for dir in dirs {
            let metaURL = dir.appendingPathComponent("meta.torrent")
            guard let data = try? Data(contentsOf: metaURL),
                  let meta = try? parseTorrent(data) else { continue }
            if items.contains(where: { $0.id == meta.infoHash.hexString }) { continue }
            items.append(TorrentItem(meta: meta, dir: dir))
        }
        items.sort { $0.meta.name < $1.meta.name }
    }

    @discardableResult
    func importTorrent(data: Data, sourceName: String? = nil) -> Bool {
        do {
            let meta = try parseTorrent(data)
            if let existing = items.first(where: { $0.id == meta.infoHash.hexString }) {
                errorMessage = "「\(existing.meta.name)」はすでに追加されています"
                return false
            }
            let dir = baseDir.appendingPathComponent(meta.infoHash.hexString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: dir.appendingPathComponent("meta.torrent"))
            let item = TorrentItem(meta: meta, dir: dir)
            items.append(item)
            items.sort { $0.meta.name < $1.meta.name }
            item.engine.start()
            refresh()
            return true
        } catch {
            let name = sourceName.map { "「\($0)」は" } ?? "選んだファイルは"
            errorMessage = "\(name).torrentファイルではないようです。\n(\(error))"
            return false
        }
    }

    func importTorrent(url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            importTorrent(data: data, sourceName: url.lastPathComponent)
        } catch {
            errorMessage = "ファイルが読めませんでした: \(error.localizedDescription)"
        }
    }

    // 代替経路1: .torrentのURLを貼って追加（ピッカーが効かない環境向け）
    func importFromURLString(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            errorMessage = "URLが正しくありません。http(s):// で始まる.torrentのURLを貼ってください。"
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            Task { @MainActor in
                guard let self else { return }
                if let err {
                    self.errorMessage = "URLから取得できませんでした: \(err.localizedDescription)"
                    return
                }
                if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    self.errorMessage = "URLから取得できませんでした (HTTP \(http.statusCode))"
                    return
                }
                guard let data, !data.isEmpty else {
                    self.errorMessage = "URLから取得できませんでした（空の応答）"
                    return
                }
                guard data.count <= 50 * 1024 * 1024 else {
                    self.errorMessage = "ファイルが大きすぎます。.torrentファイルのURLか確認してください。"
                    return
                }
                self.importTorrent(data: data, sourceName: url.lastPathComponent)
            }
        }.resume()
    }

    // 代替経路2: Documents直下とDocuments/Inboxの*.torrentを自動取り込み
    // （ファイル共有ONなので、ファイルアプリから入れたものも拾える）
    @discardableResult
    func scanDocuments(manual: Bool) -> Int {
        let fm = FileManager.default
        var added = 0
        for dir in [docsDir, docsDir.appendingPathComponent("Inbox")] {
            let files = (try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension.lowercased() == "torrent" {
                guard let data = try? Data(contentsOf: file),
                      let meta = try? parseTorrent(data) else { continue }
                if items.contains(where: { $0.id == meta.infoHash.hexString }) {
                    continue  // すでに追加済みは黙って飛ばす
                }
                if importTorrent(data: data, sourceName: file.lastPathComponent) {
                    added += 1
                    // Inboxのコピーは取り込み後に消して二重取り込みを防ぐ
                    if dir.lastPathComponent == "Inbox" {
                        try? fm.removeItem(at: file)
                    }
                }
            }
        }
        if manual && added == 0 && errorMessage == nil {
            errorMessage = "Documentsに新しい.torrentファイルはありませんでした。\nファイルアプリでこのアプリのフォルダに.torrentを入れてから、もう一度押してください。"
        }
        return added
    }

    func delete(_ item: TorrentItem) {
        item.engine.stop()
        items.removeAll { $0.id == item.id }
        try? FileManager.default.removeItem(at: item.dir)
    }
}

// MARK: - Formatting

func fmtBytes(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
}
func fmtSpeed(_ bps: Double) -> String {
    if bps < 1 { return "0 B/s" }
    return ByteCountFormatter.string(fromByteCount: Int64(bps), countStyle: .file) + "/s"
}
func fmtETA(_ sec: Double?) -> String {
    guard let sec = sec, sec.isFinite, sec > 0 else { return "—" }
    if sec < 60 { return "約\(Int(sec))秒" }
    if sec < 3600 { return "約\(Int(sec / 60))分" }
    return "約\(String(format: "%.1f", sec / 3600))時間"
}

// MARK: - Share / QuickLook / Player sheets

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

final class QLDataSource: NSObject, QLPreviewControllerDataSource {
    let url: URL
    init(url: URL) { self.url = url }
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController,
                           previewItemAt index: Int) -> QLPreviewItem {
        url as NSURL
    }
}

struct QuickLookView: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> QLDataSource { QLDataSource(url: url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let vc = QLPreviewController()
        vc.dataSource = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: QLPreviewController, context: Context) {}
}

struct PlayerSheet: View {
    let url: URL
    @State private var player: AVPlayer? = nil
    @State private var showShare = false
    var body: some View {
        NavigationStack {
            VideoPlayer(player: player)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(url.lastPathComponent)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showShare = true } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
                .sheet(isPresented: $showShare) { ShareSheet(url: url) }
                .onAppear {
                    let p = AVPlayer(url: url)
                    player = p
                    p.play()
                }
                .onDisappear { player?.pause() }
        }
    }
}

struct ImageSheet: View {
    let url: URL
    @State private var showShare = false
    var body: some View {
        NavigationStack {
            Group {
                if let img = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                } else {
                    Text("画像が表示できません")
                }
            }
            .navigationTitle(url.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showShare = true } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
            .sheet(isPresented: $showShare) { ShareSheet(url: url) }
        }
    }
}

struct PreviewSheet: View {
    let url: URL
    @State private var showShare = false
    var body: some View {
        NavigationStack {
            QuickLookView(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(url.lastPathComponent)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showShare = true } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
                .sheet(isPresented: $showShare) { ShareSheet(url: url) }
        }
    }
}

// MARK: - Document picker

// SwiftUI fileImporter + UTType(filenameExtension:"torrent") は、
// ゲストアプリ環境（AppNext内）では型宣言がシステムに登録されず
// .torrentがグレーアウトして「開く」が押せなくなるため使わない。
// public.item（.item）なら全ファイルが選択可能になる。
struct DocumentPicker: UIViewControllerRepresentable {
    var onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick([])
        }
    }
}

// MARK: - File browser (tap behavior depends on file type)

enum FileKind {
    case folder, video, image, audio, archive, other
}

func fileKind(_ url: URL, isDir: Bool) -> FileKind {
    if isDir { return .folder }
    switch url.pathExtension.lowercased() {
    case "mp4", "mov", "m4v", "mkv", "avi", "webm", "wmv", "flv", "ts", "mpg", "mpeg":
        return .video
    case "jpg", "jpeg", "png", "gif", "heic", "webp", "bmp", "tiff":
        return .image
    case "mp3", "m4a", "aac", "wav", "flac", "ogg", "opus":
        return .audio
    case "zip", "ipa":
        return .archive
    default:
        return .other
    }
}

func kindIcon(_ kind: FileKind) -> String {
    switch kind {
    case .folder: return "folder.fill"
    case .video: return "film"
    case .image: return "photo"
    case .audio: return "music.note"
    case .archive: return "archivebox"
    case .other: return "doc"
    }
}

struct FileBrowserView: View {
    let url: URL
    @State private var entries: [URL] = []
    @State private var shareURL: URL? = nil
    @State private var playURL: URL? = nil
    @State private var imageURL: URL? = nil
    @State private var previewURL: URL? = nil
    @State private var navURL: URL? = nil
    @State private var extracting = false
    @State private var errorMessage: String? = nil

    var body: some View {
        List(entries, id: \.path) { entry in
            row(entry)
        }
        .navigationTitle(url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $navURL) { dest in
            FileBrowserView(url: dest)
        }
        .onAppear { reload() }
        .sheet(item: $shareURL) { u in ShareSheet(url: u) }
        .sheet(item: $playURL) { u in PlayerSheet(url: u) }
        .sheet(item: $imageURL) { u in ImageSheet(url: u) }
        .sheet(item: $previewURL) { u in PreviewSheet(url: u) }
        .alert("エラー", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .overlay {
            if extracting {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("展開中…")
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    func reload() {
        let fm = FileManager.default
        let contents = (try? fm.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey])) ?? []
        entries = contents.sorted { a, b in
            let da = isDir(a), db = isDir(b)
            if da != db { return da }
            return a.lastPathComponent < b.lastPathComponent
        }
    }

    func isDir(_ u: URL) -> Bool {
        (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }
    func fileSize(_ u: URL) -> Int64 {
        Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    @ViewBuilder
    func row(_ entry: URL) -> some View {
        let dir = isDir(entry)
        let kind = fileKind(entry, isDir: dir)
        Button {
            tap(entry, kind: kind)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: kindIcon(kind))
                    .foregroundStyle(kind == .folder ? .yellow : .blue)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.lastPathComponent)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text(subtitle(entry, kind: kind, isDir: dir))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if kind == .folder || kind == .archive {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if kind != .folder {
                Button { shareURL = entry } label: {
                    Label("シェア", systemImage: "square.and.arrow.up")
                }
                if kind == .video || kind == .audio {
                    Button { playURL = entry } label: {
                        Label("再生", systemImage: "play.fill")
                    }
                }
                if kind == .archive {
                    Button { extract(entry) } label: {
                        Label("展開して開く", systemImage: "archivebox")
                    }
                }
                Button { previewURL = entry } label: {
                    Label("プレビュー", systemImage: "eye")
                }
            }
        }
    }

    func subtitle(_ entry: URL, kind: FileKind, isDir: Bool) -> String {
        if isDir { return "フォルダ" }
        let size = fmtBytes(fileSize(entry))
        switch kind {
        case .video: return "\(size)・タップでシェア（写真保存・他アプリへ）"
        case .image: return "\(size)・タップでプレビュー"
        case .audio: return "\(size)・タップで再生"
        case .archive: return "\(size)・タップで展開"
        default: return size
        }
    }

    func tap(_ entry: URL, kind: FileKind) {
        switch kind {
        case .folder:
            navURL = entry
        case .video:
            // 洋平指定: 動画はタップでシェアが開いて選べる
            shareURL = entry
        case .image:
            imageURL = entry
        case .audio:
            playURL = entry
        case .archive:
            extract(entry)
        case .other:
            previewURL = entry
        }
    }

    func extract(_ entry: URL) {
        let base = entry.deletingPathExtension().lastPathComponent
        let dest = entry.deletingLastPathComponent()
            .appendingPathComponent(base + "_展開")
        if FileManager.default.fileExists(atPath: dest.path) {
            navURL = dest
            return
        }
        extracting = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try extractZip(at: entry, to: dest)
                DispatchQueue.main.async {
                    extracting = false
                    reload()
                    navURL = dest
                }
            } catch {
                DispatchQueue.main.async {
                    extracting = false
                    errorMessage = "展開できませんでした: \(error)"
                }
            }
        }
    }
}

extension URL: Identifiable {
    public var id: String { path }
}

// MARK: - Torrent list / detail

struct TorrentRow: View {
    let item: TorrentItem
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.meta.name)
                .font(.headline)
                .lineLimit(2)
            ProgressView(value: item.snapshot.progress)
            HStack(spacing: 12) {
                Text("\(Int(item.snapshot.progress * 100))%")
                Text("\(fmtBytes(item.snapshot.downloaded)) / \(fmtBytes(item.snapshot.total))")
                if item.snapshot.isRunning && !item.snapshot.isComplete {
                    Text(fmtSpeed(item.snapshot.speedBps))
                    Text("ピア \(item.snapshot.peerCount)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(item.snapshot.status)
                .font(.caption)
                .foregroundStyle(item.snapshot.isComplete ? .green : .secondary)
        }
        .padding(.vertical, 4)
    }
}

struct TorrentDetailView: View {
    @ObservedObject var store: Store
    let item: TorrentItem
    @State private var showDeleteConfirm = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: item.snapshot.progress)
                    HStack {
                        Text("\(Int(item.snapshot.progress * 100))%")
                            .font(.title3.bold())
                        Spacer()
                        Text(item.snapshot.status)
                            .foregroundStyle(item.snapshot.isComplete ? .green : .secondary)
                    }
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                        GridRow {
                            Text("サイズ").foregroundStyle(.secondary)
                            Text("\(fmtBytes(item.snapshot.downloaded)) / \(fmtBytes(item.snapshot.total))")
                        }
                        GridRow {
                            Text("速度").foregroundStyle(.secondary)
                            Text(fmtSpeed(item.snapshot.speedBps))
                        }
                        GridRow {
                            Text("ピア").foregroundStyle(.secondary)
                            Text("\(item.snapshot.peerCount)")
                        }
                        GridRow {
                            Text("残り").foregroundStyle(.secondary)
                            Text(fmtETA(item.snapshot.etaSeconds))
                        }
                        GridRow {
                            Text("アップロード").foregroundStyle(.secondary)
                            Text(fmtBytes(item.snapshot.uploaded))
                        }
                    }
                    .font(.subheadline)
                }
                .padding(.vertical, 4)

                if item.snapshot.isRunning {
                    Button(role: .destructive) {
                        item.engine.stop()
                        store.refresh()
                    } label: {
                        Label("一時停止", systemImage: "pause.fill")
                    }
                } else {
                    Button {
                        item.engine.start()
                        store.refresh()
                    } label: {
                        Label(item.snapshot.isComplete ? "シード開始" : "ダウンロード開始／再開",
                              systemImage: "play.fill")
                    }
                }

                NavigationLink {
                    FileBrowserView(url: item.dataDir)
                } label: {
                    Label("ダウンロードしたファイルを開く", systemImage: "folder")
                }
            }

            Section("トラッカー／ピア探索") {
                if item.meta.trackers.isEmpty {
                    Text("トラッカーなし")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(item.snapshot.trackerStatuses.enumerated()), id: \.offset) { _, st in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(st.host)
                            .font(.subheadline)
                            .lineLimit(1)
                        Text(st.state)
                            .font(.caption)
                            .foregroundStyle(st.state.hasPrefix("ピア") ? Color.green : Color.secondary)
                            .lineLimit(3)
                    }
                }
                if let next = item.snapshot.nextAnnounceSeconds, item.snapshot.isRunning {
                    HStack {
                        Text("次回トラッカー確認")
                        Spacer()
                        Text("約\(next)秒後")
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
                HStack {
                    Text(item.snapshot.dhtStatus.isEmpty ? "DHT: -" : item.snapshot.dhtStatus)
                        .font(.subheadline)
                    Spacer()
                    if item.snapshot.pexPeersReceived > 0 {
                        Text("PEXで\(item.snapshot.pexPeersReceived)件")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("中身（\(item.meta.files.count)ファイル）") {
                ForEach(Array(item.meta.files.enumerated()), id: \.offset) { _, f in
                    HStack {
                        Text(f.displayPath).lineLimit(2)
                        Spacer()
                        Text(fmtBytes(f.length))
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                }
            }

            Section {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("このトレントとデータを削除", systemImage: "trash")
                }
            }
        }
        .navigationTitle(item.meta.name)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("削除しますか？", isPresented: $showDeleteConfirm,
                            titleVisibility: .visible) {
            Button("削除する", role: .destructive) {
                store.delete(item)
                dismiss()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("ダウンロードしたファイルも一緒に消えます。")
        }
    }
}

struct ContentView: View {
    @StateObject private var store = Store()
    @State private var showImporter = false
    @State private var showURLSheet = false
    @State private var urlText = ""
    @State private var selection: String? = nil
    @AppStorage("keepAwake") private var keepAwake = true

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(store.items) { item in
                    NavigationLink(value: item.id) {
                        TorrentRow(item: item)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            store.delete(item)
                        } label: {
                            Label("削除", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("Torrent展開")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showImporter = true } label: {
                        Label(".torrentファイルを選ぶ", systemImage: "plus")
                    }
                    Button { showURLSheet = true } label: {
                        Label("URLから追加", systemImage: "link")
                    }
                    Button { store.scanDocuments(manual: true) } label: {
                        Label("Documentsを確認", systemImage: "folder")
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Toggle(isOn: $keepAwake) {
                        Text("ダウンロード中は画面を消さない")
                            .font(.caption)
                    }
                    .onChange(of: keepAwake) { _, v in applyKeepAwake(v) }
                }
            }
            .overlay {
                if store.items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 48))
                            .foregroundStyle(.secondary)
                        Text(".torrentファイルを追加してください")
                            .font(.headline)
                        Text("右上の＋から選ぶか、URLから追加、またはファイルアプリでこのアプリのフォルダに.torrentを入れてフォルダボタンを押してください。\nマグネットリンクは未対応です。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button(".torrentファイルを選ぶ") { showImporter = true }
                            .buttonStyle(.borderedProminent)
                        Button("URLから追加") { showURLSheet = true }
                            .buttonStyle(.bordered)
                    }
                    .padding()
                }
            }
        } detail: {
            if let id = selection,
               let item = store.items.first(where: { $0.id == id }) {
                TorrentDetailView(store: store, item: item)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "doc.badge.arrow.up")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("左の一覧からトレントを選んでください")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: $showImporter) {
            DocumentPicker { urls in
                showImporter = false
                for url in urls { store.importTorrent(url: url) }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showURLSheet) {
            NavigationStack {
                Form {
                    Section {
                        TextField("https://…/file.torrent", text: $urlText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        Button("クリップボードから貼り付け") {
                            if let s = UIPasteboard.general.string { urlText = s }
                        }
                    } footer: {
                        Text(".torrentファイルのURLを貼ると、ダウンロードしてそのまま追加します。")
                    }
                }
                .navigationTitle("URLから追加")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { showURLSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("追加") {
                            let text = urlText
                            showURLSheet = false
                            urlText = ""
                            store.importFromURLString(text)
                        }
                        .disabled(urlText.trimmingCharacters(
                            in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .onOpenURL { url in
            if url.isFileURL {
                store.importTorrent(url: url)
            } else if url.scheme == "magnet" {
                store.errorMessage = "マグネットリンクは未対応です。.torrentファイルで追加してください。"
            }
        }
        .alert("お知らせ", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .onAppear {
            applyKeepAwake(keepAwake)
            store.scanDocuments(manual: false)
        }
    }

    func applyKeepAwake(_ v: Bool) {
        UIApplication.shared.isIdleTimerDisabled = v
    }
}

@main
struct TorrentExpandApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
