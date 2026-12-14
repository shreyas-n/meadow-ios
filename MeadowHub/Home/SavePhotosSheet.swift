//
//  SavePhotosSheet.swift
//  MeadowHub
//
//  "Save N photos" from Home (meadow-web's SavePhotosModal): the recent
//  photos start selected, the whole library can be added, and Save puts the
//  decrypted originals in the iPhone's Photos library.
//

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
    @State private var export: MediaExport

    init(initialItems: [MediaItem], api: MeadowAPI, vault: MediaVault) {
        self.initialItems = initialItems
        self.api = api
        self.vault = vault
        _export = State(initialValue: MediaExport(vault: vault))
    }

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
                        export.save(allItems.filter { selected.contains($0.id) })
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.Meadow.blue)
                    .disabled(selected.isEmpty || export.progress != nil)
                }
            }
            .mediaExport(export) { dismiss() }
        }
        .interactiveDismissDisabled(export.progress?.isFinished == false)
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
}
