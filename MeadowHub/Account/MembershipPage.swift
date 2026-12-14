//
//  MembershipPage.swift
//  MeadowHub
//
//  meadow-web's /app/account/membership and /membership/plans: the plan, this
//  period's data, and Stripe's pages for top-ups, cards, upgrades and
//  cancelling (those stay Stripe's, in an in-app Safari sheet).
//

import SwiftUI

@Observable
final class MembershipStore {
    enum State {
        case loading
        case failed(String)
        case loaded(SubscriptionResponse, [SubscriptionPlansResponse.Plan])
    }

    private(set) var state: State = .loading
    /// Which Stripe page is being fetched (shows a spinner on its row).
    private(set) var opening: MeadowAPI.StripePage?
    private(set) var error: String?

    let api: MeadowAPI

    init(api: MeadowAPI) {
        self.api = api
    }

    #if DEBUG
    private var isPreview = false

    static func preview(api: MeadowAPI) -> MembershipStore {
        let store = MembershipStore(api: api)
        store.isPreview = true
        var subscription = SubscriptionResponse.Subscription(status: "active", planName: "Meadow+", price: "p2", period: "month")
        subscription.dataPeriodEnd = Date.now.timeIntervalSince1970 + 12 * 86_400
        subscription.dataPeriodAllowanceMB = 5_000
        subscription.dataPeriodUsedMB = 1_830
        var response = SubscriptionResponse(subscription: subscription)
        response.cardBrand = "visa"
        response.cardLastFour = "4242"
        store.state = .loaded(response, [
            .init(id: "pln_0VSka7I34fKKue0prJPSYcCvaXJM", name: "Meadow", description: nil, priceAmount: 1_000, dataAllowanceMB: 1_000),
            .init(id: "p2", name: "Meadow+", description: nil, priceAmount: 2_000, dataAllowanceMB: 5_000),
            .init(id: "pln_0VOAV0de4fKKue2RFqhthMd6vY1N", name: "Meadow Unlimited", description: nil, priceAmount: 3_000, dataAllowanceMB: -1),
        ])
        return store
    }
    #endif

    func reset() {
        state = .loading
        opening = nil
        error = nil
    }

    /// Plan name and price for the account page's row, once loaded.
    var plan: AccountPageStore.Plan? {
        guard case .loaded(let response, let plans) = state, let subscription = response.subscription else { return nil }
        let match = plans.first { $0.id == subscription.price }
        var price: String?
        if let cents = match?.priceAmount {
            let perYear = subscription.period?.lowercased().contains("year") == true
            price = "$\(cents / 100)\(perYear ? "/yr" : "/mo")"
        }
        return .init(name: subscription.planName ?? match?.name ?? "Meadow", price: price)
    }

    /// Refreshes in place: what's already shown stays up (no spinner) until
    /// the new answer arrives.
    func load() async {
        #if DEBUG
        if isPreview { return }
        #endif
        do {
            async let subscription = api.activeSubscription()
            async let plans = api.subscriptionPlans()
            state = .loaded(try await subscription, try await plans)
        } catch {
            if case .loaded = state { return }
            state = .failed(error.localizedDescription)
        }
    }

    /// Stripe sends people back here when they're done; they close the sheet themselves.
    func url(for page: MeadowAPI.StripePage) async -> URL? {
        opening = page
        error = nil
        defer { opening = nil }
        do {
            return try await api.stripeURL(page, callbackURL: "https://meadow.so/app/account/membership")
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }
}

struct MembershipPage: View {
    @Environment(OnboardingFlow.self) private var flow
    @State private var store: MembershipStore
    @State private var stripe: URL?

    init(session: SessionStore) {
        _store = State(initialValue: session.membership)
    }

    init(store: MembershipStore) {
        _store = State(initialValue: store)
    }

