//
//  MeadowColors.swift
//  MeadowHub
//
//  Brand palette. Values come from the Figma "Onboarding" file variables;
//  tokens the file doesn't define yet fall back to meadow-web's theme.css.
//

import SwiftUI

extension Color {
    enum Meadow {
        // MARK: Brand
        static let orange = Color(hex: 0xF4A820)
        static let orangePressed = Color(hex: 0xF59D00)
        static let orangeDark = Color(hex: 0xA87216)
        static let blue = Color(hex: 0x1CB7C8)
        static let red = Color(hex: 0xDB441A)
        static let green = Color(hex: 0x70AE25)
        static let greenPressed = Color(hex: 0x619A1D)
        static let tan = Color(hex: 0xF2EEE6)

        // MARK: Neutrals (light → dark)
        static let neutral50 = Color(hex: 0xFCFAF7)
        static let neutral100 = Color(hex: 0xF0EDE9)
        static let neutral100Pressed = Color(hex: 0xE8E5E1)
        static let neutral200 = Color(hex: 0xE3E0DA)
        static let neutral300 = Color(hex: 0xCAC6BE)
        static let neutral400 = Color(hex: 0xD0C9BE)
        static let neutral600 = Color(hex: 0x807B70)
        static let neutral900 = Color(hex: 0x33302A)
        static let neutral1000 = Color(hex: 0x191714)

        // MARK: Status
        static let danger = Color(hex: 0xCF1F02)
        static let success = Color(hex: 0x70AE25)

        // MARK: Semantic roles (use these in views)
        static let background = neutral100
        static let surface = neutral50
        static let textPrimary = neutral1000
        static let textSecondary = neutral600
        static let textOnBrand = neutral50
        static let controlFill = neutral200
    }
}

extension Color {
    /// `Color(hex: 0xF4A820)`
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
