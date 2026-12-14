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
}

@Observable
final class OnboardingFlow {
    var path: [OnboardingRoute] = [] {
        didSet {
            // Popping all the way back to Welcome abandons setup.
            if path.isEmpty { isSettingUp = false }
        }
    }

    /// True from "Set up a new Meadow" until Done. Setup signs the user in
    /// halfway through, and this keeps the flow on screen until it finishes.
    private(set) var isSettingUp = false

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
        isSettingUp = true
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
        isSettingUp = false
        registrationToken = nil
        path = []
    }
}
