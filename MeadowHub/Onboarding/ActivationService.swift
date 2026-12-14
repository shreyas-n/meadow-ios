//
//  ActivationService.swift
//  MeadowHub
//
//  Mirrors meadow-web's use-poll-subscription + use-finalize-subscription.
//

import Foundation

struct ActivationService {
    let api: MeadowAPI

    func hasActiveSubscription() async throws -> Bool {
        try await api.activeSubscription().subscription != nil
    }

    /// Stripe's webhook can land a moment after checkout redirects back, so poll briefly.
    func waitForSubscription(attempts: Int = 10, interval: Duration = .seconds(2)) async throws {
        for attempt in 0..<attempts {
            if try await hasActiveSubscription() { return }
            if attempt < attempts - 1 { try await Task.sleep(for: interval) }
        }
        throw APIError.server(
            status: 0,
            message: "We couldn't find your plan yet. Please try again in a minute or contact support."
        )
    }

    /// Links the scanned Meadow to the account. The Meadow finishes the rest on its own.
    func activate(registrationToken: String) async throws {
        let response = try await api.startActivation(registrationToken: registrationToken)
        try await api.markSetupComplete(deviceProfileId: response.deviceProfile.id)
    }

    /// For when meadow.so already activated the Meadow (its /finalize step).
    func finishSetup(deviceProfileId: String) async throws {
        try await api.markSetupComplete(deviceProfileId: deviceProfileId)
    }
}
