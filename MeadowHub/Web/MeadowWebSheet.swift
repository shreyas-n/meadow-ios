//
//  MeadowWebSheet.swift
//  MeadowHub
//
//  A meadow.so page, already signed in as this user (single-use code through
//  /app/handoff). For the device and account sub-pages that aren't native yet.
//

import SwiftUI
import WebKit

/// A meadow.so page the Device and Account pages open.
struct WebPage: Identifiable, Hashable {
    let title: String
    /// A meadow.so path, e.g. "/app/device/locate".
    let path: String

    var id: String { path }

    static let locate = WebPage(title: "Locate", path: "/app/device/locate")
    static let wallpaper = WebPage(title: "Wallpaper", path: "/app/device/wallpaper")
    static let apps = WebPage(title: "Apps", path: "/app/device/apps")
    static let locationSharing = WebPage(title: "Location sharing", path: "/app/device/location-sharing")
    static let membership = WebPage(title: "Your plan", path: "/app/account/membership")
    static let strava = WebPage(title: "Strava", path: "/app/account/strava")
}

struct MeadowWebSheet: View {
    let page: WebPage

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var url: URL?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                if let url {
                    SignedInWebView(url: url, isLoading: $isLoading, errorMessage: $errorMessage)
                        .opacity(errorMessage == nil ? 1 : 0)
                }
                if let errorMessage {
                    VStack(spacing: 16) {
                        MeadowErrorText(errorMessage)
                        Button("Try again") { Task { await open() } }
                            .meadowStyle(.tertiary)
                    }
                    .padding(16)
                } else if isLoading {
                    ProgressView()
                }
            }
            .background(Color.Meadow.background)
            .navigationTitle(page.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .task { await open() }
    }

    private func open() async {
        errorMessage = nil
        isLoading = true
        url = nil
        do {
            let handoff = try await session.api.createWebHandoff()
            var components = URLComponents(url: AppConfig.webBaseURL.appending(path: "app/handoff"), resolvingAgainstBaseURL: false)!
            components.percentEncodedQueryItems = [
                .strict("code", handoff.code),
                .strict("redirect", page.path),
            ]
            url = components.url
        } catch {
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }
}

private struct SignedInWebView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool
    @Binding var errorMessage: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // The hand-off cookie only lives as long as this sheet.
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: SignedInWebView

        init(_ parent: SignedInWebView) { self.parent = parent }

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
            guard (error as NSError).code != NSURLErrorCancelled else { return }
            parent.isLoading = false
            parent.errorMessage = "Couldn’t load this page. Please check your connection and try again."
        }
    }
}
