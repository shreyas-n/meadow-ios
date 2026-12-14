//
//  LocationSharingPage.swift
//  MeadowHub
//
//  meadow-web's /app/device/location-sharing: favorite contacts can see the
//  Meadow's location at meadow.so/find.
//

import SwiftUI

struct SharingContact: Identifiable, Equatable {
    let id: String
    let name: String
    let initials: String
    let color: Color
    let hasPhoto: Bool
    let isFavorite: Bool
}

@Observable
final class LocationSharingStore {
    enum State: Equatable {
        case loading
        case failed
        case loaded([SharingContact])
    }

    private(set) var state: State = .loading
    var selected: Set<String> = []
    private(set) var isDirty = false
    private(set) var isSaving = false
    private(set) var didSave = false
    private(set) var saveError: String?
    private(set) var photos: [String: UIImage] = [:]

    private let api: MeadowAPI
    private let vault: MediaVault

    init(api: MeadowAPI, vault: MediaVault) {
        self.api = api
        self.vault = vault
    }

    #if DEBUG
    private var isPreview = false

    static func preview(api: MeadowAPI, vault: MediaVault) -> LocationSharingStore {
        let store = LocationSharingStore(api: api, vault: vault)
        store.isPreview = true
        let contacts = [
            SharingContact(id: "1", name: "Daniel Khorrami", initials: "DK", color: Color.Meadow.orange, hasPhoto: false, isFavorite: true),
            SharingContact(id: "2", name: "Aanya Khaira", initials: "AK", color: Color.Meadow.blue, hasPhoto: false, isFavorite: false),
            SharingContact(id: "3", name: "Padre", initials: "P", color: Color.Meadow.red, hasPhoto: false, isFavorite: false),
        ]
        store.state = .loaded(contacts)
        store.selected = ["1"]
        return store
    }
    #endif

    func load() async {
        #if DEBUG
        if isPreview { return }
        #endif
        do {
            let raw = try await api.allContacts()
            var contacts: [SharingContact] = []
            for contact in raw {
                let first = await vault.decryptField(contact.firstName, dek: contact.dek)
                let last: String? = if let lastName = contact.lastName { await vault.decryptField(lastName, dek: contact.dek) } else { nil }
                let parts = [first, last].compactMap { $0 }.filter { !$0.isEmpty }
                contacts.append(SharingContact(
                    id: contact.id,
                    name: parts.joined(separator: " "),
                    initials: parts.compactMap(\.first).map { String($0).uppercased() }.joined().nonEmpty ?? "?",
                    color: contact.favoriteColor.flatMap(Color.init(cssHex:)) ?? Color(hex: 0x737373),
                    hasPhoto: contact.mediaStorageKey != nil,
                    isFavorite: contact.favorite
                ))
            }
            selected = Set(contacts.filter(\.isFavorite).map(\.id))
            state = .loaded(contacts)
            await loadPhotos(contacts.filter(\.hasPhoto))
        } catch {
            state = .failed
        }
    }

    func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        isDirty = true
        didSave = false
    }

    func save() async {
        isSaving = true
        saveError = nil
        do {
            #if DEBUG
            if !isPreview { try await api.updateFavoriteContacts(Array(selected)) }
            #else
            try await api.updateFavoriteContacts(Array(selected))
            #endif
            isDirty = false
            didSave = true
        } catch {
            saveError = error.localizedDescription
        }
        isSaving = false
    }

    /// Contact photos are plain JPEGs (the web caches them the same way).
    private func loadPhotos(_ contacts: [SharingContact]) async {
        await withTaskGroup(of: (String, UIImage?).self) { group in
            for contact in contacts {
                group.addTask { [api] in
                    guard let url = try? await api.contactPhotoURL(contactId: contact.id),
                          let (data, _) = try? await URLSession.shared.data(from: url)
                    else { return (contact.id, nil) }
                    return (contact.id, UIImage(data: data))
                }
            }
            for await (id, image) in group {
                if let image { photos[id] = image }
            }
        }
    }
}

