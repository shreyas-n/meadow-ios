//
//  MediaVault.swift
//  MeadowHub
//
//  Holds the user's KEK and turns media ids into decrypted bytes, like
//  meadow-web's use-kek / use-thumbnail / use-photo-media hooks.
//

import CryptoKit
import Foundation
import UIKit
import UniformTypeIdentifiers

actor MediaVault {
    private let api: MeadowAPI
    /// Signed object-store URLs; no app auth header, no cookies.
    private let downloads: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    private var kekTask: Task<SymmetricKey, Error>?
    // NSCache is thread-safe, so the views can read it without waiting on the actor.
    nonisolated(unsafe) private let thumbnails = NSCache<NSString, UIImage>()
    nonisolated(unsafe) private let photos = NSCache<NSString, UIImage>()
    private var thumbnailTasks: [String: Task<UIImage?, Never>] = [:]
    private let diskCache: URL
    /// Decrypted originals. In Caches (iOS may clear it), removed at sign-out.
    private let originals: URL
    private var originalTasks: [String: Task<URL, Error>] = [:]
    private static let originalsLimit = 2_000_000_000

    init(api: MeadowAPI) {
        self.api = api
        thumbnails.countLimit = 200
        photos.countLimit = 12
        diskCache = URL.cachesDirectory.appending(path: "thumbnails", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: diskCache, withIntermediateDirectories: true)
        originals = URL.cachesDirectory.appending(path: "originals", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
    }

    // MARK: KEK

    /// Memory, then the Keychain (saved at login), then the network.
    func kek() async throws -> SymmetricKey {
        if let kekTask { return try await kekTask.value }

        if let saved = KeychainStore.kek, let data = Data(base64Encoded: saved) {
            let key = SymmetricKey(data: data)
            kekTask = Task { key }
            return key
        }

        return try await refreshKEK()
    }

    /// Fetches the KEK and saves it to the Keychain. Called right after login
    /// and when a saved KEK can't unwrap a DEK (e.g. the key was rotated).
    @discardableResult
    func refreshKEK() async throws -> SymmetricKey {
        let task = Task { [api] in
            let (key, keyId) = try await MeadowCrypto.retrieveKEK(api: api)
            KeychainStore.kek = key.withUnsafeBytes { Data($0) }.base64EncodedString()
            KeychainStore.kekId = keyId
            return key
        }
        kekTask = task
        do {
            return try await task.value
        } catch {
            // Let the next caller try again (e.g. after coming back online).
            kekTask = nil
            throw error
        }
    }

    func dek(for wrapped: String) async throws -> SymmetricKey {
        let kek = try await kek()
        if let dek = try? MeadowCrypto.unwrapDEK(wrapped, kek: kek) { return dek }
        // The saved KEK may be stale; fetch it once more before giving up.
        return try MeadowCrypto.unwrapDEK(wrapped, kek: try await refreshKEK())
    }

    /// A new DEK for something we're about to save (a note), wrapped with the current KEK.
    func newDEK() async throws -> (dek: SymmetricKey, dekData: DEKData) {
        var kek = try await kek()
        if KeychainStore.kekId == nil { kek = try await refreshKEK() }
        guard let keyId = KeychainStore.kekId else { throw MeadowCryptoError.keyGeneration }
        return try MeadowCrypto.newDEK(kek: kek, keyId: keyId)
    }

    /// Downloads a signed URL and decrypts it with `dek` (nil = not encrypted), e.g. a voice note.
    func download(_ url: URL, dek wrapped: String?) async throws -> Data {
        try await decrypted(try await download(url), dek: wrapped)
    }

    /// Decrypts an encrypted text field; returns it unchanged if there's no DEK or it fails (like the web).
    func decryptField(_ field: String, dek wrapped: String?) async -> String {
        guard let wrapped, let dek = try? await dek(for: wrapped) else { return field }
        return (try? MeadowCrypto.decryptField(field, dek: dek)) ?? field
    }

    /// Signs out (or in as someone else): forget the key and the decrypted thumbnails.
    func reset() {
        kekTask?.cancel()
        kekTask = nil
        KeychainStore.kek = nil
        KeychainStore.kekId = nil
        thumbnailTasks.values.forEach { $0.cancel() }
        thumbnailTasks = [:]
        thumbnails.removeAllObjects()
        photos.removeAllObjects()
        try? FileManager.default.removeItem(at: diskCache)
        try? FileManager.default.createDirectory(at: diskCache, withIntermediateDirectories: true)
        originalTasks.values.forEach { $0.cancel() }
        originalTasks = [:]
        try? FileManager.default.removeItem(at: originals)
        try? FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
    }

    #if DEBUG
    /// Sample images for previews and screenshots, in place of downloads.
    func seedPreview(id: String, image: UIImage) {
        thumbnails.setObject(image, forKey: id as NSString)
        photos.setObject(image, forKey: id as NSString)
    }
    #endif

    // MARK: Thumbnails

    /// What's already in memory, right away (so a zoom transition has a picture
    /// on its first frame): the full photo if it's decoded, else the thumbnail.
    nonisolated func cachedImage(_ item: MediaItem) -> UIImage? {
        photos.object(forKey: item.id as NSString) ?? thumbnails.object(forKey: item.id as NSString)
    }

    nonisolated func cachedThumbnail(_ item: MediaItem) -> UIImage? {
        thumbnails.object(forKey: item.id as NSString)
    }

    func thumbnail(_ item: MediaItem) async -> UIImage? {
        if let image = thumbnails.object(forKey: item.id as NSString) { return image }
        if let task = thumbnailTasks[item.id] { return await task.value }

        let task = Task<UIImage?, Never> { await loadThumbnail(item) }
        thumbnailTasks[item.id] = task
        let image = await task.value
        thumbnailTasks[item.id] = nil
        if let image { thumbnails.setObject(image, forKey: item.id as NSString) }
        return image
    }

    private func loadThumbnail(_ item: MediaItem) async -> UIImage? {
        let file = diskCache.appending(path: item.id)
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
            return image
        }

        do {
            let response = try await api.thumbnailURL(mediaId: item.id)
            guard let url = response.url.flatMap(URL.init(string:)) else { return nil }
            let data = try await decrypted(try await download(url), dek: item.dek)
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return UIImage(data: data)
        } catch {
            return nil
        }
    }

    // MARK: Full media

    /// The original photo as an image, for display. nil if it can't load.
    func photo(_ item: MediaItem) async -> UIImage? {
        if let image = photos.object(forKey: item.id as NSString) { return image }
        guard let data = try? await photoData(item) else { return nil }
        // Decode off the actor; full-size photos take a moment.
        guard let image = await Task.detached(priority: .userInitiated, operation: { UIImage(data: data)?.preparingForDisplay() }).value
        else { return nil }
        photos.setObject(image, forKey: item.id as NSString)
        return image
    }

    /// Decrypts the neighbors of what's on screen ahead of time (photos only:
    /// a video is decrypted by the server and can take a while).
    func prefetch(_ items: [MediaItem]) {
        for item in items where !item.isVideo && photos.object(forKey: item.id as NSString) == nil {
            Task(priority: .utility) { _ = await photo(item) }
        }
    }

    /// The original photo, decrypted.
    func photoData(_ item: MediaItem) async throws -> Data {
        try Data(contentsOf: try await originalFile(item))
    }

    /// The decrypted original (photo or video) on disk. Decrypted once and kept
    /// in the originals cache, so viewing, saving and sharing again is instant.
    /// The file belongs to the cache: copy it, don't move it.
    func originalFile(_ item: MediaItem) async throws -> URL {
        let file = originals.appending(path: item.id).appendingPathExtension(Self.fileExtension(item))
        if FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
            return file
        }
        if let task = originalTasks[item.id] { return try await task.value }

        let task = Task<URL, Error> {
            if item.isVideo {
                let downloaded = try await downloadVideo(item)
                try? FileManager.default.removeItem(at: file)
                try FileManager.default.moveItem(at: downloaded, to: file)
            } else {
                let response = try await api.mediaURL(mediaId: item.id)
                guard let url = response.downloadUrl.flatMap(URL.init(string:)) else { throw APIError.decoding }
                try await decrypted(try await download(url), dek: item.dek).write(to: file, options: .atomic)
            }
            pruneOriginals(keeping: file)
            return file
        }
        originalTasks[item.id] = task
        defer { originalTasks[item.id] = nil }
        return try await task.value
    }

    /// The decrypted video, from the cache. See `originalFile`.
    func videoFile(_ item: MediaItem) async throws -> URL {
        try await originalFile(item)
    }

    /// Whether the original is already decrypted on disk.
    func hasOriginal(_ item: MediaItem) -> Bool {
        FileManager.default.fileExists(atPath: originals.appending(path: item.id).appendingPathExtension(Self.fileExtension(item)).path)
    }

    private static func fileExtension(_ item: MediaItem) -> String {
        UTType(mimeType: item.contentType)?.preferredFilenameExtension
            ?? (item.isVideo ? "mp4" : "jpg")
    }

    /// Keeps the originals cache under its size limit, oldest-used first.
    private func pruneOriginals(keeping kept: URL) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: originals, includingPropertiesForKeys: keys) else { return }
        var entries = files.compactMap { url -> (url: URL, size: Int, date: Date)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        entries.sort { $0.date < $1.date }
        for entry in entries where total > Self.originalsLimit && entry.url != kept {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    /// Downloads a video to a temporary file. The server decrypts videos, so
    /// we hand it the DEK and wait until the file is ready (up to 5 minutes).
    private func downloadVideo(_ item: MediaItem) async throws -> URL {
        var status = try await startVideoDecryption(item, allowRetry: true)
        let deadline = Date.now.addingTimeInterval(5 * 60)

        while status.status != "ready" {
            if status.status == "failed" { throw APIError.server(status: 500, message: "Could not prepare this video") }
            guard Date.now < deadline else { throw APIError.network }
            try await Task.sleep(for: .seconds(3))
            status = try await api.decryptedMediaStatus(mediaId: item.id, instantDownload: true)
        }

        guard let url = status.downloadUrl.flatMap(URL.init(string:)) else { throw APIError.decoding }
        let (temporary, response) = try await downloads.download(from: url)
        try Self.checkOK(response)
        return temporary
    }

    private func startVideoDecryption(_ item: MediaItem, allowRetry: Bool) async throws -> DecryptedMediaURLResponse {
        guard let wrapped = item.dek else {
            return try await api.decryptedMediaStatus(mediaId: item.id, instantDownload: true)
        }
        let key = try await api.createMediaDecryptionKey(mediaId: item.id)
        let encryptedDek = try MeadowCrypto.encryptDEKForServer(try await dek(for: wrapped), publicKeyBase64: key.publicKey)
        do {
            return try await api.startMediaDecryption(mediaId: item.id, encryptedDek: encryptedDek, instantDownload: true)
        } catch APIError.server(status: 410, _) where allowRetry {
            // The one-off key expired between the two calls.
            return try await startVideoDecryption(item, allowRetry: false)
        }
    }

    // MARK: Helpers

    private func download(_ url: URL) async throws -> Data {
        let (data, response) = try await downloads.data(from: url)
        try Self.checkOK(response)
        return data
    }

    private func decrypted(_ data: Data, dek wrapped: String?) async throws -> Data {
        guard let wrapped else { return data }
        return try MeadowCrypto.decryptFile(data, dek: try await dek(for: wrapped))
    }

    private static func checkOK(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else { throw APIError.network }
    }
}
