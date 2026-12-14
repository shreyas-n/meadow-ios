//
//  APIModels.swift
//  MeadowHub
//
//  Only the fields the app reads. Shapes mirror meadow-backend's blueprints.
//

import Foundation

struct User: Codable, Equatable, Sendable {
    let id: Int
    let email: String
    let name: String?
}

/// POST /sessions/emailCode/exchange, POST /devices/exchangeActivationAuthToken
struct AuthResponse: Decodable {
    let authToken: String
    let user: User
}

struct SessionResponse: Decodable {
    let user: User
}

struct LoginCodeResponse: Decodable {
    let loginCodeId: String
}

struct ActivationAuthCodeResponse: Decodable {
    let activationAuthCodeId: String
}

struct HasDeviceProfileResponse: Decodable {
    let hasDeviceProfile: Bool
}

struct SubscriptionResponse: Decodable {
    struct Subscription: Decodable {
        let status: String?
        let planName: String?
        /// The Stripe price id; match it against /subscriptions/plans for the amount.
        let price: String?
        let period: String?
        var createdAt: Double?
        var dataPeriodEnd: Double?
        var dataPeriodAllowanceMB: Double?
        var dataPeriodUsedMB: Double?
        /// (sic) the backend's spelling.
        var scheduledUgradePlanId: String?
    }
    /// A pre-order discount on every plan.
    struct Voucher: Decodable {
        let priceDiscount: Int?
        let priceDiscountPercentage: Double?
        let recurrenceType: String?
        let recurrenceDurationInMonths: Int?
    }
    let subscription: Subscription?
    var cardBrand: String?
    var cardLastFour: String?
    var voucher: Voucher?
}

struct PreOrderDiscountResponse: Decodable {
    struct DiscountCode: Decodable {
        let code: String
        let bonusMonths: Int?
    }
    let discountCode: DiscountCode?
}

struct DeviceProfileResponse: Decodable {
    struct DeviceProfile: Decodable {
        let id: String
    }
    let deviceProfile: DeviceProfile
}

struct WebHandoffResponse: Decodable {
    let code: String
}

struct CustomerInfo: Decodable {
    let fullName: String?
    let address: Address?
}

struct Address: Codable, Equatable {
    var line1: String
    var line2: String?
    var city: String
    var state: String?
    var postalCode: String
    var country: String

    // The backend's schema requires line2/state to be present, even when null,
    // and the synthesized encoder would drop them.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(line1, forKey: .line1)
        try container.encode(line2, forKey: .line2)
        try container.encode(city, forKey: .city)
        try container.encode(state, forKey: .state)
        try container.encode(postalCode, forKey: .postalCode)
        try container.encode(country, forKey: .country)
    }
}