    var body: some View {
        Group {
            switch store.state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                MeadowErrorText(message).padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let response, let plans):
                if let subscription = response.subscription {
                    ScrollView { loaded(response, subscription: subscription, plans: plans) }
                } else {
                    Text("You don’t have a Meadow plan yet.")
                        .meadowFont(.bodyRegular)
                        .foregroundStyle(Color.Meadow.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .meadowPageChrome(title: "Your plan")
        .task { await store.load() }
        .refreshable { await store.load() }
        .sheet(item: $stripe, onDismiss: { Task { await store.load() } }) { url in
            SafariView(url: url).ignoresSafeArea()
        }
    }

    private func loaded(_ response: SubscriptionResponse, subscription: SubscriptionResponse.Subscription,
                        plans: [SubscriptionPlansResponse.Plan]) -> some View {
        let current = plans.first { $0.id == subscription.price }
        let scheduled = subscription.scheduledUgradePlanId.flatMap { id in plans.first { $0.id == id } }
        let voucher = MembershipMath.activeVoucher(response.voucher, startedAt: subscription.createdAt)

        return VStack(spacing: 8) {
            PlanUsagePanel(subscription: subscription, price: (scheduled ?? current)?.priceAmount)

            if let scheduled {
                MeadowPanel {
                    Label {
                        Text("Upgrading to \(scheduled.name)" + (subscription.dataPeriodEnd.map { " on \(MembershipMath.monthDay($0))" } ?? ""))
                    } icon: {
                        Image(systemName: "arrow.up")
                    }
                    .meadowFont(.bodyRegular)
                    .foregroundStyle(Color.Meadow.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
            }

            MeadowPanel {
                stripeRow("Top up data", caption: "Get more data to use immediately", icon: "plus", page: .topUp)
                MeadowPanelDivider(leadingInset: 52)
                MeadowPanelButton(
                    title: "View available plans",
                    caption: MembershipMath.upgradeCaption(subscription: subscription, plans: plans, voucher: voucher)
                ) {
                    flow.push(.membershipPlans)
                } leading: {
                    MeadowPanelIcon(systemName: "gift.fill")
                }
                MeadowPanelDivider(leadingInset: 52)
                stripeRow(
                    "Update card",
                    caption: response.cardBrand.flatMap { brand in
                        response.cardLastFour.map { "\(brand.prefix(1).uppercased() + brand.dropFirst()) \($0)" }
                    } ?? "Manage your payment method",
                    icon: "creditcard.fill", page: .billing
                )
                MeadowPanelDivider(leadingInset: 52)
                stripeRow("Manage subscription", caption: "Cancel or view more info", icon: "gearshape.fill", page: .manage)
            }
            .padding(.top, 16)

            if let error = store.error { MeadowErrorText(error).padding(.top, 8) }
        }
        .padding(16)
    }

    private func stripeRow(_ title: String, caption: String, icon: String, page: MeadowAPI.StripePage) -> some View {
        MeadowPanelButton(title: title, caption: caption) {
            Task { stripe = await store.url(for: page) }
        } leading: {
            if store.opening == page {
                ProgressView().frame(width: 24)
            } else {
                MeadowPanelIcon(systemName: icon)
            }
        }
        .disabled(store.opening != nil)
    }
}

/// The plan name, its status line and the data bar.
private struct PlanUsagePanel: View {
    let subscription: SubscriptionResponse.Subscription
    let price: Int?

    var body: some View {
        let allowance = subscription.dataPeriodAllowanceMB ?? 0
        let used = min(subscription.dataPeriodUsedMB ?? 0, allowance)
        let status = MembershipMath.statusCaption(subscription, price: price)

        MeadowPanel {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(subscription.planName ?? "Meadow")
                        .meadowFont(.title3)
                        .foregroundStyle(Color.Meadow.blue)
                    if let status {
                        Text(status.text)
                            .meadowFont(.footnote1)
                            .foregroundStyle(status.isError ? Color.Meadow.danger : Color.Meadow.textSecondary)
                    }
                }
                if allowance > 0 {
                    ProgressView(value: used, total: allowance)
                        .tint(Color.Meadow.blue)
                        .background(Color.Meadow.neutral200)
                        .scaleEffect(y: 2)
                        .clipShape(.capsule)
                    Text("\(MembershipMath.gigabytes(used))GB / \(MembershipMath.gigabytes(allowance))GB used this period")
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }
}

// MARK: Plans

/// meadow-web's /app/account/membership/plans ("Upgrade").
struct MembershipPlansPage: View {
    @State private var store: MembershipStore
    @State private var stripe: URL?
    @State private var upgrading: String?

    init(session: SessionStore) {
        _store = State(initialValue: session.membership)
    }

    init(store: MembershipStore) {
        _store = State(initialValue: store)
    }

    var body: some View {
        Group {
            switch store.state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                MeadowErrorText(message).padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let response, let plans):
                ScrollView { content(response, plans: plans) }
            }
        }
        .meadowPageChrome(title: "Upgrade")
        .task { await store.load() }
        .sheet(item: $stripe, onDismiss: { Task { await store.load() } }) { url in
            SafariView(url: url).ignoresSafeArea()
        }
    }

    private func content(_ response: SubscriptionResponse, plans: [SubscriptionPlansResponse.Plan]) -> some View {
        let subscription = response.subscription
        let months = MembershipMath.voucherMonthsRemaining(response.voucher, startedAt: subscription?.createdAt)
        let voucher = months == 0 ? nil : response.voucher

        return VStack(spacing: 24) {
            if voucher != nil {
                MeadowPanel {
                    Text(months == nil
                         ? "All plans are discounted for as long as you’re a member due to your pre-order bonus!"
                         : "All plans are discounted for the next \(months == 1 ? "month" : "\(months!) months") due to your pre-order bonus!")
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
            ForEach(plans) { plan in
                planCard(plan, subscription: subscription, voucher: voucher)
            }
            if let error = store.error { MeadowErrorText(error) }
        }
        .padding(16)
    }

    private func planCard(_ plan: SubscriptionPlansResponse.Plan, subscription: SubscriptionResponse.Subscription?,
                          voucher: SubscriptionResponse.Voucher?) -> some View {
        let style = MembershipMath.style(plan.id)
        let base = plan.priceAmount ?? 0
        let discounted = base - MembershipMath.discount(voucher, basePrice: base)
        let isCurrent = subscription?.price == plan.id
        let isScheduled = subscription?.scheduledUgradePlanId == plan.id

        return MeadowPanel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(plan.name).meadowFont(.title3).foregroundStyle(style.color)
                    Spacer()
                    if plan.id == MembershipMath.mostPopular {
                        Text("Most popular")
                            .meadowFont(.footnote1)
                            .foregroundStyle(Color.Meadow.neutral50)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(Color.Meadow.orange, in: .capsule)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("$\(MembershipMath.price(discounted))/mo")
                        .meadowFont(.bodyMedium)
                        .foregroundStyle(Color.Meadow.textPrimary)
                    if discounted < base {
                        Text("$\(MembershipMath.price(base))")
                            .strikethrough()
                            .meadowFont(.footnote1)
                            .foregroundStyle(Color.Meadow.textSecondary)
                    }
                }
                Text(style.description ?? plan.description ?? "")
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.textPrimary)

                if isCurrent {
                    Text("Your current plan")
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.textSecondary)
                } else if isScheduled {
                    Button(subscription?.dataPeriodEnd.map { "Upgrading on \(MembershipMath.monthDay($0))" } ?? "Scheduled to renew") {}
                        .buttonStyle(PlanButtonStyle(color: style.color))
                        .disabled(true)
                } else {
                    Button("Upgrade") {
                        Task {
                            upgrading = plan.id
                            stripe = await store.url(for: .upgrade)
                            upgrading = nil
                        }
                    }
                    .buttonStyle(PlanButtonStyle(color: style.color, isLoading: upgrading == plan.id))
                    .disabled(upgrading != nil)
                }
            }
            .padding(16)
        }
    }
}

private struct PlanButtonStyle: ButtonStyle {
    let color: Color
    var isLoading = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .meadowFont(.bodyMedium)
            .foregroundStyle(Color.Meadow.neutral50)
            .opacity(isLoading ? 0 : 1)
            .overlay { if isLoading { ProgressView().tint(.white) } }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(color.opacity(configuration.isPressed ? 0.85 : 1), in: .rect(cornerRadius: 12))
    }
}

/// The web's membership helpers (vouchers.ts, membership/index.tsx, plans.tsx).
enum MembershipMath {
    static let mostPopular = "pln_0VOAV0de4fKKue2RFqhthMd6vY1N"

