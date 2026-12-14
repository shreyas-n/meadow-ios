//
//  NotesListPage.swift
//  MeadowHub
//
//  meadow-web's /app/notes (Figma "Notes"): text and voice notes by day, and
//  the orange pencil for a new note.
//

import SwiftUI

struct NotesListPage: View {
    let store: NotesStore
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        content
            .meadowPageChrome(title: "Notes")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        flow.push(.note(id: nil))
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color.Meadow.neutral50)
                            .frame(width: 40, height: 40)
                            .background(Color.Meadow.orange, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New note")
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .task { await store.refresh() }
            .refreshable { await store.refresh() }
    }

    @ViewBuilder
    private var content: some View {
        switch store.listState {
        case .idle where store.items.isEmpty, .loading where store.items.isEmpty:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message) where store.items.isEmpty:
            MeadowErrorText(message).padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            if store.items.isEmpty {
                Text("You don’t have any notes yet!")
                    .meadowFont(.bodyRegular)
                    .foregroundStyle(Color.Meadow.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 40) {
                ForEach(sections, id: \.title) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(section.title)
                            .meadowFont(.bodyMedium)
                            .foregroundStyle(Color.Meadow.textPrimary)
                        MeadowPanel {
                            ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 { MeadowPanelDivider(leadingInset: 52) }
                                NoteRow(item: item) { flow.push(.note(id: item.id)) }
                                    .onAppear {
                                        if item.id == store.items.last?.id { Task { await store.loadMore() } }
                                    }
                            }
                        }
                    }
                }
                if store.hasMore {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(16)
        }
    }

    /// Consecutive notes from the same day share a card.
    private var sections: [(title: String, items: [NoteItem])] {
        var result: [(title: String, items: [NoteItem])] = []
        for item in store.items {
            let title = NoteFormatting.section(item.createdAt)
            if result.last?.title == title {
                result[result.count - 1].items.append(item)
            } else {
                result.append((title, [item]))
            }
        }
        return result
    }
}

private struct NoteRow: View {
    let item: NoteItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: item.isAudio ? "mic.fill" : "note.text")
                    .font(.system(size: 17))
                    .foregroundStyle(Color.Meadow.textPrimary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name.isEmpty ? "Untitled" : item.name)
                        .meadowFont(.bodyRegular)
                        .foregroundStyle(Color.Meadow.textPrimary)
                    Text(caption)
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.textSecondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 76)
            .contentShape(.rect)
        }
        .buttonStyle(NoteRowStyle())
    }

    private var caption: String {
        if item.isAudio { return NoteFormatting.duration(item.durationMS ?? 0) }
        return item.preview ?? "Text note"
    }
}

private struct NoteRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.Meadow.neutral100Pressed : .clear)
    }
}

#Preview {
    let session = SessionStore()
    NavigationStack {
        NotesListPage(store: .preview(api: session.api, vault: session.vault))
    }
    .environment(OnboardingFlow())
}
