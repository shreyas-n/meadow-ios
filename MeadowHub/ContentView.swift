//
//  ContentView.swift
//  MeadowHub
//

import SwiftUI

struct ContentView: View {
    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        Group {
            switch session.state {
            case .restoring:
                Image("MeadowButterfly")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.Meadow.background.ignoresSafeArea())
            case .signedIn(let user) where !flow.isSettingUp:
                LoggedInView(user: user)
            default:
                OnboardingNavigation()
            }
        }
        .animation(.default, value: session.state)
        .animation(.default, value: flow.isSettingUp)
    }
}

private struct OnboardingNavigation: View {
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        @Bindable var flow = flow

        NavigationStack(path: $flow.path) {
            WelcomeView()
                .navigationDestination(for: OnboardingRoute.self, destination: destination)
        }
        .tint(Color.Meadow.textPrimary)
        .fullScreenCover(isPresented: $flow.isScannerPresented) {
            ScanMeadowView { token in flow.didScan(registrationToken: token) }
        }
    }

    @ViewBuilder
    private func destination(_ route: OnboardingRoute) -> some View {
        switch route {
        case .loginEmail:
            LoginEmailView()
        case .loginCode(let email, let loginCodeId):
            LoginCodeView(email: email, loginCodeId: loginCodeId)
        case .setupIntro:
            SetupIntroView()
        case .setupEmail:
            SetupEmailView()
        case .setupCode(let email, let activationAuthCodeId):
            SetupCodeView(email: email, activationAuthCodeId: activationAuthCodeId)
        case .planIntro:
            PlanIntroView()
        case .customerInfo:
            CustomerInfoView()
        case .setupDone:
            SetupDoneView()
        }
    }
}

#Preview {
    ContentView()
        .environment(SessionStore())
        .environment(OnboardingFlow())
}
