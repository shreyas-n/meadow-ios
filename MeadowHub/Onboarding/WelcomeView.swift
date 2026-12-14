//
//  WelcomeView.swift
//  MeadowHub
//

import SwiftUI

struct WelcomeView: View {
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        CenteredHeroPage(lines: ["Welcome to Meadow!"]) {
            Button("Log in") { flow.startLogin() }
                .meadowStyle()
            Button("Set up a new Meadow") { flow.startSetup() }
                .meadowStyle()
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

#Preview {
    NavigationStack { WelcomeView() }
        .environment(OnboardingFlow())
}
