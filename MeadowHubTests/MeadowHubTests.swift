//
//  MeadowHubTests.swift
//  MeadowHubTests
//
//  Created by Shreyas Narlanka on 11/3/26.
//

import Foundation
import Testing
@testable import MeadowHub

struct RegistrationTokenTests {
    @Test func parsesTheMeadowQRCode() {
        #expect(RegistrationToken.parse("https://meadow.so/app/activation/start?token=482913") == "482913")
    }

    @Test func parsesTheAppLinkFromTheWebsite() {
        let url = URL(string: "meadowhub://activate?token=482913")!
        #expect(RegistrationToken.parse(url: url) == "482913")
    }

    @Test func acceptsATypedCode() {
        #expect(RegistrationToken.parse(" 482913 ") == "482913")
    }

    @Test(arguments: [
        "https://example.com/app/activation/start?token=482913",
        "https://meadow.so/app/activation/start",
        "https://meadow.so/app/activation/start?token=abc",
        "meadowhub://somewhere-else?token=482913",
        "hello",
    ])
    func rejectsAnythingElse(_ input: String) {
        #expect(RegistrationToken.parse(input) == nil)
    }
}

struct AddressEncodingTests {
    @Test func sendsNullsForEmptyOptionalFields() throws {
        let address = Address(line1: "1 Main St", line2: nil, city: "Bellevue", state: nil, postalCode: "98008", country: "US")
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(address)) as! [String: Any]

        // meadow-backend's zod schema uses .nullable(), so the keys must exist.
        #expect(json["line2"] is NSNull)
        #expect(json["state"] is NSNull)
        #expect(json["city"] as? String == "Bellevue")
    }
}

struct CheckoutResultTests {
    @Test func stripeSuccessNeedsActivation() {
        let url = URL(string: "https://meadow.so/app/activation/subscribed?cs=cs_123&token=123456")!
        #expect(CheckoutResult(url: url) == .subscribed)
    }

    @Test func finalizeMeansWebAlreadyActivated() {
        let url = URL(string: "https://meadow.so/app/activation/finalize?deviceProfileId=abc-123")!
        #expect(CheckoutResult(url: url) == .activated(deviceProfileId: "abc-123"))
    }

    @Test func finalizeWithoutProfileFallsBackToActivating() {
        let url = URL(string: "https://www.meadow.so/app/activation/finalize")!
        #expect(CheckoutResult(url: url) == .subscribed)
    }

    @Test func otherPagesAndHostsAreIgnored() {
        #expect(CheckoutResult(url: URL(string: "https://meadow.so/app/activation/subscribe?token=1")!) == nil)
        #expect(CheckoutResult(url: URL(string: "https://checkout.stripe.com/c/pay/cs_123")!) == nil)
        #expect(CheckoutResult(url: URL(string: "https://evil.example/app/activation/finalize?deviceProfileId=x")!) == nil)
    }
}
