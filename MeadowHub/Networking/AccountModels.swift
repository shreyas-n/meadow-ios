//
//  AccountModels.swift
//  MeadowHub
//
//  What the Device and Account pages read. Same shapes as meadow-web's
//  api-types.ts (DeviceProfileJson, EsimJson, IntegrationAccountJson, …).
//

import Foundation

struct DeviceProfile: Decodable, Equatable, Sendable {
    let id: String
    let deviceName: String
    let createdAt: Double
    let wallpaperMediaItemId: String?
    let activatedSerialNumber: String?
}

/// GET /devices/user/profiles/meadowV1, PUT /devices/user/profiles/:id
struct DeviceProfileEnvelope: Decodable, Sendable {
    let deviceProfile: DeviceProfile?
}

/// GET /devices/user/profiles/:id/esim
struct ESIMEnvelope: Decodable, Sendable {
    struct ESIM: Decodable, Sendable {
        let phoneNumber: String?
    }
    let eSIM: ESIM?
}

/// GET /media/:id/info
struct MediaInfoResponse: Decodable, Sendable {
    let media: MediaItem
}

/// GET /contacts (one page). Only what the Location sharing caption needs.
struct ContactsPage: Decodable, Sendable {
    struct Contact: Decodable, Sendable {
        let favorite: Bool
    }
    let contacts: [Contact]
    let nextCursor: String?
}

struct IntegrationAccount: Decodable, Equatable, Sendable {
    let platform: String
    let email: String?
}

/// GET /integrations/user/integrations
struct IntegrationsResponse: Decodable, Sendable {
    let accounts: [IntegrationAccount]
}

/// GET /subscriptions/plans. `id` is the Stripe price a subscription's `price` points at.
struct SubscriptionPlansResponse: Decodable, Sendable {
    struct Plan: Decodable, Sendable {
        let id: String
        let name: String
        /// Cents.
        let priceAmount: Int?
    }
    let plans: [Plan]
}

/// PUT /users/name, PUT /users/email
struct UserResponse: Decodable, Sendable {
    let user: User
}
