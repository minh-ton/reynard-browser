//
//  GeckoWebExecutor.swift
//  Reynard
//
//  Created by Minh Ton on 3/12/26.
//

import Foundation
import Network

public class GeckoWebExecutor {
    @MainActor
    public static func fetch(_ request: WebRequest, flags: GeckoFetchFlags = []) async throws -> WebResponse {
        let uri = request.uri.lowercased()
        guard uri.hasPrefix("http") || uri.hasPrefix("blob") else {
            throw WebRequestError(kind: .unknownProtocol, uri: request.uri)
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            GeckoViewFetch(request.payload, flags) { response, error in
                if let response = response as? [String: Any?] {
                    continuation.resume(returning: WebResponse(response: response))
                } else {
                    continuation.resume(throwing: WebRequestError(message: error as? [String: Any?]))
                }
            }
        }
    }
    
    @MainActor
    public static func resolve(_ host: String) async throws -> [any IPAddress] {
        return try await withCheckedThrowingContinuation { continuation in
            GeckoViewResolve(host) { addresses in
                guard let addresses else {
                    continuation.resume(throwing: WebRequestError(kind: .unknownHost, uri: host))
                    return
                }
                continuation.resume(returning: addresses.compactMap { address -> (any IPAddress)? in
                    return address.count == 4 ? IPv4Address(address) : IPv6Address(address)
                })
            }
        }
    }
    
    @MainActor
    public static func speculativeConnect(_ uri: String) {
        GeckoViewSpeculativeConnect(uri)
    }
}
