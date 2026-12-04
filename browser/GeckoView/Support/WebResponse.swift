//
//  WebResponse.swift
//  Reynard
//
//  Created by Minh Ton on 4/12/26.
//

import Foundation
import Security

public struct WebResponse {
    public let uri: String
    public let headers: [String: String]
    public let statusCode: Int
    public let redirected: Bool
    public let isSecure: Bool
    public let certificate: SecCertificate?
    public let body: InputStream?
    public let skipConfirmation: Bool
    public let requestExternalApp: Bool
    
    init(response: [String: Any?]) {
        uri = response["uri"] as? String ?? ""
        headers = response["headers"] as? [String: String] ?? [:]
        statusCode = PayloadValue.int(response["statusCode"] ?? nil) ?? 0
        redirected = PayloadValue.bool(response["redirected"] ?? nil) ?? false
        isSecure = PayloadValue.bool(response["isSecure"] ?? nil) ?? false
        certificate = (response["certificate"] as? Data).flatMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        body = response["body"] as? InputStream
        skipConfirmation = PayloadValue.bool(response["skipConfirmation"] ?? nil) ?? false
        requestExternalApp = PayloadValue.bool(response["requestExternalApp"] ?? nil) ?? false
    }
    
    public func header(_ name: String) -> String? {
        return headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
    
    public func setReadTimeout(_ timeout: TimeInterval) {
        (body as? GeckoInputStream)?.readTimeout = timeout
    }
}