struct LocationSharingPage: View {
    @State private var store: LocationSharingStore

    init(session: SessionStore) {
        _store = State(initialValue: LocationSharingStore(api: session.api, vault: session.vault))
    }

    init(store: LocationSharingStore) {
        _store = State(initialValue: store)
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("Contacts you pick will be able to see your Meadow’s location at \(Text("www.meadow.so/find").font(.subheadline.weight(.semibold)))")
                .meadowFont(.footnote1)
                .foregroundStyle(Color.Meadow.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.bottom, 8)

            list
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.Meadow.surface, in: .rect(cornerRadius: 16))
                .clipShape(.rect(cornerRadius: 16))

            if let error = store.saveError { MeadowErrorText(error) }
            Button(store.didSave ? "Saved" : "Save") { Task { await store.save() } }
                .meadowStyle(.success, isLoading: store.isSaving)
                .disabled(!store.isDirty)
        }
        .padding([.horizontal, .bottom], 16)
        .meadowPageChrome(title: "Location sharing")
        .task { await store.load() }
    }

    @ViewBuilder
    private var list: some View {
        switch store.state {
        case .loading:
            ProgressView()
        case .failed:
            Text("Could not load contacts, please try again.")
                .meadowFont(.footnote1)
                .foregroundStyle(Color.Meadow.textSecondary)
                .padding(24)
        case .loaded(let contacts) where contacts.isEmpty:
            Text("Add contacts on your Meadow to share your location with them.")
                .meadowFont(.footnote1)
                .foregroundStyle(Color.Meadow.textSecondary)
                .multilineTextAlignment(.center)
                .padding(24)
        case .loaded(let contacts):
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(contacts.enumerated()), id: \.element.id) { index, contact in
                        if index > 0 { MeadowPanelDivider(leadingInset: 72) }
                        row(contact)
                    }
                }
            }
        }
    }

    private func row(_ contact: SharingContact) -> some View {
        let isOn = store.selected.contains(contact.id)
        return Button {
            store.toggle(contact.id)
        } label: {
            HStack(spacing: 16) {
                ContactAvatar(contact: contact, photo: store.photos[contact.id])
                Text(contact.name)
                    .meadowFont(.bodyRegular)
                    .foregroundStyle(Color.Meadow.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                FavoriteCircle(isOn: isOn)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 76)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct ContactAvatar: View {
    let contact: SharingContact
    let photo: UIImage?

    var body: some View {
        Circle()
            .fill(photo == nil && contact.hasPhoto ? Color.Meadow.neutral200 : contact.color)
            .overlay {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else if !contact.hasPhoto {
                    Text(contact.initials)
                        .meadowFont(.title3)
                        .foregroundStyle(Color.Meadow.neutral50)
                        .minimumScaleFactor(0.6)
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(.circle)
            .accessibilityHidden(true)
    }
}

/// The orange star circle from ContactLocationSharingRow.
private struct FavoriteCircle: View {
    let isOn: Bool

    var body: some View {
        Circle()
            .strokeBorder(isOn ? Color.Meadow.orange : Color.Meadow.neutral400, lineWidth: 1)
            .background(Circle().fill(isOn ? Color.Meadow.orange : .clear))
            .overlay {
                if isOn {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.Meadow.neutral50)
                }
            }
            .frame(width: 24, height: 24)
            .animation(.easeOut(duration: 0.15), value: isOn)
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

extension Color {
    /// "#F4A820" or "F4A820".
    init?(cssHex: String) {
        let hex = cssHex.hasPrefix("#") ? String(cssHex.dropFirst()) : cssHex
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(hex: value)
    }
}

#Preview {
    let session = SessionStore()
    NavigationStack {
        LocationSharingPage(store: .preview(api: session.api, vault: session.vault))
    }
}
