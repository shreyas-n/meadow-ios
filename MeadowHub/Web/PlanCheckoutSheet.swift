//
//  PlanCheckoutSheet.swift
//  MeadowHub
//
//  "Start your Meadow plan": meadow.so's coupon + Stripe checkout in a web view.
//  Stripe sends people back to /app/activation/subscribed?token=…; we catch
//  that and finish natively instead of letting the website do it. People who
//  already have a plan get sent to /finalize by the website, which has already
//  activated their Meadow.
//

import SwiftUI
import WebKit

enum CheckoutResult: Equatable {
    /// Stripe checkout finished; the app still needs to activate the Meadow.
    case subscribed
    /// The website already activated the Meadow; only setup-complete is left.
    case activated(deviceProfileId: String)

    /// Where meadow.so goes once a plan exists: Stripe's success URL, or
    /// /finalize when the website found an existing plan and activated.
    /// nil for any other page.
    init?(url: URL) {
        // Stripe's success URL is always meadow.so, even against a local web build.
        let hosts = [AppConfig.webBaseURL.host(), "meadow.so", "www.meadow.so"]
        guard hosts.contains(url.host()) else { return nil }

        let path = url.path()
        if path.hasPrefix("/app/activation/finalize") {
            let deviceProfileId = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "deviceProfileId" }?.value
            if let deviceProfileId, !deviceProfileId.isEmpty {
                self = .activated(deviceProfileId: deviceProfileId)
            } else {
                self = .subscribed
            }
        } else if path.hasPrefix("/app/activation/subscribed") {
            self = .subscribed
        } else {
            return nil
        }
    }
}

struct PlanCheckoutSheet: View {
    let url: URL
    let onComplete: (CheckoutResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isLoading = true
    @State private var loadError: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                CheckoutWebView(
                    url: url,
                    isLoading: $isLoading,
                    loadError: $loadError,
                    onComplete: onComplete
                )
                .opacity(loadError == nil ? 1 : 0)

                if let loadError {
                    MeadowErrorText(loadError).padding(16)
                } else if isLoading {
                    ProgressView()
                }
            }
        }
        .background(Color.Meadow.background)
        .presentationDragIndicator(.visible)
        // Swiping away mid-payment would be easy to do by accident.
        .interactiveDismissDisabled()
    }

    private var header: some View {
        HStack {
            Text("Start your Meadow plan")
                .meadowFont(.title3)
                .foregroundStyle(Color.Meadow.textPrimary)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.Meadow.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Color.Meadow.controlFill, in: .circle)
            }
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 12)
    }
}

private struct CheckoutWebView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool
    @Binding var loadError: String?
    let onComplete: (CheckoutResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // The hand-off cookie only lives as long as this sheet.
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        context.coordinator.watchURL(of: webView)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: CheckoutWebView
        private var didFinishCheckout = false
        private var urlObservation: NSKeyValueObservation?

        init(_ parent: CheckoutWebView) { self.parent = parent }

        /// meadow.so moves to /finalize with Next.js's client-side router, which
        /// never asks the navigation delegate, so also watch the URL itself.
        func watchURL(of webView: WKWebView) {
            urlObservation = webView.observe(\.url, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated {
                    guard let self, let url = webView.url, let result = CheckoutResult(url: url) else { return }
                    webView.stopLoading()
                    self.complete(result)
                }
            }
        }

        private func complete(_ result: CheckoutResult) {
            guard !didFinishCheckout else { return }
            didFinishCheckout = true
            parent.onComplete(result)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .allow }

            if let result = CheckoutResult(url: url) {
                complete(result)
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        private func fail(_ error: Error) {
            // Cancelling the /subscribed redirect reports as an error too.
            guard !didFinishCheckout, (error as NSError).code != NSURLErrorCancelled else { return }
            parent.isLoading = false
            parent.loadError = "Couldn’t load checkout. Please check your connection and try again."
        }
    }
}
