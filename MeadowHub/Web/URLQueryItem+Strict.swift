//
//  URLQueryItem+Strict.swift
//  MeadowHub
//

import Foundation

extension URLQueryItem {
    /// Percent-encodes everything but unreserved characters, so "+" and "&"
    /// survive web servers that read "+" as a space. Use with `percentEncodedQueryItems`.
    static func strict(_ name: String, _ value: String) -> URLQueryItem {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return URLQueryItem(name: name, value: value.addingPercentEncoding(withAllowedCharacters: allowed))
    }
}
