//
//  SessionStore.swift
//  MeadowHub
//

import Foundation
import Observation

@Observable
final class SessionStore {
    enum State: Equatable {
        /// Checking a saved token on launch.
        case restoring
        case signedOut
        case signedIn(User)
    }

    private(set) var state: State = .restoring

    let api = MeadowAPI(client: APIClient(tokenProvider: { KeychainStore.authToken }))

    private static let cachedUserKey = "session.user"

    var user: User? {
        if case .signedIn(let user) = state { return user }
        return nil
    }

    /// Restores the saved session. Offline launches keep the cached user;
    /// only a rejected token signs out.
    func restore() async {
        guard KeychainStore.authToken != nil else {
            state = .signedOut
            return
        }

        if let cached = cachedUser {
            state = .signedIn(cached)
        }

        do {
            let session = try await api.currentSession()
            setUser(session.user)
        } catch let error as APIError where error.isUnauthorized {
            signOut()
        } catch {
            if cachedUser == nil { signOut() }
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

    private var cachedUser: User? {
        UserDefaults.standard.data(forKey: Self.cachedUserKey)
            .flatMap { try? JSONDecoder().decode(User.self, from: $0) }
    }
}
