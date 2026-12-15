//
//  CodeStepView.swift
//  MeadowHub
//
//  "What's the login code we just sent you?" for both log in and setup.
//

import SwiftUI

struct CodeStepView: View {
    let email: String
    let submit: (_ code: String) async throws -> Void
    /// Emails a fresh code (the previous one stops working).
    let resend: () async throws -> Void

    @State private var code = ""
    @State private var isSubmitting = false
    @State private var isResending = false
    @State private var errorMessage: String?
    @State private var didResend = false
    @FocusState private var isFocused: Bool

    private static let codeLength = 6

    var body: some View {
        OnboardingStepPage(
            title: "What’s the login code we just sent you?",
            subtitle: email,
            errorMessage: errorMessage
        ) {
            MeadowTextField.oneTimeCode($code)
                .focused($isFocused)
                .onChange(of: code) { _, newValue in
                    let digits = String(newValue.filter(\.isNumber).prefix(Self.codeLength))
                    if digits != newValue { code = digits }
                    // Autofill from Mail drops in all six digits at once.
                    if digits.count == Self.codeLength { continueTapped() }
                }
            Button("Continue", action: continueTapped)
                .meadowStyle(isLoading: isSubmitting)
                .disabled(code.count < Self.codeLength)
            Button(didResend ? "Sent! Check your email" : "Send a new code", action: resendTapped)
                .meadowStyle(.tertiary, isLoading: isResending)
                .disabled(isSubmitting || didResend)
        }
        .onAppear { isFocused = true }
    }

    private func continueTapped() {
        guard code.count == Self.codeLength, !isSubmitting else { return }
        errorMessage = nil
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                try await submit(code)
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
                code = ""
            }
        }
    }

    private func resendTapped() {
        errorMessage = nil
        isResending = true
        Task {
            do {
                try await resend()
            } catch {
                isResending = false
                errorMessage = error.localizedDescription
                return
            }
            // Stop the spinner now; the 30 seconds below only keep the button disabled.
            isResending = false
            code = ""
            didResend = true
            try? await Task.sleep(for: .seconds(30))
            didResend = false
        }
    }
}

#Preview {
    NavigationStack {
        CodeStepView(email: "shrey@meadow.so", submit: { _ in }, resend: {})
    }
}
