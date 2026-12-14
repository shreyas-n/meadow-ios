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

    // MARK: Fitness

    func workouts(cursor: String?) async throws -> WorkoutsPage {
        try await client.get("fitness/workouts", query: cursor.map { ["cursor": $0] } ?? [:])
    }

    func workoutWithGpx(id: String) async throws -> WorkoutWithGpx {
        try await client.get("fitness/workouts/\(id)/gpx")
    }

    func renameWorkout(id: String, name: String) async throws -> FitnessWorkout {
        let response: WorkoutResponse = try await client.put("fitness/workouts/\(id)", body: ["name": name])
        return response.workout
    }

    func deleteWorkout(id: String) async throws {
        try await client.delete("fitness/workouts/\(id)")
    }

    func uploadWorkout(id: String, platform: String) async throws -> WorkoutUpload {
        let response: WorkoutUploadResponse = try await client.post("fitness/workouts/\(id)/uploads/\(platform)", body: EmptyBody())
        return response.workoutUpload
    }

    func activeWorkoutUpload(id: String) async throws -> WorkoutUpload? {
        let response: ActiveWorkoutUploadResponse = try await client.get("fitness/workouts/\(id)/activeUpload")
        return response.workoutUpload
    }

    func routes(cursor: String?, query: String?) async throws -> RoutesPage {
        var params: [String: String] = [:]
        if let cursor { params["cursor"] = cursor }
        if let query, !query.isEmpty { params["query"] = query }
        return try await client.get("fitness/routes", query: params)
    }

    func routeWithGpx(id: String) async throws -> RouteWithGpx {
        try await client.get("fitness/routes/\(id)")
    }

    func renameRoute(id: String, name: String) async throws -> FitnessRoute {
        let response: RouteResponse = try await client.put("fitness/routes/\(id)", body: ["name": name])
        return response.route
    }

    func deleteRoute(id: String) async throws {
        try await client.delete("fitness/routes/\(id)")
    }

    func routeUploadURL() async throws -> RouteUploadURLResponse {
        try await client.post("fitness/routes/uploadURL", body: EmptyBody())
    }

    func createRoute(_ body: CreateRouteBody) async throws -> FitnessRoute {
        let response: RouteResponse = try await client.post("fitness/routes", body: body)
        return response.route
    }

    /// The town a point is in (Google's "locality").
    func locality(latitude: Double, longitude: Double) async throws -> String? {
        let response: LocationComponentsResponse = try await client.get(
            "maps/locationComponents", query: ["lat": String(latitude), "lng": String(longitude)]
        )
        return response.components.first { $0.types.contains("locality") }?.longName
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
        try await allContacts().filter(\.favorite).count
    }

    /// Every contact, in the Meadow's order (meadow-web's getContacts).
    func allContacts() async throws -> [ContactsPage.Contact] {
        var contacts: [ContactsPage.Contact] = []
        var cursor: String?
        repeat {
            var query = ["sortByPriority": "true"]
            if let cursor { query["cursor"] = cursor }
            let page: ContactsPage = try await client.get("contacts", query: query)
            contacts += page.contacts
            cursor = page.nextCursor
        } while cursor != nil
        return contacts
    }

    func contactPhotoURL(contactId: String) async throws -> URL? {
        let response: ContactMediaURLResponse = try await client.get("contacts/\(contactId)/media/url")
        return URL(string: response.downloadUrl)
    }

    // MARK: Contacts

    /// A page of contacts in the Meadow's order. The cursor is the last contact's id.
    func contacts(after cursor: String?) async throws -> ContactListResponse {
        var query = ["sortByPriority": "true"]
        if let cursor { query["cursor"] = cursor }
        return try await client.get("contacts", query: query)
    }

    func createContact(_ body: ContactBody) async throws -> ContactJSON {
        let response: ContactResponse = try await client.post("contacts", body: body)
        return response.contact
    }

    func updateContact(id: String, _ body: ContactBody) async throws -> ContactJSON {
        let response: ContactResponse = try await client.put("contacts/\(id)", body: body)
        return response.contact
    }

    func deleteContact(id: String) async throws {
        try await client.delete("contacts/\(id)")
    }

    /// The order the Meadow shows contacts in.
    func sortContacts(_ ids: [String]) async throws {
        let _: EmptyResponse = try await client.put("contacts/sort", body: ["contactIds": ids])
    }

    /// Where to PUT a new contact photo (plain JPEG, under 2 MB).
    func contactPhotoUploadURL() async throws -> ContactUploadURLResponse {
        try await client.post("contacts/uploadURL", body: EmptyBody())
    }

    /// PUTs a file to a presigned upload URL.
    func uploadToURL(_ data: Data, to url: URL, contentType: String) async throws {
        try await client.upload(data, to: url, contentType: contentType)
    }

    /// The server's hash of a normalized number, so the Meadow can match callers.
    func hashPhoneNumber(_ number: String) async throws -> String {
        let response: HashedNumberResponse = try await client.post("contacts/hashPhoneNumber", body: ["phoneNumber": number])
        return response.hashedNumber
    }

    /// Exactly these contacts can see the Meadow's location.
    func updateFavoriteContacts(_ contactIds: [String]) async throws {
        let _: EmptyResponse = try await client.put("contacts/favorites", body: ["contactIds": contactIds])
    }

    func updateEnabledApps(deviceProfileId: String, apps: [String]) async throws {
        let _: EmptyResponse = try await client.put("devices/user/profiles/\(deviceProfileId)", body: ["enabledApps": apps])
    }

    /// nil = blank wallpaper.
    func updateWallpaper(deviceProfileId: String, mediaId: String?) async throws {
        let _: EmptyResponse = try await client.put("devices/user/profiles/\(deviceProfileId)", body: WallpaperBody(wallpaperMediaItemId: mediaId))
    }

    /// Uploads a JPEG as a new (unencrypted) wallpaper photo, like the web's wallpaper picker.
    func uploadWallpaperPhoto(_ jpeg: Data) async throws -> MediaItem {
        let link: MediaUploadLinkResponse = try await client.post("media/uploadURL", body: EmptyBody())
        guard let url = URL(string: link.uploadURL) else { throw APIError.decoding }
        try await client.upload(jpeg, to: url, contentType: "image/jpeg")
        let response: CreateMediaResponse = try await client.post(
            "media",
            body: CreateMediaBody(mediaType: "photo", awsObjectKey: link.objectKey, contentType: "image/jpeg", isWallpaper: true)
        )
        return response.media
    }

    // MARK: Locate

    /// Asks the Meadow to report where it is, encrypted to `publicKey`.
    func requestDeviceStatus(deviceProfileId: String, publicKey: String) async throws {
        let _: EmptyResponse = try await client.post(
            "devices/user/deviceStatus/request",
            body: ["deviceProfileId": deviceProfileId, "base64PublicKey": publicKey]
        )
    }

    /// The latest report newer than `since` (Unix seconds), if any.
    func retrieveDeviceStatus(since: Int, publicKey: String) async throws -> DeviceStatus? {
        let response: DeviceStatusResponse = try await client.post(
            "devices/user/deviceStatus/retrieve",
            body: ["updatedAt": String(since), "base64PublicKey": publicKey]
        )
        return response.deviceStatus
    }

    func playAlert(deviceProfileId: String) async throws -> AlertRequest {
        let response: AlertRequestResponse = try await client.post(
            "devices/user/alert", body: ["deviceProfileId": deviceProfileId, "sound": ""]
        )
        return response.alertRequest
    }

    func alert(id: String) async throws -> AlertRequest {
        let response: AlertRequestResponse = try await client.get("devices/user/alert/\(id)")
        return response.alertRequest
    }

    // MARK: Media

    func mediaList(cursor: String?) async throws -> MediaListResponse {
        try await client.get("media", query: ["cursor": cursor ?? ""])
    }

    /// Permanently deletes photos and videos.
    func deleteMedia(ids: [String]) async throws {
        let _: EmptyResponse = try await client.post("media/bulkDeletion", body: ["ids": ids])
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

    // MARK: Strava

    func integration(platform: String) async throws -> IntegrationAccount? {
        let response: IntegrationByPlatformResponse = try await client.get("integrations/user/integrations/byPlatform/\(platform)")
        return response.account
    }

    func deleteIntegration(id: String) async throws {
        try await client.delete("integrations/user/integrations/\(id)")
    }

    /// Strava's OAuth page. It sends people back to https://meadow.so/integrations/callback.
    func integrationConnectionLink(platform: String) async throws -> URL {
        let response: IntegrationLinkResponse = try await client.post(
            "integrations/user/connectionLink",
            body: ConnectionLinkBody(platform: platform, redirectBase: "https://meadow.so", integrationId: nil, creatingForMobile: true)
        )
        guard let url = URL(string: response.oauthURL) else { throw APIError.decoding }
        return url
    }

    /// Finishes OAuth with the callback's query (state, code, scope).
    func convertIntegration(state: String, code: String, scope: String) async throws {
        let _: EmptyResponse = try await client.post("integrations/convert", query: ["state": state, "code": code, "scope": scope])
    }

    func workoutUploads(platform: String) async throws -> WorkoutUploadsResponse {
        try await client.get("fitness/platforms/\(platform)/uploads")
    }

    // MARK: Membership

    enum StripePage: String {
        case manage = "manageURL"
        case topUp = "topupURL"
        case billing = "billingURL"
        case upgrade = "upgradeURL"
    }

    /// A Stripe page; Stripe sends people back to `callbackURL` when they're done.
    func stripeURL(_ page: StripePage, callbackURL: String) async throws -> URL {
        let response: StripeURLResponse = try await client.get("subscriptions/\(page.rawValue)", query: ["callbackUrl": callbackURL])
        guard let url = URL(string: response.url) else { throw APIError.decoding }
        return url
    }

    // MARK: Notes

    func notes(cursor: String?) async throws -> NotesPage {
        try await client.get("notes", query: cursor.map { ["cursor": $0] } ?? [:])
    }

    func note(id: String) async throws -> NoteResponse {
        try await client.get("notes/\(id)")
    }

    func noteAudioURL(id: String) async throws -> URL {
        let response: NoteAudioURLResponse = try await client.get("notes/\(id)/audioUrl")
        guard let url = URL(string: response.url) else { throw APIError.decoding }
        return url
    }

    /// Fields are already encrypted with `dekData`'s key.
    func createTextNote(name: String, textContent: String, preview: String, dekData: DEKData) async throws -> NoteResponse {
        try await client.post("notes", body: CreateNoteBody(
            noteType: "text", name: name, localId: UUID().uuidString, textContent: textContent,
            textContentPreview: preview, dekData: dekData
        ))
    }

    func renameNote(id: String, name: String, dekData: DEKData) async throws -> NoteResponse {
        try await client.put("notes/\(id)", body: RenameNoteBody(name: name, dekData: dekData))
    }

    func updateNoteText(id: String, textContent: String, preview: String, dekData: DEKData) async throws -> NoteResponse {
        try await client.post("notes/\(id)/updateNoteTextContent", body: NoteTextBody(
            textContent: textContent, textContentPreview: preview, dekData: dekData
        ))
    }

    func deleteNote(id: String) async throws {
        try await client.delete("notes/\(id)")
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

private struct WallpaperBody: Encodable {
    let wallpaperMediaItemId: String?

    /// Sends an explicit null for a blank wallpaper.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(wallpaperMediaItemId, forKey: .wallpaperMediaItemId)
    }

    private enum CodingKeys: String, CodingKey { case wallpaperMediaItemId }
}

private struct CreateMediaBody: Encodable {
    let mediaType: String
    let awsObjectKey: String
    let contentType: String
    let isWallpaper: Bool
}

private struct ConnectionLinkBody: Encodable {
    let platform: String
    let redirectBase: String
    let integrationId: String?
    let creatingForMobile: Bool
}

private struct CreateNoteBody: Encodable {
    let noteType: String
    let name: String
    let localId: String
    let textContent: String
    let textContentPreview: String
    let dekData: DEKData
}

private struct RenameNoteBody: Encodable {
    let name: String
    let dekData: DEKData
}

private struct NoteTextBody: Encodable {
    let textContent: String
    let textContentPreview: String
    let dekData: DEKData
}

private struct StartDecryptionBody: Encodable {
    let encryptedDek: String
    let instantDownload: Bool
}
