//
//  SavePhotosSheet.swift
//  MeadowHub
//
//  "Save N photos" from Home (meadow-web's SavePhotosModal): the recent
//  photos start selected, the whole library can be added, and Save puts the
//  decrypted originals in the iPhone's Photos library.
//

import Photos
import SwiftUI

struct SavePhotosSheet: View {
    let initialItems: [MediaItem]
    let api: MeadowAPI
    let vault: MediaVault

    @Environment(\.dismiss) private var dismiss

    @State private var library: [MediaItem] = []
    @State private var nextCursor: String?
    @State private var hasLoadedFirstPage = false
    @State private var isLoadingPage = false
    @State private var loadFailed = false

    @State private var selected: Set<String> = []
    @State private var saving: SaveProgress?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(allItems) { item in
                        cell(item)
                            .onAppear {
                                if item.id == library.last?.id { Task { await loadNextPage() } }
                            }
                    }
                }
                footer
            }
            .background(Color.Meadow.background)
            .navigationTitle("Save photos")
            .navigationSubtitle(HomeFormatting.pluralize(selected.count, "photo", "photos") + " selected")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "square.and.arrow.down") {
                        Task { await save() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.Meadow.blue)
                    .disabled(selected.isEmpty || saving != nil)
                }
            }
            .overlay {
                if let saving {
                    SaveProgressCard(progress: saving) {
                        if saving.isFinished { dismiss() } else { self.saving = nil }
                    } retry: {
                        Task { await save(only: saving.failed) }
                    }
                }
            }
        }
        .interactiveDismissDisabled(saving?.isFinished == false)
        .task {
            selected = Set(initialItems.map(\.id))
            await loadNextPage()
        }
    }

    /// Recents first (so they're visible even before the library loads), then everything else.
    private var allItems: [MediaItem] {
        let libraryIds = Set(library.map(\.id))
        return initialItems.filter { !libraryIds.contains($0.id) } + library
    }

    private func cell(_ item: MediaItem) -> some View {
        let isSelected = selected.contains(item.id)

        return Button {
            if isSelected { selected.remove(item.id) } else { selected.insert(item.id) }
        } label: {
            MediaThumbnail(item: item, vault: vault)
                .aspectRatio(1, contentMode: .fill)
                .overlay(alignment: .bottomLeading) {
                    if item.isVideo, let ms = item.videoDurationMS {
                        Text(Duration.milliseconds(ms).formatted(.time(pattern: .minuteSecond)))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isSelected ? Color.Meadow.blue : .white, .white)
                        .shadow(radius: 2)
                        .padding(6)
                }
                .overlay {
                    if isSelected { Color.white.opacity(0.15) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var footer: some View {
        if loadFailed {
            Button("Couldn't load more photos. Try again") {
                loadFailed = false
                Task { await loadNextPage() }
            }
            .meadowStyle(.tertiary)
            .padding(16)
        } else if isLoadingPage || !hasLoadedFirstPage {
            ProgressView().padding(24)
        } else if allItems.isEmpty {
            Text("Photos taken on your Meadow will show up here once it's connected to wifi and syncing.")
                .meadowFont(.bodyRegular)
                .foregroundStyle(Color.Meadow.textSecondary)
                .multilineTextAlignment(.center)
                .padding(32)
        }
    }

    // MARK: Loading

    private func loadNextPage() async {
        guard !isLoadingPage, !loadFailed, !hasLoadedFirstPage || nextCursor != nil else { return }
        isLoadingPage = true
        defer { isLoadingPage = false }

        do {
            let page = try await api.mediaList(cursor: nextCursor)
            let known = Set(library.map(\.id))
            library += page.mediaItems.filter { !known.contains($0.id) }
            nextCursor = page.nextCursor
            hasLoadedFirstPage = true
        } catch {
            loadFailed = true
        }
    }

    // MARK: Saving

    private func save(only retryIds: [String]? = nil) async {
        let byId = Dictionary(allItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let items = (retryIds ?? Array(selected))
            .compactMap { byId[$0] }
            .sorted { $0.createdAt < $1.createdAt }
        guard !items.isEmpty else { return }

        saving = SaveProgress(total: items.count)

        guard await PhotoLibrarySaver.requestAccess() else {
            saving?.accessDenied = true
            return
        }

        for item in items {
            do {
                if item.isVideo {
                    try await PhotoLibrarySaver.saveVideo(at: try await vault.videoFile(item))
                } else {
                    try await PhotoLibrarySaver.savePhoto(try await vault.photoData(item))
                }
                saving?.saved += 1
            } catch {
                saving?.failed.append(item.id)
            }
        }
    }
}

struct SaveProgress: Equatable {
    let total: Int
    var saved = 0
    var failed: [String] = []
    var accessDenied = false

    var isFinished: Bool { accessDenied || saved + failed.count == total }
}

private struct SaveProgressCard: View {
    let progress: SaveProgress
    let close: () -> Void
    let retry: () -> Void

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
                Button("Close", action: close).meadowStyle(.tertiary)
            } else if !progress.isFinished {
                Text("Saving \(min(progress.saved + progress.failed.count + 1, progress.total)) of \(progress.total)…")
                ProgressView(value: Double(progress.saved + progress.failed.count), total: Double(progress.total))
                    .tint(Color.Meadow.blue)
            } else if progress.failed.isEmpty {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.Meadow.green)
                Text("Saved \(HomeFormatting.pluralize(progress.saved, "photo", "photos")) to your library")
                    .multilineTextAlignment(.center)
                Button("Done", action: close).meadowStyle()
            } else {
                Text("Saved \(progress.saved) of \(progress.total). \(HomeFormatting.pluralize(progress.failed.count, "photo", "photos")) couldn't be saved.")
                    .multilineTextAlignment(.center)
                Button("Try again", action: retry).meadowStyle()
                Button("Close", action: close).meadowStyle(.tertiary)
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

/// Writes to the Photos library. Off the main actor: PhotoKit runs the change
/// block on its own queue.
nonisolated enum PhotoLibrarySaver {
    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }

    static func savePhoto(_ data: Data) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }
    }

    static func saveVideo(at url: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = true
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: options)
        }
    }
}
