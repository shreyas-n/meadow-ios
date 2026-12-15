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
    /// Green, full width: saves ("Save", "Save wallpaper").
    case success
    /// Light grey, full width ("Reconnect", "Got it").
    case secondary
    /// Meadow blue, full width ("Add a route").
    case accent
    /// Off-white, full width, over a photo (Welcome's "Log in").
    case onPhoto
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
        case .primary, .success, .accent: Color.Meadow.textOnBrand
        case .tertiary: tertiaryColor
        case .secondary, .onPhoto: Color.Meadow.textPrimary
        }
    }

    private func background(pressed: Bool) -> Color {
        switch kind {
        case .primary: pressed ? Color.Meadow.orangePressed : Color.Meadow.orange
        case .tertiary: .clear
        case .success: pressed ? Color.Meadow.greenPressed : Color.Meadow.green
        case .secondary: pressed ? Color.Meadow.neutral300 : Color.Meadow.controlFill
        case .accent: Color.Meadow.blue.opacity(pressed ? 0.85 : 1)
        case .onPhoto: pressed ? Color.Meadow.neutral200 : Color.Meadow.neutral50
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

/// Tappable cards and tiles (Home's Recent cards and "Your stuff"): the whole
/// block is the button, and pressing it lays a 10% black wash over it.
struct PressOverlayButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.black.opacity(configuration.isPressed ? 0.1 : 0))
                    .allowsHitTesting(false)
            }
            .contentShape(.rect(cornerRadius: cornerRadius))
            .animation(.easeOut(duration: configuration.isPressed ? 0.08 : 0.25), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressOverlayButtonStyle {
    static var pressOverlay: PressOverlayButtonStyle { PressOverlayButtonStyle() }
}
