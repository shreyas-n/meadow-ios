//
//  PlanCheckoutSheet.swift
//  MeadowHub
//
//  "Start your Meadow plan": meadow.so's coupon + Stripe checkout in a web view.
//  Stripe sends people back to /app/activation/subscribed?token=…; we catch
//  that and finish natively instead of letting the website do it.
//

import SwiftUI
import WebKit

struct PlanCheckoutSheet: View {
    let url: URL
    let onSubscribed: () -> Void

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
                    onSubscribed: onSubscribed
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
    let onSubscribed: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // The hand-off cookie only lives as long as this sheet.
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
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

        init(_ parent: CheckoutWebView) { self.parent = parent }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .allow }

            if Self.isCheckoutComplete(url) {
                if !didFinishCheckout {
                    didFinishCheckout = true
                    parent.onSubscribed()
                }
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

        /// Where meadow.so goes once a plan exists (Stripe success URL, or the
        /// website noticing an existing subscription).
        static func isCheckoutComplete(_ url: URL) -> Bool {
            let path = url.path()
            // Stripe's success URL is always meadow.so, even against a local web build.
            let hosts = [AppConfig.webBaseURL.host(), "meadow.so", "www.meadow.so"]
            return hosts.contains(url.host())
                && (path.hasPrefix("/app/activation/subscribed") || path.hasPrefix("/app/activation/finalize"))
        }
    }
}
