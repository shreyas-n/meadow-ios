//
//  NoteDetailPage.swift
//  MeadowHub
//
//  A note (Figma "Enter title" … "Alicia Keys girl on fire"): the title edits
//  in place, text notes save a second after typing stops (cloud icon shows
//  saving / saved / failed), voice notes play with their waveform.
//

import SwiftUI

struct NoteDetailPage: View {
    let store: NotesStore

    @Environment(\.dismiss) private var dismiss
    @State private var noteId: String?
    @State private var item: NoteItem?
    @State private var content: NoteContent?
    @State private var isLoading: Bool
    @State private var loadError: String?

    @State private var title = ""
    @State private var text = ""
    @State private var savedTitle = ""
    @State private var savedText = ""
    @State private var saveState: SaveState = .idle
    @State private var saveTask: Task<Void, Never>?
    @State private var confirmsDelete = false
    @State private var deleteError: String?
    @State private var audioFile: URL?
    @FocusState private var focus: Field?

    enum SaveState: Equatable {
        case idle
        case saving
        case saved
        case failed(String)
    }

    private enum Field { case title, body }

    /// `noteId` nil starts a new text note; it's created on the first edit.
    init(noteId: String?, store: NotesStore) {
        self.store = store
        _noteId = State(initialValue: noteId)
        _isLoading = State(initialValue: noteId != nil)
        if let noteId, let item = store.item(id: noteId) {
            _item = State(initialValue: item)
            _title = State(initialValue: item.name)
            _savedTitle = State(initialValue: item.name)
        }
    }

