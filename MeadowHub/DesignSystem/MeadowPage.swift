//
//  MeadowPage.swift
//  MeadowHub
//
//  The two screen layouts the onboarding designs use.
//

import SwiftUI

/// Left-aligned question at the top, actions pinned to the bottom.
/// Used by every pushed onboarding step.
struct OnboardingStepPage<Content: View, Footer: View>: View {
    let title: String
    var subtitle: String?
    var errorMessage: String?
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .meadowFont(.title1)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).meadowFont(.bodyRegular)
                }
            }
            .foregroundStyle(Color.Meadow.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)

            content

            Spacer(minLength: 0)

            VStack(spacing: 12) {
                if let errorMessage {
                    MeadowErrorText(errorMessage)
                }
                footer
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .meadowScreenBackground()
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension OnboardingStepPage where Content == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        errorMessage: String? = nil,
        @ViewBuilder footer: () -> Footer
    ) {
        self.init(title: title, subtitle: subtitle, errorMessage: errorMessage, content: { EmptyView() }, footer: footer)
    }
}

/// Butterfly + centered headline, actions pinned to the bottom (Welcome, Logged in).
struct CenteredHeroPage<Footer: View>: View {
    let lines: [String]
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(spacing: 32) {
            Image("MeadowButterfly")
                .accessibilityHidden(true)
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .meadowFont(.title1)
                    .foregroundStyle(Color.Meadow.textPrimary)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 0)
            VStack(spacing: 12) { footer }
        }
        .padding(.horizontal, 16)
        .padding(.top, 72)
        .padding(.bottom, 16)
        .meadowScreenBackground()
    }
}

struct MeadowErrorText: View {
    let message: String
    init(_ message: String) { self.message = message }

    var body: some View {
        Text(message)
            .meadowFont(.footnote)
            .foregroundStyle(Color.Meadow.danger)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

extension View {
    func meadowScreenBackground(_ color: Color = Color.Meadow.background) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(color.ignoresSafeArea())
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}

#Preview("Step") {
    NavigationStack {
        OnboardingStepPage(title: "What’s the login code we just sent you?", subtitle: "shrey@meadow.so") {
            MeadowTextField.oneTimeCode(.constant(""))
            Button("Continue") {}.meadowStyle()
        }
    }
}

#Preview("Hero") {
    CenteredHeroPage(lines: ["Welcome to Meadow!"]) {
        Button("Log in") {}.meadowStyle()
        Button("Set up a new Meadow") {}.meadowStyle()
    }
}
