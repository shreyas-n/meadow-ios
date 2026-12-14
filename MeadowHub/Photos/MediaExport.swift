//
//  MediaExport.swift
//  MeadowHub
//
//  Saving Meadow photos and videos to the iPhone's library, or sharing them:
//  both decrypt the originals one at a time behind the same progress card
//  (first built for Home's "Save photos" sheet), then save or hand the
//  files to the share sheet.
//

import Photos
import SwiftUI
import UniformTypeIdentifiers

@Observable
final class MediaExport {
    enum Kind: Equatable {
        case save
        case share
    }

    struct Progress: Equatable {
        let kind: Kind
        let total: Int
        /// "photo" / "photos", or "video" / "item" when there are videos.
        var nouns = ("item", "items")
        var done = 0
        var failed: [String] = []
        var accessDenied = false

        var isFinished: Bool { accessDenied || done + failed.count == total }

        func count(_ n: Int) -> String { HomeFormatting.pluralize(n, nouns.0, nouns.1) }

        static func == (a: Progress, b: Progress) -> Bool {
            a.kind == b.kind && a.total == b.total && a.done == b.done && a.failed == b.failed && a.accessDenied == b.accessDenied
        }
    }

    /// Files ready for the share sheet.
    struct SharedFiles: Identifiable {
        let id = UUID()
        let urls: [URL]
    }

    private(set) var progress: Progress?
    var sharedFiles: SharedFiles?

    let vault: MediaVault
    private var items: [String: MediaItem] = [:]
    private var prepared: [URL] = []
    private var task: Task<Void, Never>?

    init(vault: MediaVault) {
        self.vault = vault
    }

    func save(_ items: [MediaItem]) {
        start(.save, items)
    }

    func share(_ items: [MediaItem]) {
        prepared = []
        start(.share, items)
    }

    func retry() {
        guard let progress else { return }
        start(progress.kind, progress.failed.compactMap { items[$0] })
    }

    /// Shares what did get prepared when some items failed.
    func shareAnyway() {
        progress = nil
        if !prepared.isEmpty { sharedFiles = SharedFiles(urls: prepared) }
    }

    func close() {
        task?.cancel()
        task = nil
        progress = nil
    }

    private func start(_ kind: Kind, _ items: [MediaItem]) {
        let items = items.sorted { $0.createdAt < $1.createdAt }
        guard !items.isEmpty else { return }
        for item in items { self.items[item.id] = item }

        task?.cancel()
        progress = Progress(kind: kind, total: items.count, nouns: MediaLabel.nouns(items))
        task = Task {
            if kind == .save, !(await PhotoLibrarySaver.requestAccess()) {
                progress?.accessDenied = true
                return
            }
            for item in items {
                guard !Task.isCancelled else { return }
                do {
                    switch kind {
                    case .save: try await save(item)
                    case .share: prepared.append(try await file(for: item))
                    }
                    guard !Task.isCancelled else { return }
                    progress?.done += 1
                } catch {
                    guard !Task.isCancelled else { return }
                    progress?.failed.append(item.id)
                }
            }
            // Sharing goes straight to the share sheet when everything worked.
            if kind == .share, progress?.failed.isEmpty == true {
                shareAnyway()
            }
        }
    }

    private func save(_ item: MediaItem) async throws {
        let file = try await vault.originalFile(item)
        if item.isVideo {
            try await PhotoLibrarySaver.saveVideo(at: file)
        } else {
            try await PhotoLibrarySaver.savePhoto(at: file)
        }
    }

    /// A copy of the cached original, named by when it was taken. (APFS
    /// clones the file, so this is instant and takes no extra space.)
    private func file(for item: MediaItem) async throws -> URL {
        let original = try await vault.originalFile(item)
        let date = Date(timeIntervalSince1970: item.createdAt)
        let name = "Meadow " + date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)
            .dateSeparator(.dash).timeSeparator(.omitted).dateTimeSeparator(.space))
        let folder = FileManager.default.temporaryDirectory.appending(path: "Share/\(item.id)")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appending(path: name).appendingPathExtension(original.pathExtension)
        try FileManager.default.copyItem(at: original, to: destination)
        return destination
    }
}

/// "3 photos", "1 video", "4 items".
enum MediaLabel {
    static func count(_ items: [MediaItem]) -> String {
        let (one, many) = nouns(items)
        return HomeFormatting.pluralize(items.count, one, many)
    }

    static func nouns(_ items: [MediaItem]) -> (String, String) {
        if items.allSatisfy({ !$0.isVideo }) { return ("photo", "photos") }
        if items.allSatisfy(\.isVideo) { return ("video", "videos") }
        return ("item", "items")
    }
}

extension View {
    /// The progress card while saving or preparing to share, and the share sheet after.
    func mediaExport(_ export: MediaExport, onSaved: @escaping () -> Void = {}) -> some View {
        modifier(MediaExportModifier(export: export, onSaved: onSaved))
    }
}

private struct MediaExportModifier: ViewModifier {
    @Bindable var export: MediaExport
    let onSaved: () -> Void

    func body(content: Content) -> some View {
        content
            .overlay {
                if let progress = export.progress {
                    MediaExportCard(progress: progress, export: export, onSaved: onSaved)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: export.progress == nil)
            .sheet(item: $export.sharedFiles) { files in
                ActivityView(items: files.urls)
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }
    }
}

private struct MediaExportCard: View {
    let progress: MediaExport.Progress
    let export: MediaExport
    let onSaved: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            if progress.accessDenied {
                Text("Allow Meadow to add photos in Settings to save them to your library.")
                    .multilineTextAlignment(.center)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .meadowStyle()
                Button("Close") { export.close() }.meadowStyle(.tertiary)
            } else if !progress.isFinished {
                Text("\(progress.kind == .save ? "Saving" : "Preparing") \(min(progress.done + progress.failed.count + 1, progress.total)) of \(progress.total)…")
                ProgressView(value: Double(progress.done + progress.failed.count), total: Double(progress.total))
                    .tint(Color.Meadow.blue)
                Button("Cancel") { export.close() }.meadowStyle(.tertiary)
            } else if progress.failed.isEmpty {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.Meadow.green)
                Text("Saved \(progress.count(progress.done)) to your library")
                    .multilineTextAlignment(.center)
                Button("Done") {
                    export.close()
                    onSaved()
                }
                .meadowStyle()
            } else {
                let verb = progress.kind == .save ? "saved" : "prepared"
                Text("\(progress.count(progress.failed.count)) couldn’t be \(verb).")
                    .multilineTextAlignment(.center)
                Button("Try again") { export.retry() }.meadowStyle()
                if progress.kind == .share && progress.done > 0 {
                    Button("Share \(progress.done)") { export.shareAnyway() }.meadowStyle(.secondary)
                }
                Button("Close") { export.close() }.meadowStyle(.tertiary)
            }
        }
        .meadowFont(.bodyRegular)
        .foregroundStyle(Color.Meadow.textPrimary)
        .padding(24)
        .frame(maxWidth: 340)
        .background(Color.Meadow.surface, in: .rect(cornerRadius: 28))
        .shadow(color: .black.opacity(0.25), radius: 24, y: 4)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.2).ignoresSafeArea())
    }
}

/// The system share sheet.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Writes to the Photos library. Off the main actor: PhotoKit runs the change
/// block on its own queue.
nonisolated enum PhotoLibrarySaver {
    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }

    static func savePhoto(at url: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
        }
    }

    /// Copies the file (it's the vault's cached original).
    static func saveVideo(at url: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil)
        }
    }
}
