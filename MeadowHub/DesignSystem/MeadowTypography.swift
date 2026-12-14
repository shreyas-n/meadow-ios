//
//  MeadowTypography.swift
//  MeadowHub
//
//  Text styles from the Figma file ("Web/title1 medium", "Web/body regular", …).
//  Everything renders in SF for now. To switch to the brand font (Bagoss),
//  add the font files to the target + UIAppFonts, then set
//  `MeadowFontFamily.current = .bagoss`. Views never change.
//

import SwiftUI
import UIKit

/// A font family with one PostScript name per weight we use.
struct MeadowFontFamily: Sendable {
    let regular: String
    let medium: String

    func postScriptName(for weight: Font.Weight) -> String {
        weight == .regular ? regular : medium
    }

    /// nil = San Francisco (system font).
    nonisolated(unsafe) static var current: MeadowFontFamily? = nil

    /// Brand font. Check the PostScript names once the font files are in the bundle.
    static let bagoss = MeadowFontFamily(
        regular: "BagossStandard-Regular",
        medium: "BagossStandard-Medium"
    )
}

struct MeadowTextStyle: Sendable {
    let size: CGFloat
    let lineHeight: CGFloat
    let weight: Font.Weight
    /// The Dynamic Type style this one scales with.
    let relativeTo: Font.TextStyle

    var font: Font {
        if let family = MeadowFontFamily.current {
            return .custom(family.postScriptName(for: weight), size: size, relativeTo: relativeTo)
        }
        // SF's built-in text styles already match these sizes and line heights.
        return .system(relativeTo, weight: weight)
    }

    /// Extra leading needed to hit `lineHeight` with a custom font.
    var lineSpacing: CGFloat {
        guard let family = MeadowFontFamily.current,
              let uiFont = UIFont(name: family.postScriptName(for: weight), size: size)
        else { return 0 }
        return max(0, lineHeight - uiFont.lineHeight)
    }
}

extension MeadowTextStyle {
    static let title1 = MeadowTextStyle(size: 28, lineHeight: 34, weight: .medium, relativeTo: .title)
    static let title2 = MeadowTextStyle(size: 22, lineHeight: 28, weight: .medium, relativeTo: .title2)
    static let title3 = MeadowTextStyle(size: 20, lineHeight: 25, weight: .medium, relativeTo: .title3)
    static let bodyMedium = MeadowTextStyle(size: 17, lineHeight: 22, weight: .medium, relativeTo: .body)
    static let bodyRegular = MeadowTextStyle(size: 17, lineHeight: 22, weight: .regular, relativeTo: .body)
    /// "Web/footnote1 regular": sync caption, tile dates, note previews.
    static let footnote1 = MeadowTextStyle(size: 15, lineHeight: 17, weight: .regular, relativeTo: .subheadline)
    static let footnote = MeadowTextStyle(size: 13, lineHeight: 18, weight: .regular, relativeTo: .footnote)
}

extension View {
    func meadowFont(_ style: MeadowTextStyle) -> some View {
        font(style.font).lineSpacing(style.lineSpacing)
    }
}
