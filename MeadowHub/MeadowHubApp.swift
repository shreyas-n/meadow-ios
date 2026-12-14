//
//  MeadowHubApp.swift
//  MeadowHub
//
//  Created by Shreyas Narlanka on 11/3/26.
//

import SwiftUI

@main
struct MeadowHubApp: App {
    @State private var session = SessionStore()
    @State private var flow = OnboardingFlow()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(session)
                .environment(flow)
                // The designs are light-only for now.
                .preferredColorScheme(.light)
                .task { await session.restore() }
                // meadowhub://activate?token=… from meadow.so, or the QR's https link.
                .onOpenURL { url in
                    if let token = RegistrationToken.parse(url: url) {
                        flow.startSetup(registrationToken: token)
                    }
                }
        }
    }
}
