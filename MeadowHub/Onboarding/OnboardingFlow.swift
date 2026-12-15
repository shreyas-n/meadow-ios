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
    case contacts
    case contact(id: String)
    case fitness
    case workout(id: String)
    case fitnessRoute(id: String)
}

@Observable
final class OnboardingFlow {
    var path: [OnboardingRoute] = [] {
        didSet {
            // Backed out of a setup started from a page: forget where to return.
            if let count = setupReturnCount, path.count <= count { setupReturnCount = nil }
        }
    }

    /// Set while a setup started from a signed-in page (the device page) runs:
    /// how deep that page is, so finishing pops back to it.
    private var setupReturnCount: Int?

    /// Goes up each time a Meadow finishes activating, so the device page can reload.
    private(set) var activationCount = 0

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

    /// Setup pushed on top of the current page, which it returns to when done.
    func startSetupFromPage() {
        isScannerPresented = false
        registrationToken = nil
        setupReturnCount = path.count
        path.append(.setupIntro)
    }

    func didScan(registrationToken token: String) {
        registrationToken = token
        isScannerPresented = false
        // Reactivating from the device page: already signed in, so skip email and
        // code (startActivation only needs the session and the token).
        path.append(setupReturnCount != nil ? .customerInfo : .setupEmail)
    }

    func push(_ route: OnboardingRoute) {
        path.append(route)
    }

    /// Ends log in or setup: back to where setup started from, or to the root.
    func finish() {
        if path.last == .setupDone { activationCount += 1 }
        registrationToken = nil
        if let count = setupReturnCount {
            setupReturnCount = nil
            path = Array(path.prefix(count))
        } else {
            path = []
        }
    }
}
