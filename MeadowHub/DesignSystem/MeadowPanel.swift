//
//  MeadowPanel.swift
//  MeadowHub
//
//  The rounded settings cards on the Device and Account pages (meadow-web's
//  PanelContainer / PanelButtonItem / PanelInfoItem).
//

import SwiftUI

/// A neutral/50 card with 16pt corners. Rows go inside, separated by `MeadowPanelDivider`.
struct MeadowPanel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Color.Meadow.surface, in: .rect(cornerRadius: 16))
            .clipShape(.rect(cornerRadius: 16))
    }
}

struct MeadowPanelDivider: View {
    /// Rows with a leading icon start the line under their text.
    var leadingInset: CGFloat = 16

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(Color.Meadow.neutral200)
            .frame(height: thickness)
            .padding(.leading, leadingInset)
    }

    /// Figma's 0.5pt, rounded to whole pixels (2px on 3× screens, 1px on 2×).
    /// 0.5pt is 1.5px on a 3× screen, which blurs across two pixel rows
    /// differently for each line, so they looked uneven.
    private var thickness: CGFloat {
        max(1, (0.5 * displayScale).rounded()) / displayScale
    }
}

/// A tappable row: optional leading icon, title, optional caption, chevron.
struct MeadowPanelButton<Leading: View>: View {
    let title: String
    var caption: String?
    var titleColor: Color = Color.Meadow.textPrimary
    let action: () -> Void
    @ViewBuilder var leading: Leading

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                leading
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .meadowFont(.bodyRegular)
                        .foregroundStyle(titleColor)
                    if let caption {
                        Text(caption)
                            .meadowFont(.footnote1)
                            .foregroundStyle(Color.Meadow.textSecondary)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(Color.Meadow.textSecondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: caption == nil ? 56 : 76)
            .contentShape(.rect)
        }
        .buttonStyle(MeadowPanelRowStyle())
    }
}

extension MeadowPanelButton where Leading == EmptyView {
    init(title: String, caption: String? = nil, titleColor: Color = Color.Meadow.textPrimary, action: @escaping () -> Void) {
        self.init(title: title, caption: caption, titleColor: titleColor, action: action) { EmptyView() }
    }
}

/// A 24pt-wide icon slot for panel rows.
struct MeadowPanelIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 17))
            .foregroundStyle(Color.Meadow.textPrimary)
            .frame(width: 24)
    }
}

/// "Model — Companion 1".
struct MeadowPanelInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .foregroundStyle(Color.Meadow.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .foregroundStyle(Color.Meadow.textSecondary)
                .textSelection(.enabled)
        }
        .meadowFont(.bodyRegular)
        .lineLimit(1)
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}

private struct MeadowPanelRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.Meadow.neutral100Pressed : .clear)
    }
}

/// The round back button from the web pages' headers is the system one here;
/// this matches the page background and title style.
extension View {
    func meadowPageChrome(title: String? = nil) -> some View {
        self
            .background(Color.Meadow.background.ignoresSafeArea())
            .navigationTitle(title ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}
