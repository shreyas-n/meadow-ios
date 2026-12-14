//
//  CustomerInfoView.swift
//  MeadowHub
//
//  "We need some info to start your plan", then the web checkout sheet.
//  Mirrors meadow-web's use-activation-info.
//

import SwiftUI

struct CustomerInfoView: View {
    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow

    @State private var form = CustomerInfoForm()
    @State private var phase: Phase = .loading
    @State private var errorMessage: String?
    @State private var checkoutURL: URL?

    private enum Phase { case loading, editing, saving, activating }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("We need some info to start your plan")
                    .meadowFont(.title1)
                    .foregroundStyle(Color.Meadow.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                if phase == .loading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    fields
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .meadowScreenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(phase == .activating)
        .task { await loadExistingInfo() }
        .sheet(item: $checkoutURL) { url in
            PlanCheckoutSheet(url: url) { result in
                checkoutURL = nil
                Task { await finishCheckout(result) }
            }
        }
    }

    private var fields: some View {
        VStack(spacing: 8) {
            MeadowTextField(placeholder: "Full name", text: $form.fullName, contentType: .name, autocapitalization: .words)
            MeadowTextField(placeholder: "Street address", text: $form.line1, contentType: .streetAddressLine1, autocapitalization: .words)
            MeadowTextField(placeholder: "Address line 2", text: $form.line2, contentType: .streetAddressLine2, autocapitalization: .words)
            MeadowTextField(placeholder: "City", text: $form.city, contentType: .addressCity, autocapitalization: .words)
            MeadowPickerField(
                placeholder: "State",
                selection: $form.state,
                options: USState.all.map { ($0.name, $0.code) }
            )
            MeadowTextField(placeholder: "Zip code", text: $form.postalCode, contentType: .postalCode, keyboard: .numberPad)
            // Plans are US-only for now, same as the website.
            MeadowPickerField(
                placeholder: "Country",
                selection: $form.country,
                options: [(label: "United States", value: "US")]
            )

            if let errorMessage {
                MeadowErrorText(errorMessage).padding(.vertical, 8)
            }

            Button(phase == .activating ? "Starting your plan…" : "Continue", action: continueTapped)
                .meadowStyle(isLoading: phase == .saving || phase == .activating)
                .disabled(!form.isComplete)
        }
        .disabled(phase != .editing)
    }

    private func loadExistingInfo() async {
        guard phase == .loading else { return }
        // Prefill is a nicety; a failure just leaves the form blank.
        if let info = try? await session.api.customerInfo() {
            form = CustomerInfoForm(info, fallbackName: session.user?.name)
        } else {
            form.fullName = session.user?.name ?? ""
        }
        phase = .editing
    }

    private func continueTapped() {
        errorMessage = nil
        phase = .saving
        Task {
            do {
                try await session.api.updateName(form.fullName.trimmed)
                try await session.api.updateAddress(form.address)

                // Always open /subscribe; the web sends existing subscribers on to /subscribed.
                checkoutURL = try await makeCheckoutURL()
                phase = .editing
            } catch {
                errorMessage = error.localizedDescription
                phase = .editing
            }
        }
    }

    /// Opens meadow.so signed in as this user on /app/activation/subscribe, which
    /// goes straight to Stripe. See meadow-web pages/app/handoff.tsx.
    private func makeCheckoutURL() async throws -> URL {
        guard let token = flow.registrationToken else { throw SetupError.missingMeadow }
        let discountCode = try await session.api.preOrderDiscountCode().discountCode?.code
        let handoff = try await session.api.createWebHandoff()

        var subscribe = URLComponents()
        subscribe.path = "/app/activation/subscribe"
        subscribe.percentEncodedQueryItems = [.strict("token", token)]
        if let discountCode {
            subscribe.percentEncodedQueryItems?.append(.strict("code", discountCode))
        }

        var components = URLComponents(url: AppConfig.webBaseURL.appending(path: "app/handoff"), resolvingAgainstBaseURL: false)!
        components.percentEncodedQueryItems = [
            .strict("code", handoff.code),
            .strict("redirect", subscribe.string ?? "/app"),
        ]
        return components.url!
    }

    /// After checkout: link the Meadow, unless the website already did (/finalize).
    private func finishCheckout(_ result: CheckoutResult) async {
        guard let token = flow.registrationToken else {
            errorMessage = SetupError.missingMeadow.localizedDescription
            return
        }
        errorMessage = nil
        phase = .activating
        do {
            let activation = ActivationService(api: session.api)
            switch result {
            case .activated(let deviceProfileId):
                try await activation.finishSetup(deviceProfileId: deviceProfileId)
            case .subscribed:
                // Stripe's webhook can land a moment after the redirect.
                try await activation.waitForSubscription()
                try await activation.activate(registrationToken: token)
            }
            flow.push(.setupDone)
        } catch {
            errorMessage = error.localizedDescription
        }
        phase = .editing
    }
}

private struct CustomerInfoForm {
    var fullName = ""
    var line1 = ""
    var line2 = ""
    var city = ""
    var state: String?
    var postalCode = ""
    var country: String? = "US"

    init() {}

    init(_ info: CustomerInfo, fallbackName: String?) {
        fullName = info.fullName ?? fallbackName ?? ""
        line1 = info.address?.line1 ?? ""
        line2 = info.address?.line2 ?? ""
        city = info.address?.city ?? ""
        state = info.address?.state
        postalCode = info.address?.postalCode ?? ""
        country = info.address?.country ?? "US"
    }

    var isComplete: Bool {
        ![fullName, line1, city, postalCode].contains { $0.trimmed.isEmpty } && state != nil
    }

    var address: Address {
        Address(
            line1: line1.trimmed,
            line2: line2.trimmed.isEmpty ? nil : line2.trimmed,
            city: city.trimmed,
            state: state,
            postalCode: postalCode.trimmed,
            country: country ?? "US"
        )
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

private extension URLQueryItem {
    /// Percent-encodes everything but unreserved characters, so "+" and "&"
    /// survive web servers that read "+" as a space.
    static func strict(_ name: String, _ value: String) -> URLQueryItem {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return URLQueryItem(name: name, value: value.addingPercentEncoding(withAllowedCharacters: allowed))
    }
}
