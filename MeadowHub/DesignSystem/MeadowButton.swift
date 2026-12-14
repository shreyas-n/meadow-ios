//
//  MeadowButton.swift
//  MeadowHub
//

import SwiftUI

enum MeadowButtonKind {
    /// Orange, full width ("Continue", "Log in").
    case primary
    /// Text only ("Having trouble? Enter code manually").
    case tertiary
}

struct MeadowButtonStyle: ButtonStyle {
    var kind: MeadowButtonKind = .primary
    var isLoading = false
    /// For tertiary buttons on dark screens.
    var tertiaryColor: Color = Color.Meadow.textSecondary

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .meadowFont(.bodyMedium)
            .multilineTextAlignment(.center)
            .opacity(isLoading ? 0 : 1)
            .overlay {
                if isLoading {
                    ProgressView().tint(foreground)
                }
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(background(pressed: configuration.isPressed), in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
            .opacity(isEnabled || isLoading ? 1 : 0.5)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: Color.Meadow.textOnBrand
        case .tertiary: tertiaryColor
        }
    }

    private func background(pressed: Bool) -> Color {
        switch kind {
        case .primary: pressed ? Color.Meadow.orangePressed : Color.Meadow.orange
        case .tertiary: .clear
        }
    }
}

extension Button {
    func meadowStyle(_ kind: MeadowButtonKind = .primary, isLoading: Bool = false) -> some View {
        buttonStyle(MeadowButtonStyle(kind: kind, isLoading: isLoading))
            .disabled(isLoading)
    }
}

#Preview {
    VStack(spacing: 12) {
        Button("Log in") {}.meadowStyle()
        Button("Loading") {}.meadowStyle(isLoading: true)
        Button("Disabled") {}.meadowStyle().disabled(true)
        Button("Send a new code") {}.meadowStyle(.tertiary)
    }
    .padding()
    .background(Color.Meadow.background)
}
