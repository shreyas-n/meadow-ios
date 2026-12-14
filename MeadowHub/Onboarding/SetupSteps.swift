//
//  SetupSteps.swift
//  MeadowHub
//
//  "Set up a new Meadow": scan → email → code → plan → info → web checkout → done.
//  Same backend calls as meadow-web's /app/activation pages.
//

import AVFoundation
import SwiftUI

struct SetupIntroView: View {
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        OnboardingStepPage(
            title: "Let’s set up your Meadow",
            subtitle: "We’re gonna scan the QR code on your Meadow’s screen to activate it."
        ) {
            Button("Got it") {
                Task {
                    // Shows the system camera prompt here, before the scanner opens.
                    if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                        _ = await AVCaptureDevice.requestAccess(for: .video)
                    }
                    flow.isScannerPresented = true
                }
            }
            .meadowStyle()
        }
    }
}

struct SetupEmailView: View {
    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow

    @State private var existingMeadowEmail: String?
    @State private var confirmation: CheckedContinuation<Bool, Never>?

    var body: some View {
        EmailStepView(title: "Okay great, what’s your email?") { email in
            guard let token = flow.registrationToken else { throw SetupError.missingMeadow }

            if try await session.api.hasDeviceProfile(email: email).hasDeviceProfile {
                guard await confirmReplacingMeadow(email: email) else { return }
            }

            let response = try await session.api.requestActivationCode(email: email, registrationToken: token)
            flow.push(.setupCode(email: email, activationAuthCodeId: response.activationAuthCodeId))
        }
        .alert(
            "You already have a Meadow",
            isPresented: Binding(
                get: { existingMeadowEmail != nil },
                set: { if !$0 { resolveConfirmation(false) } }
            )
        ) {
            Button("Go back", role: .cancel) { resolveConfirmation(false) }
            Button("I know, continue") { resolveConfirmation(true) }
        } message: {
            Text("Activating your Meadow with \(existingMeadowEmail ?? "this email") means that another Meadow is going to get deactivated.")
        }
    }

    private func confirmReplacingMeadow(email: String) async -> Bool {
        await withCheckedContinuation { continuation in
            confirmation = continuation
            existingMeadowEmail = email
        }
    }

    private func resolveConfirmation(_ confirmed: Bool) {
        confirmation?.resume(returning: confirmed)
        confirmation = nil
        existingMeadowEmail = nil
    }
}

struct SetupCodeView: View {
    let email: String
    @State var activationAuthCodeId: String

    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        CodeStepView(email: email) { code in
            guard let token = flow.registrationToken else { throw SetupError.missingMeadow }

            let auth = try await session.api.exchangeActivationCode(activationAuthCodeId: activationAuthCodeId, code: code)
            session.signIn(auth)

            // Already paying (e.g. replacing a Meadow): skip straight to activation.
            let activation = ActivationService(api: session.api)
            if try await activation.hasActiveSubscription() {
                try await activation.activate(registrationToken: token)
                flow.push(.setupDone)
            } else {
                flow.push(.planIntro)
            }
        } resend: {
            guard let token = flow.registrationToken else { throw SetupError.missingMeadow }
            activationAuthCodeId = try await session.api
                .requestActivationCode(email: email, registrationToken: token)
                .activationAuthCodeId
        }
    }
}

struct PlanIntroView: View {
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        OnboardingStepPage(
            title: "Great, now it’s time to start your Meadow plan so you stay connected to 4G, calls, and texts when you’re out."
        ) {
            Button("Continue") { flow.push(.customerInfo) }
                .meadowStyle()
        }
    }
}

struct SetupDoneView: View {
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        OnboardingStepPage(
            title: "Your work is done here! Let’s go back to your Meadow where you’ll finish activating."
        ) {
            Button("Done") { flow.finish() }
                .meadowStyle()
        }
        .navigationBarBackButtonHidden()
    }
}

enum SetupError: LocalizedError {
    case missingMeadow

    var errorDescription: String? {
        "We lost track of your Meadow. Please scan its QR code again."
    }
}
