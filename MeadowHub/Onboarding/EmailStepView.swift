//
//  EmailStepView.swift
//  MeadowHub
//
//  "What's your email?" for both log in and setup.
//

import SwiftUI

struct EmailStepView: View {
    let title: String
    /// Sends the code. Throwing shows the error under the field.
    let submit: (_ email: String) async throws -> Void

    @State private var email = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        OnboardingStepPage(title: title, errorMessage: errorMessage) {
            MeadowTextField.email($email)
                .focused($isFocused)
                .submitLabel(.continue)
                .onSubmit(continueTapped)
            Button("Continue", action: continueTapped)
                .meadowStyle(isLoading: isSubmitting)
                .disabled(trimmedEmail.isEmpty)
        }
        .onAppear { isFocused = true }
    }

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func continueTapped() {
        guard !trimmedEmail.isEmpty, !isSubmitting else { return }
        errorMessage = nil
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                try await submit(trimmedEmail)
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    NavigationStack {
        EmailStepView(title: "Let’s log in. What’s your email?") { _ in }
    }
}
