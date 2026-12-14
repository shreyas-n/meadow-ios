//
//  HomeView.swift
//  MeadowHub
//
//  The logged-in root, matching meadow-web's /app (Figma "Root - New Content"):
//  sync status up top, a Recent carousel and the "Your stuff" counts.
//

import SwiftUI

struct HomeView: View {
    let user: User

    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.scenePhase) private var scenePhase

    @State private var store: HomeStore
    @State private var isScrolled = false
    @State private var syncDetails: DeviceSyncStatus?
    @State private var photosToSave: [MediaItem]?
    /// Recent cards are square: 82% of the screen width (so the next one peeks in), at most 360pt.
    @State private var recentCardSide: CGFloat = 320

    init(user: User, session: SessionStore) {
        self.user = user
        _store = State(initialValue: HomeStore(api: session.api, vault: session.vault))
    }

    init(user: User, store: HomeStore) {
        self.user = user
        _store = State(initialValue: store)
    }

    var body: some View {
        VStack(spacing: 0) {
            header(store)
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    recentSection(store)
                    yourStuffSection(store)
                }
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 0 } action: { _, scrolled in
                isScrolled = scrolled
            }
            .refreshable { await store.load() }
        }
        .background(Color.Meadow.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        // Reload when the app comes back, like the web's revalidate-on-focus.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            // The account page's plan and Strava rows load alongside, so
            // Account and Membership open without a spinner.
            async let account: Void = session.account.load()
            await store.load()
            await account
        }
        // Sync status every 4 seconds while the app is open.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await store.pollSyncStatus()
        }
        .sheet(item: $syncDetails) { status in
            SyncStatusSheet(status: status)
        }
        .sheet(isPresented: Binding(get: { photosToSave != nil }, set: { if !$0 { photosToSave = nil } })) {
            SavePhotosSheet(initialItems: photosToSave ?? [], api: session.api, vault: session.vault)
        }
    }

    // MARK: Header

    private func header(_ store: HomeStore) -> some View {
        HStack {
            Button {
                flow.push(.device)
            } label: {
                Image("DeviceButton")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Your Meadow")

            Spacer(minLength: 8)

            VStack(spacing: 6) {
                Image("MeadowWordmark")
                    .accessibilityLabel("Meadow")
                Button {
                    syncDetails = store.syncStatus
                } label: {
                    HStack(spacing: 4) {
                        if let status = store.syncStatus {
                            // Re-render each minute so "Synced 5:32 PM" / "3 minutes ago" stays current.
                            TimelineView(.everyMinute) { context in
                                Text(HomeFormatting.syncCaption(status, now: context.date))
                            }
                            Image(systemName: "info.circle")
                                .font(.system(size: 13))
                        }
                    }
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.neutral600)
                    .frame(minHeight: 17)
                }
                .buttonStyle(.plain)
                .disabled(store.syncStatus == nil)
            }

            Spacer(minLength: 8)

            Button {
                flow.push(.account)
            } label: {
                Image(systemName: "person.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.Meadow.neutral900)
                    .frame(width: 52, height: 52)
                    .background(Color.Meadow.neutral200, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Account")
        }
        .padding(16)
        .background(Color.Meadow.background)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.Meadow.neutral300)
                .frame(height: 1)
                .opacity(isScrolled ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: isScrolled)
        }
    }

    // MARK: Recent

    private func recentSection(_ store: HomeStore) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Recent")

            ScrollView(.horizontal) {
                LazyHStack(spacing: 16) {
                    switch store.recents {
                    case .loading:
                        ForEach(0..<3, id: \.self) { _ in recentCard { RecentLoadingCard() } }
                    case .failed:
                        ForEach(0..<3, id: \.self) { _ in recentCard { Color.Meadow.neutral200 } }
                    case .loaded(let items):
                        ForEach(items) { item in
                            recentCard { recentContent(item, store: store) }
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                recentCardSide = min((width * 0.82).rounded(), 360)
            }
        }
    }

    private func recentCard(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(width: recentCardSide, height: recentCardSide)
            .clipShape(.rect(cornerRadius: 28))
    }

    /// The whole card opens its page.
    private func recentContent(_ item: RecentItem, store: HomeStore) -> some View {
        Button {
            switch item {
            case .photos: flow.push(.photos)
            case .workout(let workout?): flow.push(.workout(id: workout.id))
            case .workout: flow.push(.fitness)
            case .note(let note?, _, _): flow.push(.note(id: note.id))
            case .note: flow.push(.notes)
            }
        } label: {
            switch item {
            case .photos(let photos) where !photos.isEmpty:
                RecentPhotosCard(photos: photos, vault: store.vault) { photosToSave = photos }
            case .photos:
                RecentEmptyCard(icon: "IconPhotos", caption: "No photos yet")
            case .workout(let workout?):
                RecentWorkoutCard(workout: workout, api: store.api)
            case .workout:
                RecentEmptyCard(icon: "IconFitness", caption: "No workouts yet")
            case .note(let note?, let name, let preview):
                RecentNoteCard(note: note, name: name, preview: preview)
            case .note:
                RecentEmptyCard(icon: "IconNotes", caption: "No notes yet")
            }
        }
        .buttonStyle(.pressOverlay)
    }

    // MARK: Your stuff

    private func yourStuffSection(_ store: HomeStore) -> some View {
        let stats = store.stats
        let caption = { (count: Int?, single: String, plural: String) in
            count.map { HomeFormatting.pluralize($0, single, plural) } ?? " "
        }

        return VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Your stuff")

            Grid(horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    Button { flow.push(.photos) } label: {
                        StuffTile(title: "Photos", caption: caption(stats?.mediaCount, "item", "items"),
                                  color: Color.Meadow.red, icon: "IconPhotos")
                    }
                    .buttonStyle(.pressOverlay)
                    Button { flow.push(.fitness) } label: {
                        StuffTile(title: "Fitness", caption: caption(stats?.workoutCount, "workout", "workouts"),
                                  color: Color.Meadow.blue, icon: "IconFitness")
                    }
                    .buttonStyle(.pressOverlay)
                }
                GridRow {
                    Button { flow.push(.notes) } label: {
                        StuffTile(title: "Notes", caption: caption(stats?.noteCount, "item", "items"),
                                  color: Color.Meadow.orangeDark, icon: "IconNotes")
                    }
                    .buttonStyle(.pressOverlay)
                    Button { flow.push(.contacts) } label: {
                        StuffTile(title: "Phone", caption: caption(stats?.contactsCount, "contact", "contacts"),
                                  color: Color.Meadow.green, icon: "IconPhone")
                    }
                    .buttonStyle(.pressOverlay)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .meadowFont(.title2)
            .foregroundStyle(Color.Meadow.neutral900)
            .padding(.horizontal, 16)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A square "Your stuff" tile: name and count on the brand color, icon in a light well.
private struct StuffTile: View {
    let title: String
    let caption: String
    let color: Color
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).meadowFont(.title2)
                Text(caption).meadowFont(.bodyRegular)
            }
            .lineLimit(1)
            .foregroundStyle(Color.Meadow.neutral50)
            .padding(16)

            Spacer(minLength: 0)

            Image(icon)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Color.Meadow.neutral50, in: .rect(cornerRadius: 20))
                .padding(8)
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fit)
        .background(color, in: .rect(cornerRadius: 28))
        .accessibilityElement(children: .combine)
    }
}

