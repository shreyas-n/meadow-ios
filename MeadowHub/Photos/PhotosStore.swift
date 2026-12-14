//
//  PhotosStore.swift
//  MeadowHub
//
//  The photo library (meadow-web's PhotosContext): pages of media, newest
//  first, split into "Today" and "All photos". Shared by the grid and the
//  full-screen viewer so both page through the same list.
//

import SwiftUI

@Observable
final class PhotosStore {
    /// Where each grid cell on screen is (in screen coordinates), so the
    /// viewer can grow a photo out of its cell and shrink it back in.
    @ObservationIgnored var cellFrames: [String: CGRect] = [:]
    /// And each cell's rounded corners, so the photo keeps them as it flies.
    @ObservationIgnored var cellCorners: [String: RectangleCornerRadii] = [:]
    /// The photo the viewer is on: the grid hides its cell (the photo is "out"
    /// of it) and keeps it on screen to land back in.
    var viewingId: String?

    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    struct Section: Identifiable, Equatable {
        let title: String
        let items: [MediaItem]
        var id: String { title }
    }

    private(set) var items: [MediaItem] = []
    private(set) var state: LoadState = .idle
    private(set) var nextCursor: String?
    private(set) var loadMoreFailed = false
    private var isLoadingMore = false

    let api: MeadowAPI
    let vault: MediaVault

    init(api: MeadowAPI, vault: MediaVault) {
        self.api = api
        self.vault = vault
    }

    var hasMore: Bool { nextCursor != nil }

    var sections: [Section] {
        Self.sections(items, now: .now)
    }

    nonisolated static func sections(_ items: [MediaItem], now: Date, calendar: Calendar = .current) -> [Section] {
        let isToday = { (item: MediaItem) in
            calendar.isDate(Date(timeIntervalSince1970: item.createdAt), inSameDayAs: now)
        }
        return [
            Section(title: "Today", items: items.filter(isToday)),
            Section(title: "All photos", items: items.filter { !isToday($0) }),
        ].filter { !$0.items.isEmpty }
    }

    /// Reloads the first page. Older pages that were already loaded stay.
    func refresh() async {
        if items.isEmpty { state = .loading }
        do {
            let page = try await api.mediaList(cursor: nil)
            let fresh = page.mediaItems
            if let oldest = fresh.last, items.count > fresh.count {
                let ids = Set(fresh.map(\.id))
                items = fresh + items.filter { !ids.contains($0.id) && $0.createdAt < oldest.createdAt }
            } else {
                items = fresh
                nextCursor = page.nextCursor
            }
            state = .loaded
        } catch {
            if items.isEmpty { state = .failed }
        }
    }

    func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore else { return }
        isLoadingMore = true
        loadMoreFailed = false
        defer { isLoadingMore = false }
        do {
            let page = try await api.mediaList(cursor: cursor)
            let known = Set(items.map(\.id))
            items += page.mediaItems.filter { !known.contains($0.id) }
            nextCursor = page.nextCursor
        } catch {
            loadMoreFailed = true
        }
    }

    func retryLoadMore() async {
        loadMoreFailed = false
        await loadMore()
    }

    func delete(_ ids: Set<String>) async throws {
        try await api.deleteMedia(ids: Array(ids))
        items.removeAll { ids.contains($0.id) }
    }

    func item(id: String) -> MediaItem? {
        items.first { $0.id == id }
    }

    func reset() {
        items = []
        nextCursor = nil
        state = .idle
        loadMoreFailed = false
    }
}

#if DEBUG
extension PhotosStore {
    /// Sample library for previews: a few from today, the rest older.
    static func preview(api: MeadowAPI, vault: MediaVault, items: [MediaItem]) -> PhotosStore {
        let store = PhotosStore(api: api, vault: vault)
        store.items = items
        store.state = .loaded
        return store
    }
}
#endif
