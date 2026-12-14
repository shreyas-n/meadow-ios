//
//  MeadowAPI.swift
//  MeadowHub
//
//  Every meadow-backend endpoint the app uses, in the same order as the flows.
//

import Foundation

struct MeadowAPI: Sendable {
    let client: APIClient

    // MARK: Session

    func currentSession() async throws -> SessionResponse {
        try await client.get("sessions")
    }

    /// Emails a 6-digit login code to an existing account.
    func requestLoginCode(email: String) async throws -> LoginCodeResponse {
        try await client.post("sessions/emailCode", body: ["email": email])
    }

    func exchangeLoginCode(loginCodeId: String, code: String) async throws -> AuthResponse {
        try await client.post("sessions/emailCode/exchange", body: ["loginCodeId": loginCodeId, "code": code])
    }

    /// Single-use code that signs the website in as the current user.
    func createWebHandoff() async throws -> WebHandoffResponse {
        try await client.post("sessions/webHandoff", body: EmptyBody())
    }

    // MARK: Home (same calls as meadow-web /app)

    func recents(timeZone: String = TimeZone.current.identifier) async throws -> RecentsResponse {
        try await client.get("sessions/recents", query: ["timeZone": timeZone])
    }

    func statSummary() async throws -> StatSummary {
        try await client.get("sessions/statSummary")
    }

    func syncStatus() async throws -> DeviceSyncStatus? {
        let response: DeviceSyncStatusResponse = try await client.get("devices/user/profiles/meadowV1/syncStatus")
        return response.deviceSyncStatus
    }

    /// `publicKey` is a base64 SPKI the KEK gets encrypted to.
    func retrieveKEK(publicKey: String) async throws -> KEKResponse {
        try await client.post("sessions/retrieveKEK", body: ["publicKey": publicKey])
    }

    func workoutGpx(workoutId: String) async throws -> WorkoutGpxResponse {
        try await client.get("fitness/workouts/\(workoutId)/gpx")
    }

    // MARK: Device page

    /// nil when the user has no Meadow activated.
    func deviceProfile() async throws -> DeviceProfile? {
        let response: DeviceProfileEnvelope = try await client.get("devices/user/profiles/meadowV1")
        return response.deviceProfile
    }

    func renameDevice(deviceProfileId: String, name: String) async throws -> DeviceProfile? {
        let response: DeviceProfileEnvelope = try await client.put("devices/user/profiles/\(deviceProfileId)", body: ["name": name])
        return response.deviceProfile
    }

    func esimPhoneNumber(deviceProfileId: String) async throws -> String? {
        let response: ESIMEnvelope = try await client.get("devices/user/profiles/\(deviceProfileId)/esim")
        return response.eSIM?.phoneNumber
    }

    func mediaInfo(mediaId: String) async throws -> MediaItem {
        let response: MediaInfoResponse = try await client.get("media/\(mediaId)/info")
        return response.media
    }

    /// Favorites are the contacts who can see the Meadow's location.
    func favoriteContactsCount() async throws -> Int {
        var count = 0
        var cursor: String?
        repeat {
            var query = ["sortByPriority": "true"]
            if let cursor { query["cursor"] = cursor }
            let page: ContactsPage = try await client.get("contacts", query: query)
            count += page.contacts.filter(\.favorite).count
            cursor = page.nextCursor
        } while cursor != nil
        return count
    }

    // MARK: Media

    func mediaList(cursor: String?) async throws -> MediaListResponse {
        try await client.get("media", query: ["cursor": cursor ?? ""])
    }

    func thumbnailURL(mediaId: String) async throws -> MediaURLResponse {
        try await client.get("media/\(mediaId)/thumbnailUrl")
    }

    func mediaURL(mediaId: String) async throws -> MediaURLResponse {
        try await client.get("media/\(mediaId)/url")
    }

    func createMediaDecryptionKey(mediaId: String) async throws -> MediaDecryptionKeyResponse {
        try await client.post("media/\(mediaId)/decryptedUrl/key", body: EmptyBody())
    }

    func startMediaDecryption(mediaId: String, encryptedDek: String, instantDownload: Bool) async throws -> DecryptedMediaURLResponse {
        try await client.post(
            "media/\(mediaId)/decryptedUrl",
            body: StartDecryptionBody(encryptedDek: encryptedDek, instantDownload: instantDownload)
        )
    }

    func decryptedMediaStatus(mediaId: String, instantDownload: Bool) async throws -> DecryptedMediaURLResponse {
        try await client.get("media/\(mediaId)/decryptedUrl", query: instantDownload ? ["instantDownload": "1"] : [:])
    }

    // MARK: Device activation (same calls as meadow-web /app/activation/*)

    func hasDeviceProfile(email: String) async throws -> HasDeviceProfileResponse {
        try await client.post("devices/hasDeviceProfile", body: ["email": email])
    }

    /// Emails the activation code (code only, no link) for the Meadow identified by `registrationToken`.
    func requestActivationCode(email: String, registrationToken: String) async throws -> ActivationAuthCodeResponse {
        try await client.post(
            "devices/activationAuthCode",
            body: ["email": email, "registrationToken": registrationToken]
        )
    }

    func exchangeActivationCode(activationAuthCodeId: String, code: String) async throws -> AuthResponse {
        try await client.post(
            "devices/exchangeActivationAuthToken",
            body: ["activationAuthCodeId": activationAuthCodeId, "code": code]
        )
    }

    func startActivation(registrationToken: String) async throws -> DeviceProfileResponse {
        try await client.post("devices/user/startActivation", body: ["registrationToken": registrationToken])
    }

    func markSetupComplete(deviceProfileId: String) async throws {
        let _: EmptyResponse = try await client.put("devices/user/profiles/\(deviceProfileId)/setupComplete", body: EmptyBody())
    }

    // MARK: Customer info & plan

    func customerInfo() async throws -> CustomerInfo {
        try await client.get("users/customerInfo")
    }

    func updateName(_ name: String) async throws {
        let _: EmptyResponse = try await client.put("users/name", body: ["name": name])
    }

    /// Same as `updateName`, returning the updated user.
    func renameUser(_ name: String) async throws -> User {
        let response: UserResponse = try await client.put("users/name", body: ["name": name])
        return response.user
    }

    /// Emails a confirmation code to the new address.
    func requestEmailUpdate(email: String) async throws {
        let _: EmptyResponse = try await client.post("users/email/update", body: ["email": email])
    }

    func confirmEmailUpdate(email: String, code: String) async throws -> User {
        let response: UserResponse = try await client.put("users/email", body: ["token": code, "email": email])
        return response.user
    }

    func integrations() async throws -> [IntegrationAccount] {
        let response: IntegrationsResponse = try await client.get("integrations/user/integrations")
        return response.accounts
    }

    func subscriptionPlans() async throws -> [SubscriptionPlansResponse.Plan] {
        let response: SubscriptionPlansResponse = try await client.get("subscriptions/plans")
        return response.plans
    }

    func updateAddress(_ address: Address) async throws {
        let _: EmptyResponse = try await client.post("users/address", body: address)
    }

    func activeSubscription() async throws -> SubscriptionResponse {
        try await client.get("subscriptions")
    }

    /// Finds (and creates if needed) the user's pre-order discount code, if they pre-ordered.
    func preOrderDiscountCode() async throws -> PreOrderDiscountResponse {
        try await client.get("subscriptions/discounts/preOrderDiscountCode")
    }
}

private struct StartDecryptionBody: Encodable {
    let encryptedDek: String
    let instantDownload: Bool
}
