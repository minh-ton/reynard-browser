//
//  WebRequest.swift
//  Reynard
//
//  Created by Minh Ton on 4/12/26.
//

import Foundation

public struct WebRequest {
    public var uri: String
    public private(set) var headers: [String: String] = [:]
    public var method = "GET"
    public var body: Data?
    public var cacheMode: GeckoCacheMode = .default
    public var referrer: String?
    public var beConservative = false
    
    var payload: [String: Any] {
        var payload: [String: Any] = [
            "uri": uri,
            "headers": headers,
            "method": method,
            "cacheMode": cacheMode.rawValue,
            "beConservative": beConservative,
        ]
        payload["body"] = body
        payload["referrer"] = referrer
        return payload
    }
    
    public init(uri: String) {
        self.uri = uri
    }
    
    // MARK: - Headers
    
    public mutating func header(_ key: String, _ value: String) {
        headers[existingKey(for: key) ?? key] = value
    }
    
    public mutating func addHeader(_ key: String, _ value: String) {
        let key = existingKey(for: key) ?? key
        headers[key] = headers[key].map { "\($0), \(value)" } ?? value
    }
    
    private func existingKey(for key: String) -> String? {
        return headers.keys.first { $0.caseInsensitiveCompare(key) == .orderedSame }
    }
}
