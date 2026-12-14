//
//  LoginSteps.swift
//  MeadowHub
//

import SwiftUI

struct LoginEmailView: View {
    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        EmailStepView(title: "Let’s log in. What’s your email?") { email in
            let response = try await session.api.requestLoginCode(email: email)
            flow.push(.loginCode(email: email, loginCodeId: response.loginCodeId))
        }
    }
}

struct LoginCodeView: View {
    let email: String
    @State var loginCodeId: String

    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        CodeStepView(email: email) { code in
            let auth = try await session.api.exchangeLoginCode(loginCodeId: loginCodeId, code: code)
            session.signIn(auth)
            flow.finish()
        } resend: {
            loginCodeId = try await session.api.requestLoginCode(email: email).loginCodeId
        }
    }
}