    static func style(_ planId: String) -> (color: Color, description: String?) {
        switch planId {
        case "pln_0VSka7I34fKKue0prJPSYcCvaXJM":
            (Color.Meadow.blue, "1GB data, unlimited calls and texts. Best for occasional Meadow use or just starting out.")
        case "pln_0VSka4JC4fKKue3aLSOr2KD9VX2b":
            (Color.Meadow.green, "5GB data, unlimited calls and texts. Perfect for taking your Meadow out a few times a week.")
        case mostPopular:
            (Color.Meadow.orange, "Unlimited data, calls and texts. Made for those who step out with the Meadow daily.")
        default:
            (Color.Meadow.textPrimary, nil)
        }
    }

    /// Cents → "20" or "19.99".
    static func price(_ cents: Int) -> String {
        cents % 100 == 0 ? "\(cents / 100)" : String(format: "%.2f", Double(cents) / 100)
    }

    /// MB → "1.8" / "5".
    static func gigabytes(_ mb: Double) -> String {
        let gb = mb / 1000
        return gb.formatted(.number.precision(.fractionLength(0...1)))
    }

    static func monthDay(_ seconds: Double) -> String {
        let date = Date(timeIntervalSince1970: seconds)
        let day = Calendar.current.component(.day, from: date)
        let suffix = switch day {
        case 11, 12, 13: "th"
        default: switch day % 10 { case 1: "st"; case 2: "nd"; case 3: "rd"; default: "th" }
        }
        return date.formatted(.dateTime.month(.wide)) + " \(day)\(suffix)"
    }