/// Tapping the sync caption (meadow-web's SyncStatusModal).
private struct SyncStatusSheet: View {
    let status: DeviceSyncStatus

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let details = HomeFormatting.syncDetails(status)

        VStack(spacing: 24) {
            Text(details.title)
                .meadowFont(.title2)
                .foregroundStyle(Color.Meadow.textPrimary)
            Text(details.caption)
                .meadowFont(.bodyRegular)
                .foregroundStyle(Color.Meadow.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            Button("Got it") { dismiss() }
                .buttonStyle(MeadowButtonStyle(kind: .tertiary, tertiaryColor: Color.Meadow.textPrimary))
                .background(Color.Meadow.neutral200, in: .rect(cornerRadius: 12))
        }
        .padding(.horizontal, 16)
        .padding(.top, 32)
        .padding(.bottom, 16)
        .presentationDetents([.height(280)])
        .presentationBackground(Color.Meadow.background)
    }
}

extension DeviceSyncStatus: Identifiable {
    var id: String { "\(status)-\(updatedAt)" }
}

#Preview {
    let session = SessionStore()
    HomeView(user: User(id: 1, email: "shrey@meadow.so", name: "Shrey"),
             store: .preview(api: session.api, vault: session.vault))
        .environment(session)
        .environment(OnboardingFlow())
}
