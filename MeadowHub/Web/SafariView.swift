//
//  SafariView.swift
//  MeadowHub
//
//  Stripe's billing pages (top up, card, manage, upgrade) in an in-app Safari
//  sheet. They're Stripe's own pages, so they stay web.
//

import SafariServices
import SwiftUI

struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .done
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
