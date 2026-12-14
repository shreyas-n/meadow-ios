//
//  AccountModels.swift
//  MeadowHub
//
//  What the Device and Account pages read. Same shapes as meadow-web's
//  api-types.ts (DeviceProfileJson, EsimJson, IntegrationAccountJson, …).
//

import Foundation

struct DeviceProfile: Decodable, Hashable, Sendable {
    let id: String
    let deviceName: String
    let createdAt: Double
    let wallpaperMediaItemId: String?
    let activatedSerialNumber: String?
    var enabledApps: [String]? = nil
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

/// GET /contacts (one page). Names are encrypted when `dek` is set.
struct ContactsPage: Decodable, Sendable {
    struct Contact: Decodable, Sendable {
        let id: String
        let firstName: String
        let lastName: String?
        let favorite: Bool
        let favoriteColor: String?
        let mediaStorageKey: String?
        let dek: String?
    }
    let contacts: [Contact]
    let nextCursor: String?
}

/// GET /contacts/:id/media/url
struct ContactMediaURLResponse: Decodable, Sendable {
    let downloadUrl: String
}

struct IntegrationAccount: Decodable, Equatable, Sendable {
    let id: String
    let platform: String
    let name: String?
    let email: String?
    let status: String?
    let createdAt: Double?
}

/// GET /integrations/user/integrations/byPlatform/:platform
struct IntegrationByPlatformResponse: Decodable, Sendable {
    let account: IntegrationAccount?
}

/// POST /integrations/user/connectionLink
struct IntegrationLinkResponse: Decodable, Sendable {
    let oauthURL: String
}

/// GET /fitness/platforms/:platform/uploads
struct WorkoutUploadsResponse: Decodable, Sendable {
    struct Upload: Decodable, Sendable {
        let id: String
        let workoutId: String
        let createdAt: Double?
    }
    let workoutUploads: [Upload]
    let workouts: [String: Workout]
}

// MARK: Locate

/// POST /devices/user/deviceStatus/retrieve. Location fields are RSA-encrypted
/// to the public key we sent.
struct DeviceStatus: Decodable, Sendable {
    let latitude: String?
    let longitude: String?
    let address: String?
    let neighborhood: String?
    let batteryPercentage: Double?
    let updatedAt: Double
}

struct DeviceStatusResponse: Decodable, Sendable {
    let deviceStatus: DeviceStatus?
}

struct AlertRequest: Decodable, Sendable {
    let id: String
    let status: String
}

/// POST /devices/user/alert, GET /devices/user/alert/:id
struct AlertRequestResponse: Decodable, Sendable {
    let alertRequest: AlertRequest
}

// MARK: Wallpaper upload

/// POST /media/uploadURL
struct MediaUploadLinkResponse: Decodable, Sendable {
    let objectKey: String
    let uploadURL: String
}

/// POST /media
struct CreateMediaResponse: Decodable, Sendable {
    let media: MediaItem
}

// MARK: Membership

/// GET /subscriptions/{manage,topup,billing,upgrade}URL
struct StripeURLResponse: Decodable, Sendable {
    let url: String
}

/// GET /integrations/user/integrations
struct IntegrationsResponse: Decodable, Sendable {
    let accounts: [IntegrationAccount]
}

/// GET /subscriptions/plans. `id` is the Stripe price a subscription's `price` points at.
struct SubscriptionPlansResponse: Decodable, Sendable {
    struct Plan: Decodable, Sendable, Identifiable {
        let id: String
        let name: String
        let description: String?
        /// Cents.
        let priceAmount: Int?
        /// nil or -1 = unlimited.
        let dataAllowanceMB: Double?
    }
    let plans: [Plan]
}

/// PUT /users/name, PUT /users/email
struct UserResponse: Decodable, Sendable {
    let user: User
}