    static func statusCaption(_ subscription: SubscriptionResponse.Subscription, price: Int?) -> (text: String, isError: Bool)? {
        let renews = subscription.dataPeriodEnd.map { monthDay($0) }
        switch subscription.status {
        case "paymentFailed":
            return (renews.map { "Payment failed. Update your card to avoid cancellation on \($0)." }
                    ?? "Payment failed. Update your card to avoid cancellation.", true)
        case "canceled":
            return (renews.map { "Scheduled to cancel \($0)" } ?? "Scheduled to cancel", true)
        case "ended":
            return ("Your membership has ended", true)
        case "restricted":
            return ("Your membership is restricted. Contact support for help.", true)
        case "active":
            guard let price, let renews else { return nil }
            return ("Next $\(self.price(price)) payment on \(renews)", false)
        default:
            return nil
        }
    }

    static func discount(_ voucher: SubscriptionResponse.Voucher?, basePrice: Int) -> Int {
        guard let voucher else { return 0 }
        if let amount = voucher.priceDiscount, amount > 0 { return min(amount, basePrice) }
        if let percent = voucher.priceDiscountPercentage, percent > 0 {
            return min(Int((Double(basePrice) * percent / 100).rounded()), basePrice)
        }
        return 0
    }

    /// nil = forever (or no voucher).
    static func voucherMonthsRemaining(_ voucher: SubscriptionResponse.Voucher?, startedAt: Double?) -> Int? {
        guard let voucher, voucher.recurrenceType != "forever" else { return nil }
        let duration = voucher.recurrenceDurationInMonths ?? 1
        let elapsed = startedAt.map {
            Calendar.current.dateComponents([.month], from: Date(timeIntervalSince1970: $0), to: .now).month ?? 0
        } ?? 0
        return max(duration - elapsed, 0)
    }

    static func activeVoucher(_ voucher: SubscriptionResponse.Voucher?, startedAt: Double?) -> SubscriptionResponse.Voucher? {
        voucherMonthsRemaining(voucher, startedAt: startedAt) == 0 ? nil : voucher
    }

    static func dataCaption(_ plan: SubscriptionPlansResponse.Plan) -> String {
        guard let mb = plan.dataAllowanceMB, mb != -1 else { return "unlimited data" }
        return "\(gigabytes(mb))GB of data"
    }

    static func upgradeCaption(subscription: SubscriptionResponse.Subscription, plans: [SubscriptionPlansResponse.Plan],
                               voucher: SubscriptionResponse.Voucher?) -> String {
        let fallback = "See all membership plans"
        if subscription.scheduledUgradePlanId != nil { return "Upgrade or downgrade your plan" }
        guard let current = plans.first(where: { $0.id == subscription.price }), let currentPrice = current.priceAmount else { return fallback }
        guard let next = plans.filter({ ($0.priceAmount ?? 0) > currentPrice }).min(by: { ($0.priceAmount ?? 0) < ($1.priceAmount ?? 0) }),
              let nextPrice = next.priceAmount
        else { return fallback }
        let difference = (nextPrice - discount(voucher, basePrice: nextPrice)) - (currentPrice - discount(voucher, basePrice: currentPrice))
        let data = dataCaption(next)
        if difference <= 0 { return data.prefix(1).uppercased() + data.dropFirst() + " at no extra cost" }
        return "$\(price(difference)) more for \(data)"
    }
}

#Preview {
    let session = SessionStore()
    NavigationStack {
        MembershipPage(store: .preview(api: session.api))
    }
    .environment(OnboardingFlow())
}
