//
//  RegistrationToken.swift
//  MeadowHub
//

import Foundation

/// The token a Meadow shows while waiting to be activated. Its QR code encodes
/// `https://meadow.so/app/activation/start?token=123456`.
enum RegistrationToken {
    static func parse(_ string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if isToken(trimmed) { return trimmed }
        return URL(string: trimmed).flatMap(parse(url:))
    }

    /// Accepts the QR's https link and `meadowhub://activate?token=…`.
    static func parse(url: URL) -> String? {
        let isWebLink = url.host()?.hasSuffix("meadow.so") == true && url.path().hasPrefix("/app/activation/start")
        let isAppLink = url.scheme == AppConfig.urlScheme && url.host() == "activate"
        guard isWebLink || isAppLink else { return nil }

        let token = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "token" }?.value
        return token.flatMap { isToken($0) ? $0 : nil }
    }

    private static func isToken(_ value: String) -> Bool {
        (4...12).contains(value.count) && value.allSatisfy(\.isNumber)
    }
}
