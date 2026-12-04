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
    
    init(response: [AnyHashable: Any]) {
        uri = response["uri"] as? String ?? ""
        headers = response["headers"] as? [String: String] ?? [:]
        statusCode = PayloadValue.int(response["statusCode"]) ?? 0
        redirected = PayloadValue.bool(response["redirected"]) ?? false
        isSecure = PayloadValue.bool(response["isSecure"]) ?? false
        certificate = (response["certificate"] as? Data).flatMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        body = response["body"] as? InputStream
    }
    
    public func setReadTimeout(_ timeout: TimeInterval) {
        (body as? GeckoInputStream)?.readTimeout = timeout
    }
}
