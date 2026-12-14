//
//  AccountPage.swift
//  MeadowHub
//
//  meadow-web's /app/account (Figma "Root – profile"): plan, email, name,
//  Strava, support and sign out.
//

import SwiftUI

@Observable
final class AccountPageStore {
    struct Plan: Equatable {
        let name: String
        /// "$20/mo", when the plan's price is known.
        let price: String?
    }

    private(set) var plan: Plan?
    private(set) var strava: IntegrationAccount?
    private(set) var hasLoaded = false

    private let api: MeadowAPI

    init(api: MeadowAPI) {
        self.api = api
    }

    #if DEBUG
    private var isPreview = false

    static func preview(api: MeadowAPI) -> AccountPageStore {
        let store = AccountPageStore(api: api)
        store.isPreview = true
        store.plan = Plan(name: "Meadow+", price: "$20/mo")
        store.hasLoaded = true
        return store
    }
    #endif

    func load() async {
        #if DEBUG
        if isPreview { return }
        #endif
        async let plan: Void = loadPlan()
        async let integrations: Void = loadIntegrations()
        _ = await (plan, integrations)
        hasLoaded = true
    }

    private func loadPlan() async {
        guard let subscription = try? await api.activeSubscription().subscription else { return }
        let plans = (try? await api.subscriptionPlans()) ?? []
        let match = plans.first { $0.id == subscription.price }

        var price: String?
        if let cents = match?.priceAmount {
            let perYear = subscription.period?.lowercased().contains("year") == true
            price = "$\(cents / 100)\(perYear ? "/yr" : "/mo")"
        }
        plan = Plan(name: subscription.planName ?? match?.name ?? "Meadow", price: price)
    }

    private func loadIntegrations() async {
        if let accounts = try? await api.integrations() {
            strava = accounts.first { $0.platform == "strava" }
        }
    }
}

struct AccountPage: View {
    let user: User

    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var store: AccountPageStore
    @State private var webPage: WebPage?
    @State private var isEditingName = false
    @State private var isEditingEmail = false

    init(user: User, session: SessionStore) {
        self.user = user
        _store = State(initialValue: AccountPageStore(api: session.api))
    }

    init(user: User, store: AccountPageStore) {
        self.user = user
        _store = State(initialValue: store)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 40) {
                MeadowPanel {
                    if let plan = store.plan {
                        MeadowPanelButton(title: "Your Plan - \(plan.name)", caption: plan.price ?? " ") {
                            webPage = .membership
                        } leading: {
                            Image("IconPlan").frame(width: 24)
                        }
                        MeadowPanelDivider(leadingInset: 52)
                    }
                    MeadowPanelButton(title: "Email", caption: user.email) {
                        isEditingEmail = true
                    } leading: {
                        MeadowPanelIcon(systemName: "envelope.fill")
                    }
                    MeadowPanelDivider(leadingInset: 52)
                    MeadowPanelButton(title: "Name", caption: user.name.flatMap { $0.isEmpty ? nil : $0 } ?? "Add your name") {
                        isEditingName = true
                    } leading: {
                        MeadowPanelIcon(systemName: "person.fill")
                    }
                }

                MeadowPanel {
                    MeadowPanelButton(title: "Strava", caption: stravaCaption) {
                        webPage = .strava
                    } leading: {
                        Image("StravaIcon")
                            .resizable()
                            .frame(width: 44, height: 44)
                            .clipShape(.rect(cornerRadius: 8))
                    }
                }

                MeadowPanel {
                    MeadowPanelButton(title: "Contact support") {
                        openURL(URL(string: "mailto:help@meadow.so")!)
                    }
                    MeadowPanelDivider()
                    // Figma's danger/500.
                    MeadowPanelButton(title: "Sign out", titleColor: Color.Meadow.red) {
                        session.signOut()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
        }
        .meadowPageChrome(title: "Account")
        .task { await store.load() }
        .refreshable { await store.load() }
        .sheet(item: $webPage, onDismiss: { Task { await store.load() } }) { page in
            MeadowWebSheet(page: page)
        }
        .sheet(isPresented: $isEditingName) {
            TextEditSheet(
                title: "Change name",
                initialValue: user.name ?? "",
                placeholder: "Name",
                errorMessage: nil
            ) { name in
                session.updateUser(try await session.api.renameUser(name))
            }
        }
        .sheet(isPresented: $isEditingEmail) {
            ChangeEmailSheet()
        }
    }

    private var stravaCaption: String {
        guard let strava = store.strava else { return "Sync your Meadow workouts" }
        return strava.email ?? "Connected"
    }
}

// MARK: Edit sheets

/// One text field and Save (Rename, Change name). `onSave` throws to show an error.
struct TextEditSheet: View {
    let title: String
    let initialValue: String
    let placeholder: String
    /// Shown instead of the server's message, if set.
    let errorMessage: String?
    let onSave: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isSaving = false
    @State private var error: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                MeadowTextField(placeholder: placeholder, text: $text, autocapitalization: .words)
                    .focused($isFocused)
                    .submitLabel(.done)
                    .onSubmit { Task { await save() } }
                if let error { MeadowErrorText(error) }
                Button("Save") { Task { await save() } }
                    .meadowStyle(isLoading: isSaving)
                    .disabled(trimmed.isEmpty)
                Spacer()
            }
            .padding(16)
            .background(Color.Meadow.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(260)])
        .onAppear {
            text = initialValue
            isFocused = true
        }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() async {
        guard !trimmed.isEmpty, !isSaving else { return }
        isSaving = true
        error = nil
        do {
            try await onSave(trimmed)
            dismiss()
        } catch {
            self.error = errorMessage ?? error.localizedDescription
        }
        isSaving = false
    }
}

/// meadow-web's UpdateEmailModal: new address, then the code we email to it.
struct ChangeEmailSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var code = ""
    /// Set once the code is sent.
    @State private var pendingEmail: String?
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let pendingEmail {
                    Text("We just sent a confirmation code to \(pendingEmail). Please enter it below to finish changing your email.")
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                    MeadowTextField.oneTimeCode($code)
                } else {
                    MeadowTextField(
                        placeholder: "yournewemail@gmail.com",
                        text: $email,
                        contentType: .emailAddress,
                        keyboard: .emailAddress,
                        autocapitalization: .never
                    )
                }
                if let error { MeadowErrorText(error) }
                Button(pendingEmail == nil ? "Continue" : "Confirm") { Task { await submit() } }
                    .meadowStyle(isLoading: isWorking)
                    .disabled(pendingEmail == nil ? !email.contains("@") : code.filter(\.isNumber).count < 6)
                Spacer()
            }
            .padding(16)
            .background(Color.Meadow.background)
            .navigationTitle("Change email")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func submit() async {
        isWorking = true
        error = nil
        do {
            if let pendingEmail {
                let user = try await session.api.confirmEmailUpdate(email: pendingEmail, code: code.filter(\.isNumber))
                session.updateUser(user)
                dismiss()
            } else {
                let newEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                try await session.api.requestEmailUpdate(email: newEmail)
                pendingEmail = newEmail
            }
        } catch {
            self.error = error.localizedDescription
        }
        isWorking = false
    }
}

#Preview {
    let session = SessionStore()
    NavigationStack {
        AccountPage(user: User(id: 1, email: "danielkhorrami1@gmail.com", name: "Daniel"),
                    store: .preview(api: session.api))
    }
    .environment(session)
}
