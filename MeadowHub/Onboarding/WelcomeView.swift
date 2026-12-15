//
//  WelcomeView.swift
//  MeadowHub
//
//  Figma Onboarding "iPhone 17 - 49": the beach photo with the white wordmark in the
//  middle and Log in / Set up a new Meadow pinned to the bottom.
//

import SwiftUI

struct WelcomeView: View {
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        VStack(spacing: 0) {
            Image("WelcomeWordmark")
                .accessibilityLabel("Meadow")
                .frame(maxHeight: .infinity)

            VStack(spacing: 12) {
                Button("Log in") { flow.startLogin() }
                    .meadowStyle(.onPhoto)
                Button("Set up a new Meadow") { flow.startSetup() }
                    .meadowStyle(.onPhoto)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Swiping back from the email step, the keyboard is still going away;
        // without this the buttons ride it down.
        .ignoresSafeArea(.keyboard)
        .background { WelcomePhoto().ignoresSafeArea() }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

/// The photo, darkened 20%, on the brand orange in case it hasn't drawn yet.
/// Figma sizes it a little taller than the screen and nudges it right of
/// center (618×922 at x −66 on a 402×874 screen); this keeps those proportions.
private struct WelcomePhoto: View {
    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height * 922 / 874
            Image("WelcomePhoto")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(height: height)
                .position(x: geo.size.width * (0.5 + 42.0 / 402), y: geo.size.height / 2)
        }
        .overlay(Color.black.opacity(0.2))
        .background(Color.Meadow.orange)
        .clipped()
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { WelcomeView() }
        .environment(OnboardingFlow())
}
