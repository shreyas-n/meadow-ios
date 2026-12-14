//
//  ContactsStore.swift
//  MeadowHub
//
//  The Meadow's contacts (meadow-web's ContactsContext): decrypted pages in
//  the Meadow's order, photos cached by their storage key, and saving,
//  deleting and reordering.
//

import UIKit

@Observable
final class ContactsStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    private(set) var items: [ContactItem] = []
    private(set) var state: LoadState = .idle
    private(set) var nextCursor: String?
    private(set) var loadMoreFailed = false
    private var isLoadingMore = false

    let api: MeadowAPI
    let vault: MediaVault

    private let photos = NSCache<NSString, UIImage>()
    private let photoFolder: URL

    init(api: MeadowAPI, vault: MediaVault) {
        self.api = api
        self.vault = vault
        photoFolder = URL.cachesDirectory.appending(path: "contact-photos", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: photoFolder, withIntermediateDirectories: true)
    }

    var hasMore: Bool { nextCursor != nil }

    func item(id: String) -> ContactItem? { items.first { $0.id == id } }

    // MARK: Loading

    func refresh() async {
        if items.isEmpty { state = .loading }
        do {
            let page = try await api.contacts(after: nil)
            items = await decrypt(page.contacts)
            nextCursor = page.nextCursor
            loadMoreFailed = false
            state = .loaded
        } catch {
            if items.isEmpty { state = .failed }
        }
    }

    func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            // The last loaded contact always exists, unlike a stored cursor that may have been deleted.
            let page = try await api.contacts(after: items.last?.id)
            append(await decrypt(page.contacts))
            nextCursor = page.nextCursor
        } catch {
            loadMoreFailed = true
        }
    }

    func retryLoadMore() async {
        loadMoreFailed = false
        await loadMore()
    }

    /// Everything, before reordering (the order covers every contact).
    func loadAll() async throws {
        while hasMore {
            let page = try await api.contacts(after: items.last?.id)
            append(await decrypt(page.contacts))
            nextCursor = page.nextCursor
        }
    }

    private func append(_ contacts: [ContactItem]) {
        let known = Set(items.map(\.id))
        items += contacts.filter { !known.contains($0.id) }
    }

    // MARK: Saving

    /// Creates (existing == nil) or updates a contact. A new photo is
    /// uploaded first; names and numbers are encrypted with a fresh DEK.
    @discardableResult
    func save(_ form: ContactForm, existing: ContactItem?, photo: UIImage?) async throws -> ContactItem {
        var objectKey: String?
        var photoJPEG: Data?
        if let photo {
            let jpeg = Self.avatarJPEG(photo)
            let link = try await api.contactPhotoUploadURL()
            guard let url = URL(string: link.uploadURL) else { throw APIError.decoding }
            try await api.uploadToURL(jpeg, to: url, contentType: "image/jpeg")
            objectKey = link.objectKey
            photoJPEG = jpeg
        }

        let (dek, dekData) = try await vault.newDEK()
        let (first, last) = form.splitName
        var numbers: [ContactBody.PhoneNumber] = []
        for (position, entry) in form.numbersToSave.enumerated() {
            let normalized = PhoneFormatting.normalized(entry.number)
            numbers.append(.init(
                number: try MeadowCrypto.encryptField(normalized, dek: dek),
                numberType: entry.type.rawValue,
                position: position,
                rawNumberHashed: try await api.hashPhoneNumber(normalized)
            ))
        }

        let body = ContactBody(
            firstName: try MeadowCrypto.encryptField(first, dek: dek),
            lastName: try last.map { try MeadowCrypto.encryptField($0, dek: dek) },
            localId: existing?.localId ?? (existing == nil ? UUID().uuidString.lowercased() : nil),
            notes: try existing?.notes.map { try MeadowCrypto.encryptField($0, dek: dek) },
            favorite: existing?.favorite ?? false,
            sortPriority: existing?.sortPriority ?? -1,
            favoriteColor: existing?.favoriteColor ?? "#737373",
            phoneNumbers: numbers,
            awsObjectKey: objectKey,
            isUpdate: existing != nil,
            dekData: dekData
        )

        let json = if let existing {
            try await api.updateContact(id: existing.id, body)
        } else {
            try await api.createContact(body)
        }
        let saved = await decrypt(json)

        // Keep the photo we just uploaded so the avatar doesn't download it again.
        if let photoJPEG, let key = saved.mediaStorageKey, let image = UIImage(data: photoJPEG) {
            try? photoJPEG.write(to: photoFile(key))
            photos.setObject(image, forKey: key as NSString)
        }

        if let index = items.firstIndex(where: { $0.id == saved.id }) {
            items[index] = saved
        } else {
            items.insert(saved, at: 0)
        }
        return saved
    }

    func delete(id: String) async throws {
        try await api.deleteContact(id: id)
        items.removeAll { $0.id == id }
    }

    func saveOrder(_ ordered: [ContactItem]) async throws {
        try await api.sortContacts(ordered.map(\.id))
        items = ordered
    }

    /// Square, at most 1024px, as JPEG (the server takes up to 2 MB).
    nonisolated static func avatarJPEG(_ image: UIImage) -> Data {
        let side = min(1024, min(image.size.width, image.size.height) * image.scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scaled = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let aspect = max(side / image.size.width, side / image.size.height)
            let size = CGSize(width: image.size.width * aspect, height: image.size.height * aspect)
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
        return scaled.jpegData(compressionQuality: 0.85) ?? Data()
    }

    // MARK: Photos

    func cachedPhoto(_ contact: ContactItem) -> UIImage? {
        contact.mediaStorageKey.flatMap { photos.object(forKey: $0 as NSString) }
    }

    /// Cache-first: the storage key changes whenever the photo does.
    func photo(_ contact: ContactItem) async -> UIImage? {
        guard let key = contact.mediaStorageKey else { return nil }
        if let image = photos.object(forKey: key as NSString) { return image }
        let file = photoFile(key)
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
            photos.setObject(image, forKey: key as NSString)
            return image
        }
        guard let url = try? await api.contactPhotoURL(contactId: contact.id),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true,
              let image = UIImage(data: data)
        else { return nil }
        try? data.write(to: file)
        photos.setObject(image, forKey: key as NSString)
        return image
    }

    private func photoFile(_ key: String) -> URL {
        photoFolder.appending(path: key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key)
    }

    // MARK: Decrypting

    private func decrypt(_ contacts: [ContactJSON]) async -> [ContactItem] {
        var items: [ContactItem] = []
        for contact in contacts { items.append(await decrypt(contact)) }
        return items
    }

    private func decrypt(_ json: ContactJSON) async -> ContactItem {
        let field = { (value: String) in await self.vault.decryptField(value, dek: json.dek) }
        var numbers: [ContactItem.PhoneNumber] = []
        // Saved order; numbers without a position keep the API's order at the end.
        let sorted = (json.phoneNumbers ?? []).enumerated().sorted {
            ($0.element.position ?? .max, $0.offset) < ($1.element.position ?? .max, $1.offset)
        }
        for (_, number) in sorted {
            numbers.append(.init(number: await field(number.number), type: ContactNumberType(apiValue: number.numberType)))
        }
        return ContactItem(
            id: json.id,
            localId: json.localId,
            firstName: await field(json.firstName),
            lastName: await json.lastName.asyncMap(field),
            notes: await json.notes.asyncMap(field),
            phoneNumbers: numbers,
            favorite: json.favorite,
            mediaStorageKey: json.mediaStorageKey,
            sortPriority: json.sortPriority ?? -1,
            favoriteColor: json.favoriteColor
        )
    }

    func reset() {
        items = []
        nextCursor = nil
        state = .idle
        loadMoreFailed = false
        photos.removeAllObjects()
        try? FileManager.default.removeItem(at: photoFolder)
        try? FileManager.default.createDirectory(at: photoFolder, withIntermediateDirectories: true)
    }
}

extension Optional {
    func asyncMap<T>(_ transform: (Wrapped) async throws -> T) async rethrows -> T? {
        guard let self else { return nil }
        return try await transform(self)
    }
}

#if DEBUG
extension ContactsStore {
    static func preview(api: MeadowAPI, vault: MediaVault, items: [ContactItem], photos: [String: UIImage] = [:]) -> ContactsStore {
        let store = ContactsStore(api: api, vault: vault)
        store.items = items
        store.state = .loaded
        for (key, image) in photos { store.photos.setObject(image, forKey: key as NSString) }
        return store
    }
}
#endif
