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

    private static let cachedUserKey = "session.user"

    /// Decides the launch state from what's on disk, so the first frame is
    /// already the right screen, with or without a connection.
    init() {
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
        } catch let error as APIError where error.isUnauthorized {
            guard KeychainStore.authToken == token else { return }
            signOut()
        } catch {
            if state == .restoring { state = .signedOut }
        }
    }

    func signIn(_ auth: AuthResponse) {
        KeychainStore.authToken = auth.authToken
        setUser(auth.user)
    }

    func signOut() {
        KeychainStore.authToken = nil
        UserDefaults.standard.removeObject(forKey: Self.cachedUserKey)
        state = .signedOut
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