    private var isAudio: Bool { item?.isAudio ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if isLoading {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 96)
                Spacer()
            } else if let loadError {
                Text(loadError)
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 96)
                Spacer()
            } else if isAudio, let item {
                NoteAudioPlayer(item: item, content: content, store: store) { audioFile = $0 }
            } else {
                editor
            }
        }
        .meadowPageChrome()
        .toolbar { toolbar }
        .task { await load() }
        .onChange(of: title) { scheduleSave() }
        .onChange(of: text) { scheduleSave() }
        .onDisappear { saveNow() }
        .alert("Are you sure?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) { Task { await delete() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You’re about to delete your note ‘\(displayTitle)’.")
        }
        .alert("Could not delete", isPresented: .constant(deleteError != nil)) {
            Button("OK") { deleteError = nil }
        } message: {
            Text(deleteError ?? "")
        }
    }

    private var displayTitle: String { title.isEmpty ? "Untitled" : title }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                TextField("Enter title", text: $title, axis: .vertical)
                    .meadowFont(.title1)
                    .foregroundStyle(Color.Meadow.textPrimary)
                    .lineLimit(1...3)
                    .focused($focus, equals: .title)
                    .submitLabel(.next)
                    .onSubmit { if !isAudio { focus = .body } }
                    .disabled(isLoading || loadError != nil)
                saveIndicator
            }
            Text(dateLine)
                .meadowFont(.bodyRegular)
                .foregroundStyle(Color.Meadow.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 24)
    }

    private var dateLine: String {
        let created = item?.createdAt ?? Date.now.timeIntervalSince1970
        var line = NoteFormatting.date(created)
        if isAudio, let ms = item?.durationMS, ms > 0 { line += " - \(NoteFormatting.spokenDuration(ms))" }
        return line
    }

    @ViewBuilder
    private var saveIndicator: some View {
        switch saveState {
        case .idle:
            EmptyView()
        case .saving:
            Image(systemName: "icloud.and.arrow.up")
                .foregroundStyle(Color.Meadow.textSecondary)
                .symbolEffect(.pulse)
                .accessibilityLabel("Saving")
        case .saved:
            Image(systemName: "checkmark.icloud")
                .foregroundStyle(Color.Meadow.green)
                .accessibilityLabel("Saved")
        case .failed:
            Button {
                saveNow()
            } label: {
                HStack(spacing: 6) {
                    Text("Tap to retry").meadowFont(.footnote1)
                    Image(systemName: "xmark.icloud")
                }
                .foregroundStyle(Color.Meadow.red)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Couldn’t save. Tap to retry")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if shareItem != nil || isAudio {
                Group {
                    if let audioFile {
                        ShareLink(item: audioFile, preview: SharePreview(displayTitle)) { shareIcon }
                    } else if let shareItem {
                        ShareLink(item: shareItem, subject: Text(displayTitle)) { shareIcon }
                    } else {
                        shareIcon.opacity(0.5)
                    }
                }
                .accessibilityLabel("Share")
            }
            Button {
                confirmsDelete = true
            } label: {
                Image(systemName: "trash")
            }
            .accessibilityLabel("Delete")
            .disabled(noteId == nil)
        }
    }

    private var shareIcon: some View {
        Image(systemName: "square.and.arrow.up")
            .foregroundStyle(Color.Meadow.neutral50)
            .frame(width: 36, height: 36)
            .background(Color.Meadow.blue, in: .circle)
    }

    /// Text notes share as "Title\n\nText".
    private var shareItem: String? {
        guard !isAudio, !text.isEmpty || !title.isEmpty else { return nil }
        return title.isEmpty ? text : "\(title)\n\n\(text)"
    }

    // MARK: Text

    private var editor: some View {
        TextEditor(text: $text)
            .meadowFont(.bodyRegular)
            .foregroundStyle(Color.Meadow.textPrimary)
            .scrollContentBackground(.hidden)
            .focused($focus, equals: .body)
            .padding(.horizontal, 11)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Start typing here.")
                        .meadowFont(.bodyRegular)
                        .foregroundStyle(Color.Meadow.textSecondary)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                }
            }
    }

    // MARK: Loading and saving

    private func load() async {
        guard let noteId else {
            focus = .title
            return
        }
        do {
            let (loaded, loadedText, loadedContent) = try await store.load(id: noteId)
            item = loaded
            content = loadedContent
            if title == savedTitle { title = loaded.name }
            savedTitle = loaded.name
            if let loadedText {
                text = loadedText
                savedText = loadedText
            }
            saveState = .idle
        } catch {
            if item == nil || !(item?.isAudio ?? false) {
                loadError = "Could not load your note content. Please try again."
            }
        }
        isLoading = false
    }

    private var hasChanges: Bool { title != savedTitle || (!isAudio && text != savedText) }

    /// Like the web: save a second after the last keystroke.
    private func scheduleSave() {
        guard !isLoading, hasChanges else { return }
        saveTask?.cancel()
        saveState = .saving
        saveTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await save()
        }
    }

    /// Leaving the page or tapping retry: save right away.
    private func saveNow() {
        saveTask?.cancel()
        guard hasChanges else { return }
        saveTask = Task { await save() }
    }

    private func save() async {
        let title = title, text = text
        // Nothing typed into a new note: don't create an empty one.
        if noteId == nil && title.isEmpty && text.isEmpty {
            saveState = .idle
            return
        }
        saveState = .saving
        do {
            if let noteId {
                if title != savedTitle {
                    try await store.rename(id: noteId, to: title.isEmpty ? "Untitled" : title)
                    savedTitle = title
                }
                if !isAudio && text != savedText {
                    try await store.updateText(id: noteId, text: text)
                    savedText = text
                }
            } else {
                let created = try await store.create(name: title.isEmpty ? "Untitled" : title, text: text)
                noteId = created.id
                item = created
                savedTitle = title
                savedText = text
            }
            guard !Task.isCancelled else { return }
            if hasChanges {
                // More typing happened meanwhile.
                scheduleSave()
            } else {
                saveState = .saved
                try? await Task.sleep(for: .seconds(3))
                if saveState == .saved && !hasChanges { saveState = .idle }
            }
        } catch {
            saveState = .failed(error.localizedDescription)
        }
    }

    private func delete() async {
        guard let noteId else { return }
        saveTask?.cancel()
        do {
            try await store.delete(id: noteId)
            savedTitle = title
            savedText = text
            dismiss()
        } catch {
            deleteError = "Could not process your deletion. Please try again."
        }
    }
}

#Preview("New note") {
    let session = SessionStore()
    NavigationStack {
        NoteDetailPage(noteId: nil, store: .preview(api: session.api, vault: session.vault))
    }
}
