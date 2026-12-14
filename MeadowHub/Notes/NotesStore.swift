//
//  NotesStore.swift
//  MeadowHub
//
//  The user's notes, decrypted, shared by the list and the note pages so an
//  edit shows up in the list right away. Writes use a new DEK each time, like
//  meadow-web's api/notes.ts.
//

import Foundation

struct NoteItem: Identifiable, Hashable {
    let id: String
    var name: String
    var isAudio: Bool
    var createdAt: Double
    var durationMS: Double?
    /// Text notes: the start of the text, already shortened for the list.
    var preview: String?
    /// The raw note, for anything else the page needs.
    var note: Note
}

@Observable
final class NotesStore {
    enum ListState: Equatable {
        case idle
        case loading
        case failed(String)
        case loaded
    }

    private(set) var items: [NoteItem] = []
    private(set) var listState: ListState = .idle
    private(set) var hasMore = false
    private var cursor: String?
    private var isLoadingMore = false

    let api: MeadowAPI
    let vault: MediaVault

    init(api: MeadowAPI, vault: MediaVault) {
        self.api = api
        self.vault = vault
    }

    #if DEBUG
    private(set) var isPreview = false

    static func preview(api: MeadowAPI, vault: MediaVault) -> NotesStore {
        let store = NotesStore(api: api, vault: vault)
        store.isPreview = true
        let now = Date.now.timeIntervalSince1970
        func item(_ id: String, _ name: String, audio: Bool, ago: Double, preview: String? = nil) -> NoteItem {
            NoteItem(id: id, name: name, isAudio: audio, createdAt: now - ago, durationMS: audio ? 202_000 : nil, preview: preview,
                     note: Note(id: id, name: name, noteType: audio ? "audio" : "text", updatedAt: now - ago, dek: nil, createdAt: now - ago))
        }
        store.items = [
            item("1", "Alicia keys girl on fire cover", audio: true, ago: 600),
            item("2", "Grocery list", audio: false, ago: 1_800, preview: "Kale, Banana, Frozen berries, Apple sauce, Pudding"),
            item("3", "Untitled", audio: true, ago: 3_600),
            item("4", "Grocery list", audio: false, ago: 86_400 + 3_600, preview: "Kale, Banana, Frozen berries, Apple sauce, Pudding"),
            item("5", "Untitled", audio: true, ago: 86_400 + 7_200),
        ]
        store.listState = .loaded
        return store
    }
    #endif

    func item(id: String) -> NoteItem? { items.first { $0.id == id } }

    // MARK: Loading

    func refresh() async {
        #if DEBUG
        if isPreview { return }
        #endif
        if items.isEmpty { listState = .loading }
        do {
            let page = try await api.notes(cursor: nil)
            items = await decrypt(page)
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil
            listState = .loaded
        } catch {
            if items.isEmpty { listState = .failed(error.localizedDescription) }
        }
    }

    func loadMore() async {
        guard hasMore, !isLoadingMore, let cursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        guard let page = try? await api.notes(cursor: cursor) else { return }
        let known = Set(items.map(\.id))
        items += await decrypt(page).filter { !known.contains($0.id) }
        self.cursor = page.nextCursor
        hasMore = page.nextCursor != nil
    }

    /// The note and its text (nil for voice notes), freshly from the server.
    func load(id: String) async throws -> (NoteItem, text: String?, content: NoteContent?) {
        #if DEBUG
        if isPreview, let item = item(id: id) {
            return (item, item.isAudio ? nil : "For the week\n- [ ] Kale\n- [x] Banana\n- [ ] Frozen berries\n  - Blueberries\n  - Mango\n- Apple sauce\nThat's it", nil)
        }
        #endif
        let response = try await api.note(id: id)
        let item = await decrypt(response.note, content: response.content)
        upsert(item)
        let text: String? = if !response.note.isAudio, let content = response.content {
            await vault.decryptField(content.textContent ?? "", dek: content.dek)
        } else { nil }
        return (item, text, response.content)
    }

    // MARK: Writing

