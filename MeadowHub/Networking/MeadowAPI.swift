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
