//
//  StravaPage.swift
//  MeadowHub
//
//  meadow-web's /app/account/strava (Figma "Integration detail",
//  "Integration disconnected", "Connecting Strava"): the connected account,
//  reconnecting, disconnecting and the workouts Meadow sent to Strava.
//
//  Connecting is Strava's OAuth in a web view. Strava redirects to
//  meadow.so/integrations/callback; we stop there and finish with
//  POST /integrations/convert ourselves.
//

import SwiftUI
import WebKit

@Observable
final class StravaStore {
    struct UploadedWorkout: Identifiable {
        let id: String
        let workout: Workout
    }

    enum Connecting: Equatable {
        case working
        case failed
        case done
    }

    private(set) var isLoading = true
    private(set) var loadError: String?
    private(set) var account: IntegrationAccount?
    /// Kept after disconnecting, so the row still shows who it was.
    private(set) var lastAccount: IntegrationAccount?
    private(set) var workouts: [UploadedWorkout] = []
    var connecting: Connecting?
    private var pendingCallback: URL?

    let api: MeadowAPI

    init(api: MeadowAPI) {
        self.api = api
    }

    #if DEBUG
    private var isPreview = false

    static func preview(api: MeadowAPI) -> StravaStore {
        let store = StravaStore(api: api)
        store.isPreview = true
        store.isLoading = false
        let account = IntegrationAccount(id: "i", platform: "strava", name: "Shreyas Narlanka", email: "shreyas@example.com",
                                         status: "connected", createdAt: Date.now.timeIntervalSince1970 - 95 * 86_400)
        store.account = account
        store.lastAccount = account
        let now = Date.now.timeIntervalSince1970
        store.workouts = [
            .init(id: "1", workout: Workout(id: "1", name: "Morning Run", distanceMeters: 4_989, createdAt: now - 3_600, workoutType: "run", durationMS: 1_481_000)),
            .init(id: "2", workout: Workout(id: "2", name: "Lunch Hike", distanceMeters: 4_989, createdAt: now - 7_200, workoutType: "hike", durationMS: 1_481_000)),
            .init(id: "3", workout: Workout(id: "3", name: "Morning Ride", distanceMeters: 4_989, createdAt: now - 9_000, workoutType: "ride", durationMS: 1_481_000)),
        ]
        return store
    }
    #endif

    func load() async {
        #if DEBUG
        if isPreview { return }
        #endif
        do {
            async let account = api.integration(platform: "strava")
            async let uploads = api.workoutUploads(platform: "strava")
            let (loadedAccount, loadedUploads) = try await (account, uploads)
            self.account = loadedAccount
            if let loadedAccount { lastAccount = loadedAccount }
            workouts = loadedUploads.workoutUploads.compactMap { upload in
                loadedUploads.workouts[upload.workoutId].map { UploadedWorkout(id: upload.id, workout: $0) }
            }
            loadError = nil
        } catch {
            if account == nil && workouts.isEmpty { loadError = error.localizedDescription }
        }
        isLoading = false
    }

    func disconnect() async throws {
        guard let account else { return }
        do {
            try await api.deleteIntegration(id: account.id)
        } catch {
            throw APIError.server(status: 0, message: "Could not delete your integration, please try again")
        }
        self.account = nil
    }

    /// Strava sent the user back with `url`; trade its code for the account.
    func finish(callback url: URL) async {
        pendingCallback = url
        await retryFinish()
    }

    func retryFinish() async {
        guard let url = pendingCallback else { return }
        connecting = .working
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        // "Cancel" on Strava's page comes back as error=access_denied.
        if value("error") != nil {
            connecting = nil
            pendingCallback = nil
            return
        }
        guard let state = value("state"), let code = value("code") else {
            connecting = .failed
            return
        }
        do {
            try await api.convertIntegration(state: state, code: code, scope: value("scope") ?? "")
            connecting = .done
            pendingCallback = nil
            await load()
        } catch {
            connecting = .failed
        }
    }
}

struct StravaPage: View {
    @State private var store: StravaStore
    @State private var oauthURL: URL?
    @State private var isStartingOAuth = false
    @State private var startError: String?
    @State private var confirmsDisconnect = false
    @State private var disconnectError: String?

    init(session: SessionStore) {
        _store = State(initialValue: StravaStore(api: session.api))
    }

    init(store: StravaStore) {
        _store = State(initialValue: store)
    }