    /// A new text note. Fields are encrypted with one fresh DEK.
    func create(name: String, text: String) async throws -> NoteItem {
        let (dek, dekData) = try await vault.newDEK()
        let response = try await api.createTextNote(
            name: try MeadowCrypto.encryptField(name, dek: dek),
            textContent: try MeadowCrypto.encryptField(text, dek: dek),
            preview: try MeadowCrypto.encryptField(String(text.prefix(40)), dek: dek),
            dekData: dekData
        )
        let item = await decrypt(response.note, content: response.content)
        items.insert(item, at: 0)
        return item
    }

    func rename(id: String, to name: String) async throws {
        #if DEBUG
        if isPreview { try await Task.sleep(for: .seconds(2)); return }
        #endif
        let (dek, dekData) = try await vault.newDEK()
        let response = try await api.renameNote(id: id, name: try MeadowCrypto.encryptField(name, dek: dek), dekData: dekData)
        var item = await decrypt(response.note, content: nil)
        item.preview = self.item(id: id)?.preview
        upsert(item)
    }

    func updateText(id: String, text: String) async throws {
        #if DEBUG
        if isPreview { try await Task.sleep(for: .seconds(2)); return }
        #endif
        let (dek, dekData) = try await vault.newDEK()
        let response = try await api.updateNoteText(
            id: id,
            textContent: try MeadowCrypto.encryptField(text, dek: dek),
            preview: try MeadowCrypto.encryptField(String(text.prefix(40)), dek: dek),
            dekData: dekData
        )
        upsert(await decrypt(response.note, content: response.content))
    }

    func delete(id: String) async throws {
        try await api.deleteNote(id: id)
        items.removeAll { $0.id == id }
    }

    func reset() {
        items = []
        cursor = nil
        hasMore = false
        listState = .idle
    }

    // MARK: Decrypting

    private func upsert(_ item: NoteItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.insert(item, at: 0)
        }
    }

    private func decrypt(_ page: NotesPage) async -> [NoteItem] {
        var result: [NoteItem] = []
        for note in page.notes {
            result.append(await decrypt(note, content: page.contents[note.id]))
        }
        return result
    }

    private func decrypt(_ note: Note, content: NoteContent?) async -> NoteItem {
        let name = await vault.decryptField(note.name, dek: note.dek)
        var preview: String?
        if !note.isAudio, let content {
            if let encrypted = content.textContentPreview ?? content.textContent {
                let text = await vault.decryptField(encrypted, dek: content.dek)
                preview = text.isEmpty ? nil : HomeFormatting.notePreview(text)
            }
        }
        return NoteItem(
            id: note.id, name: name, isAudio: note.isAudio,
            createdAt: note.createdAt ?? note.updatedAt, durationMS: note.audioDurationMS,
            preview: preview, note: note
        )
    }
}

enum NoteFormatting {
    /// "3:22", "1:02:03" (meadow-web's msToDuration).
    static func duration(_ ms: Double) -> String {
        let total = Int(ms / 1000)
        let hours = total / 3600, minutes = (total % 3600) / 60, seconds = total % 60
        return hours > 0
            ? "\(hours):\(String(format: "%02d", minutes)):\(String(format: "%02d", seconds))"
            : "\(minutes):\(String(format: "%02d", seconds))"
    }

    /// "21 sec", "3 min 22 sec" for the note page's date line.
    static func spokenDuration(_ ms: Double) -> String {
        let total = Int((ms / 1000).rounded())
        if total < 60 { return "\(total) sec" }
        let minutes = total / 60, seconds = total % 60
        return seconds == 0 ? "\(minutes) min" : "\(minutes) min \(seconds) sec"
    }

    /// "Today", or "Mar 17, 2024".
    static func date(_ seconds: Double, now: Date = .now) -> String {
        let date = Date(timeIntervalSince1970: seconds)
        if Calendar.current.isDate(date, inSameDayAs: now) { return "Today" }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// List sections: "Today", "Yesterday", then the web's timestamps.
    static func section(_ seconds: Double, now: Date = .now) -> String {
        let date = Date(timeIntervalSince1970: seconds)
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(.dateTime.weekday(.wide).month(.wide).day())
        }
        return date.formatted(.dateTime.month(.wide).day().year())
    }
}
