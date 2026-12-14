//
//  AppConfig.swift
//  MeadowHub
//

import Foundation

enum AppConfig {
    /// meadow-backend. Override in the scheme with MEADOW_API_BASE_URL
    /// (e.g. http://localhost:3000/api) for local development.
    static let apiBaseURL = url(env: "MEADOW_API_BASE_URL", default: "https://api.meadow.so/api")

    /// meadow-web, used for the subscribe hand-off. Override with MEADOW_WEB_BASE_URL.
    static let webBaseURL = url(env: "MEADOW_WEB_BASE_URL", default: "https://meadow.so")

    /// Custom URL scheme meadow-web redirects iPhones to (see Info.plist).
    static let urlScheme = "meadowhub"

    private static func url(env key: String, default fallback: String) -> URL {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment[key], let url = URL(string: override) {
            return url
        }
        #endif
        return URL(string: fallback)!
    }
}
