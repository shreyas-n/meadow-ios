//
//  HomeStore.swift
//  MeadowHub
//
//  Data for the logged-in home screen (meadow-web's /app): recents, the
//  "Your stuff" counts and the Meadow's sync status.
//

import Foundation
import Observation

/// One card in the Recent carousel. Like the web, all three always show,
/// most recent first, with an empty state when there's nothing yet.
enum RecentItem: Identifiable, Equatable {
    case photos([MediaItem])
    case workout(Workout?)
    /// `name` and `preview` are already decrypted.
    case note(Note?, name: String, preview: String?)

    var id: String {
        switch self {
        case .photos: "photos"
        case .workout: "workout"
        case .note: "note"
        }
    }

    var date: Double {
        switch self {
        case .photos(let photos): photos.map(\.createdAt).max() ?? 0
        case .workout(let workout): workout?.createdAt ?? 0
        case .note(let note, _, _): note?.updatedAt ?? 0
        }
    }
}

@Observable
final class HomeStore {
    enum RecentsState: Equatable {
        case loading
        case failed
        case loaded([RecentItem])
    }

    private(set) var recents: RecentsState = .loading
    private(set) var stats: StatSummary?
    private(set) var syncStatus: DeviceSyncStatus?

    let api: MeadowAPI
    let vault: MediaVault

    init(api: MeadowAPI, vault: MediaVault) {
        self.api = api
        self.vault = vault
    }

    #if DEBUG
    /// Fixed data for previews.
    static func preview(api: MeadowAPI, vault: MediaVault) -> HomeStore {
        let store = HomeStore(api: api, vault: vault)
        store.isPreview = true
        let now = Date.now.timeIntervalSince1970
        store.recents = .loaded([
            .workout(Workout(id: "w", name: "Morning run", distanceMeters: 5_069, createdAt: now - 3_600)),
            .note(Note(id: "n", name: "Groceries", noteType: "text", updatedAt: now - 7_200, dek: nil),
                  name: "Groceries", preview: "Lime\nCoconut\nBowl\nMango"),
            .photos([]),
        ])
        store.stats = StatSummary(mediaCount: 17_283, workoutCount: 200, noteCount: 278, contactsCount: 49)
        store.syncStatus = DeviceSyncStatus(status: "synced", error: nil, updatedAt: now - 120)
        return store
    }

    /// Previews don't hit the network.
    var isPreview = false
    #endif

    /// Recents and counts. Keeps what's on screen if a refresh fails.
    func load() async {
        #if DEBUG
        if isPreview { return }
        #endif
        async let recents: Void = loadRecents()
        async let stats: Void = loadStats()
        _ = await (recents, stats)
    }

    /// Refreshes the sync status every 4 seconds until the task is cancelled.
    func pollSyncStatus() async {
        #if DEBUG
        if isPreview { return }
        #endif
        while !Task.isCancelled {
            if let status = try? await api.syncStatus() {
                syncStatus = status
            }
            try? await Task.sleep(for: .seconds(4))
        }
    }

    private func loadStats() async {
        if let stats = try? await api.statSummary() {
            self.stats = stats
        }
    }

    private func loadRecents() async {
        do {
            let response = try await api.recents()

            var noteName = ""
            var notePreview: String?
            if let note = response.lastNote {
                noteName = await vault.decryptField(note.name, dek: note.dek)
                if let content = response.lastNoteContent, let text = content.textContent {
                    notePreview = HomeFormatting.notePreview(await vault.decryptField(text, dek: content.dek))
                }
            }

            let items: [RecentItem] = [
                .photos(response.photos),
                .workout(response.lastWorkout),
                .note(response.lastNote, name: noteName, preview: notePreview),
            ]
            // Stable sort: ties (e.g. all empty) keep Photos, Workouts, Notes order.
            recents = .loaded(items.enumerated()
                .sorted { ($0.element.date, -$0.offset) > ($1.element.date, -$1.offset) }
                .map(\.element))
        } catch {
            if case .loaded = recents { return }
            recents = .failed
        }
    }
}
