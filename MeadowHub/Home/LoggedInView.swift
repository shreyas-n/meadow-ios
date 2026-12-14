//
//  LoggedInView.swift
//  MeadowHub
//

import SwiftUI

struct LoggedInView: View {
    let user: User

    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        CenteredHeroPage(lines: ["You’re logged in", user.email]) {
            Button("Log out") { session.signOut() }
                .meadowStyle()
            Button("Set up a new Meadow") { flow.startSetup() }
                .meadowStyle(.tertiary)
        }
    }
}

#Preview {
    LoggedInView(user: User(id: 1, email: "shrey@meadow.so", name: "Shrey"))
        .environment(SessionStore())
        .environment(OnboardingFlow())
}