    var body: some View {
        Group {
            if store.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.loadError {
                MeadowErrorText(error).padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView { content }
            }
        }
        .meadowPageChrome(title: "Strava")
        .toolbar {
            if store.account != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Disconnect Strava", systemImage: "trash", role: .destructive) { confirmsDisconnect = true }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("More")
                }
            }
        }
        .task { await store.load() }
        .refreshable { await store.load() }
        .alert("Delete integration", isPresented: $confirmsDisconnect) {
            Button("Delete", role: .destructive) {
                Task {
                    do { try await store.disconnect() } catch { disconnectError = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure? You’ll need to reconnect your Strava account before you can upload new workouts.")
        }
        .alert("Something went wrong", isPresented: .constant(disconnectError != nil)) {
            Button("OK") { disconnectError = nil }
        } message: {
            Text(disconnectError ?? "")
        }
        .sheet(item: $oauthURL) { url in
            OAuthSheet(url: url) { callback in
                oauthURL = nil
                Task { await store.finish(callback: callback) }
            }
        }
        .overlay {
            if let connecting = store.connecting {
                ConnectingStravaCard(state: connecting) {
                    Task { await store.retryFinish() }
                } close: {
                    store.connecting = nil
                }
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(spacing: 24) {
                MeadowPanel { accountRow }
                if store.account == nil {
                    VStack(spacing: 8) {
                        Button(store.lastAccount == nil ? "Connect" : "Reconnect") { Task { await startOAuth() } }
                            .meadowStyle(.secondary, isLoading: isStartingOAuth)
                        if let startError { MeadowErrorText(startError) }
                    }
                }
            }

            if !store.workouts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Uploaded workouts")
                        .meadowFont(.bodyMedium)
                        .foregroundStyle(Color.Meadow.textPrimary)
                    MeadowPanel {
                        ForEach(Array(store.workouts.enumerated()), id: \.element.id) { index, upload in
                            if index > 0 { MeadowPanelDivider(leadingInset: 52) }
                            UploadedWorkoutRow(workout: upload.workout)
                        }
                    }
                }
            }
        }
        .padding(16)
    }

    private var accountRow: some View {
        HStack(spacing: 16) {
            Image("StravaIcon")
                .resizable()
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                if let account = store.account ?? store.lastAccount {
                    Text(account.email ?? account.name ?? "Strava")
                        .meadowFont(.bodyRegular)
                        .foregroundStyle(Color.Meadow.textPrimary)
                }
                if let account = store.account {
                    Text(account.createdAt.map { "Connected \(HomeFormatting.timeAgo($0).lowercased())" } ?? "Connected")
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.green)
                } else {
                    Text("Disconnected")
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.red)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
    }

    private func startOAuth() async {
        isStartingOAuth = true
        startError = nil
        do {
            oauthURL = try await store.api.integrationConnectionLink(platform: "strava")
        } catch {
            startError = error.localizedDescription
        }
        isStartingOAuth = false
    }
}

private struct UploadedWorkoutRow: View {
    let workout: Workout

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: Self.symbol(workout.workoutType))
                .font(.system(size: 17))
                .foregroundStyle(Color.Meadow.textPrimary)
                .frame(width: 24)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.name)
                    .meadowFont(.bodyRegular)
                    .foregroundStyle(Color.Meadow.textPrimary)
                Text(caption)
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.textSecondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(HomeFormatting.timestamp(workout.createdAt))
                .meadowFont(.footnote1)
                .foregroundStyle(Color.Meadow.textSecondary)
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }

    /// "3.1mi – 7:57/mi"
    private var caption: String {
        let miles = workout.distanceMeters / 1609.344
        let distance = "\(HomeFormatting.miles(workout.distanceMeters))mi"
        guard let ms = workout.durationMS, miles > 0 else { return distance }
        let secondsPerMile = Int((ms / 1000 / miles).rounded())
        return "\(distance)  –  \(secondsPerMile / 60):\(String(format: "%02d", secondsPerMile % 60))/mi"
    }

    static func symbol(_ type: String?) -> String {
        switch type?.lowercased() ?? "" {
        case let t where t.contains("hike"): "figure.hiking"
        case let t where t.contains("ride") || t.contains("cycl") || t.contains("bike"): "figure.outdoor.cycle"
        case let t where t.contains("walk"): "figure.walk"
        default: "figure.run"
        }
    }
}

/// The centered "Connecting Strava" card from Figma.
private struct ConnectingStravaCard: View {
    let state: StravaStore.Connecting
    let retry: () -> Void
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Connecting Strava")
                    .meadowFont(.bodyMedium)
                    .foregroundStyle(Color.Meadow.textPrimary)
                switch state {
                case .working:
                    ProgressView().padding(.vertical, 4)
                    Button("Cancel", action: close).meadowStyle(.secondary)
                case .failed:
                    Text("Something went wrong. Please try again or contact support if the error persists.")
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.red)
                        .multilineTextAlignment(.center)
                    Button("Try again", action: retry).meadowStyle(.secondary)
                    Button("Close", action: close).meadowStyle(.tertiary)
                case .done:
                    Text("Successfully connected!")
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.textPrimary)
                    Button("Done", action: close).meadowStyle(.success)
                }
            }
            .padding(16)
            .background(Color.Meadow.surface, in: .rect(cornerRadius: 20))
            .padding(.horizontal, 40)
        }
        .transition(.opacity)
    }
}

/// Strava's sign-in page. Stops at meadow.so/integrations/callback and hands that URL back.
struct OAuthSheet: View {
    let url: URL
    let onCallback: (URL) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            OAuthWebView(url: url, onCallback: onCallback)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Connect Strava")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
        }
    }
}

private struct OAuthWebView: UIViewRepresentable {
    let url: URL
    let onCallback: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCallback: onCallback) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCallback: (URL) -> Void
        private var finished = false

        init(onCallback: @escaping (URL) -> Void) { self.onCallback = onCallback }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url, Self.isCallback(url) else { return .allow }
            if !finished {
                finished = true
                onCallback(url)
            }
            return .cancel
        }

        static func isCallback(_ url: URL) -> Bool {
            let hosts = ["meadow.so", "www.meadow.so", "api.meadow.so", AppConfig.webBaseURL.host()]
            return hosts.contains(url.host()) && url.path().hasSuffix("/integrations/callback")
        }
    }
}

#Preview {
    let session = SessionStore()
    NavigationStack {
        StravaPage(store: .preview(api: session.api))
    }
}
