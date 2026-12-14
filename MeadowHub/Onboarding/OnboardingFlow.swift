//
//  OnboardingFlow.swift
//  MeadowHub
//
//  Navigation state for Welcome → Log in / Set up a new Meadow.
//

import Foundation
import Observation

enum OnboardingRoute: Hashable {
    // Log in
    case loginEmail
    case loginCode(email: String, loginCodeId: String)

    // Set up a new Meadow
    case setupIntro
    case setupEmail
    case setupCode(email: String, activationAuthCodeId: String)
    case planIntro
    case customerInfo
    case setupDone

    // Signed in (pushed from Home)
    case device
    case locate(DeviceProfile)
    case wallpaper(DeviceProfile)
    case apps(DeviceProfile)
    case locationSharing
    case account
    case membership
    case membershipPlans
    case strava
    case notes
    /// nil = a new note.
    case note(id: String?)
    case photos
    case photo(id: String)
    case contacts
    case contact(id: String)
    case fitness
    case workout(id: String)
    case fitnessRoute(id: String)
}

@Observable
final class OnboardingFlow {
    var path: [OnboardingRoute] = []

    /// The Meadow being activated, from its QR code (or a meadowhub:// link).
    private(set) var registrationToken: String?

    var isScannerPresented = false

    func startLogin() {
        path = [.loginEmail]
    }

    /// Starts setup. With a token (deep link / web redirect) the scan step is skipped.
    func startSetup(registrationToken token: String? = nil) {
        isScannerPresented = false
        registrationToken = token
        path = token == nil ? [.setupIntro] : [.setupEmail]
    }

    func didScan(registrationToken token: String) {
        registrationToken = token
        isScannerPresented = false
        path.append(.setupEmail)
    }

    func push(_ route: OnboardingRoute) {
        path.append(route)
    }

    func finish() {
        registrationToken = nil
        path = []
    }
}
