//
//  APIClient.swift
//  MeadowHub
//
//  Talks to meadow-backend with a bearer token. The backend also sets an
//  httpOnly cookie for the website; the app ignores cookies entirely.
//

import Foundation

enum APIError: LocalizedError {
    /// The backend answered with an error; `message` is its user-facing `{ message }`.
    case server(status: Int, message: String)
    case network
    case decoding

    var errorDescription: String? {
        switch self {
        case .server(_, let message): message
        case .network: "Please double check your network connection"
        case .decoding: "Something went wrong, please try again"
        }
    }

    var isUnauthorized: Bool {
        if case .server(let status, _) = self { return status == 401 || status == 403 }
        return false
    }
}

final class APIClient: Sendable {
    private let baseURL: URL
    private let session: URLSession
    private let tokenProvider: @Sendable () -> String?

    init(baseURL: URL = AppConfig.apiBaseURL, tokenProvider: @escaping @Sendable () -> String?) {
        self.baseURL = baseURL
        self.tokenProvider = tokenProvider

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: configuration)
    }

    func get<Response: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> Response {
        try await send("GET", path, query: query, body: Optional<EmptyBody>.none)
    }

    func post<Response: Decodable>(_ path: String, body: some Encodable) async throws -> Response {
        try await send("POST", path, body: body)
    }

    /// A POST whose parameters go in the query string.
    func post<Response: Decodable>(_ path: String, query: [String: String]) async throws -> Response {
        try await send("POST", path, query: query, body: Optional<EmptyBody>.none)
    }

    func put<Response: Decodable>(_ path: String, body: some Encodable) async throws -> Response {
        try await send("PUT", path, body: body)
    }

    func delete(_ path: String) async throws {
        let _: EmptyResponse = try await send("DELETE", path, body: Optional<EmptyBody>.none)
    }

    /// PUTs raw bytes to a signed object-store URL (no auth header).
    func upload(_ data: Data, to url: URL, contentType: String) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        let response: URLResponse
        do {
            (_, response) = try await session.upload(for: request, from: data)
        } catch {
            throw APIError.network
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else { throw APIError.server(status: status, message: "Could not upload the photo, please try again") }
    }

    private func send<Response: Decodable>(
        _ method: String,
        _ path: String,
        query: [String: String] = [:],
        body: (some Encodable)?
    ) async throws -> Response {
        var url = baseURL.appending(path: path)
        if !query.isEmpty {
            url.append(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = tokenProvider() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.network
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.message
            throw APIError.server(status: status, message: message ?? "Something went wrong, please try again")
        }

        if Response.self == EmptyResponse.self {
            return EmptyResponse() as! Response
        }

        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }
}

struct EmptyBody: Encodable {}
struct EmptyResponse: Decodable {}
private struct ErrorBody: Decodable { let message: String? }
