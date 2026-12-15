//
//  SessionStore.swift
//  MeadowHub
//

import Foundation
import Observation

@Observable
final class SessionStore {
    enum State: Equatable {
        /// Only when there's a saved token but no saved user (e.g. after a
        /// reinstall, since the Keychain outlives UserDefaults).
        case restoring
        case signedOut
        case signedIn(User)
    }

    private(set) var state: State

    let api = MeadowAPI(client: APIClient(tokenProvider: { KeychainStore.authToken }))

    /// The user's KEK and decrypted media. Lives as long as the session.
    let vault: MediaVault

    /// Decrypted notes, shared by the Notes list and note pages.
    let notes: NotesStore

    /// The photo library, shared by the grid and the viewer.
    let photos: PhotosStore

    /// The Meadow's contacts, shared by the list and edit pages.
    let contacts: ContactsStore

    /// Workouts and routes.
    let fitness: FitnessStore

    /// The plan and data usage, kept between visits so Membership opens
    /// straight to what it showed last time while it refreshes.
    let membership: MembershipStore
    /// The account page's plan and Strava rows, kept the same way.
    let account: AccountPageStore
    /// The device page's Meadow and its wallpaper, kept the same way.
    let device: DevicePageStore

    private static let cachedUserKey = "session.user"

    /// Decides the launch state from what's on disk, so the first frame is
    /// already the right screen, with or without a connection.
    init() {
        vault = MediaVault(api: api)
        notes = NotesStore(api: api, vault: vault)
        photos = PhotosStore(api: api, vault: vault)
        contacts = ContactsStore(api: api, vault: vault)
        fitness = FitnessStore(api: api)
        membership = MembershipStore(api: api)
        account = AccountPageStore(api: api, membership: membership)
        device = DevicePageStore(api: api, vault: vault)
        if KeychainStore.authToken == nil {
            state = .signedOut
        } else if let cached = Self.cachedUser {
            state = .signedIn(cached)
        } else {
            state = .restoring
        }
    }

    var user: User? {
        if case .signedIn(let user) = state { return user }
        return nil
    }

    /// Refreshes the saved user in the background. Only a rejected token signs
    /// out; a network failure keeps the saved session (and the token, so the
    /// next launch with a connection can still restore it).
    func restore() async {
        guard let token = KeychainStore.authToken else {
            state = .signedOut
            return
        }

        do {
            let session = try await api.currentSession()
            // Ignore the answer if the user signed out or in meanwhile.
            guard KeychainStore.authToken == token else { return }
            setUser(session.user)
            // Sessions from before the KEK was saved at login.
            if KeychainStore.kek == nil {
                Task { [vault] in _ = try? await vault.refreshKEK() }
            }
        } catch let error as APIError where error.isUnauthorized {
            guard KeychainStore.authToken == token else { return }
            signOut()
        } catch {
            if state == .restoring { state = .signedOut }
        }
    }

    func signIn(_ auth: AuthResponse) {
        KeychainStore.authToken = auth.authToken
        KeychainStore.kek = nil
        KeychainStore.kekId = nil
        notes.reset()
        photos.reset()
        contacts.reset()
        fitness.reset()
        membership.reset()
        account.reset()
        device.reset()
        setUser(auth.user)
        // Like the Android app: fetch the KEK once at login and keep it. If this
        // fails (offline), MediaVault fetches it the first time it's needed.
        Task { [vault] in
            await vault.reset()
            _ = try? await vault.refreshKEK()
        }
    }

    func signOut() {
        KeychainStore.authToken = nil
        KeychainStore.kek = nil
        KeychainStore.kekId = nil
        Task { [vault] in await vault.reset() }
        notes.reset()
        photos.reset()
        contacts.reset()
        fitness.reset()
        membership.reset()
        account.reset()
        device.reset()
        UserDefaults.standard.removeObject(forKey: Self.cachedUserKey)
        state = .signedOut
    }

    /// After the user changes their name or email.
    func updateUser(_ user: User) {
        guard case .signedIn = state else { return }
        setUser(user)
    }

    private func setUser(_ user: User) {
        UserDefaults.standard.set(try? JSONEncoder().encode(user), forKey: Self.cachedUserKey)
        state = .signedIn(user)
    }

    private static var cachedUser: User? {
        UserDefaults.standard.data(forKey: Self.cachedUserKey)
            .flatMap { try? JSONDecoder().decode(User.self, from: $0) }
    }
}
