//
//  PasskeyController.swift
//  Reynard
//
//  Created by Minh Ton on 10/12/26.
//

import GeckoView
import UIKit

protocol PasskeyControllerDelegate: AnyObject {
    func passkeyController(_ controller: PasskeyController, didChangeConditionalRequestOf session: GeckoSession)
}

final class PasskeyController: WebAuthnDelegate {
    private struct PendingRequest {
        let id: String
        let continuation: CheckedContinuation<[String: Any], Error>
    }
    
    weak var delegate: PasskeyControllerDelegate?
    
    private var pendingRequest: PendingRequest?
    private var conditionalRequests: [ObjectIdentifier: CheckedContinuation<Void, Error>] = [:]
    
    // MARK: - WebAuthn Requests
    
    @MainActor
    func onRequest(session: GeckoSession, request: WebAuthnRequest) async throws -> [String: Any] {
        finishPendingRequest(with: .failure(WebAuthnError(name: "AbortError")))
        
        let id = UUID().uuidString
        guard let safariURL = safariURL(for: request, id: id) else {
            throw WebAuthnError(name: "NotAllowedError")
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            pendingRequest = PendingRequest(id: id, continuation: continuation)
            UIApplication.shared.open(safariURL) { [weak self] opened in
                if !opened {
                    self?.finishPendingRequest(with: .failure(WebAuthnError(name: "NotAllowedError")))
                }
            }
        }
    }
    
    @MainActor
    func onCancel(session: GeckoSession) {
        finishPendingRequest(with: .failure(WebAuthnError(name: "AbortError")))
    }
    
    // MARK: - Conditional Requests
    
    @MainActor
    func onConditionalRequest(session: GeckoSession) async throws {
        finishConditionalRequest(of: session, with: .failure(WebAuthnError(name: "AbortError")))
        try await withCheckedThrowingContinuation { continuation in
            conditionalRequests[ObjectIdentifier(session)] = continuation
            delegate?.passkeyController(self, didChangeConditionalRequestOf: session)
        }
    }
    
    @MainActor
    func onConditionalCancel(session: GeckoSession) {
        finishConditionalRequest(of: session, with: .failure(WebAuthnError(name: "AbortError")))
    }
    
    func hasConditionalRequest(of session: GeckoSession) -> Bool {
        return conditionalRequests[ObjectIdentifier(session)] != nil
    }
    
    func resumeConditionalRequest(of session: GeckoSession) {
        finishConditionalRequest(of: session, with: .success(()))
    }
    
    func dismissConditionalRequest(of session: GeckoSession) {
        finishConditionalRequest(of: session, with: .failure(WebAuthnError(name: "AbortError")))
    }
    
    private func finishConditionalRequest(of session: GeckoSession, with result: Result<Void, Error>) {
        guard let continuation = conditionalRequests.removeValue(forKey: ObjectIdentifier(session)) else {
            return
        }
        
        continuation.resume(with: result)
        delegate?.passkeyController(self, didChangeConditionalRequestOf: session)
    }
    
    // MARK: - Safari Round Trip
    
    private func safariURL(for request: WebAuthnRequest, id: String) -> URL? {
        let message = [
            "id": id,
            "type": request.kind == .makeCredential ? "create" : "get",
            "origin": request.origin,
            "options": request.options,
        ]
        
        let isRequestingPage = request.url.hasPrefix(request.origin + "/")
        let pageURL = isRequestingPage ? request.url : request.origin + "/"
        guard let data = try? JSONSerialization.data(withJSONObject: message),
              var components = URLComponents(string: pageURL),
              let scheme = components.scheme else {
            return nil
        }
        
        let encodedMessage = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        components.scheme = "x-safari-\(scheme)"
        components.fragment = "reynard-webauthn=\(encodedMessage)"
        return components.url
    }
    
    func handleReturn(from url: URL) -> Bool {
        guard url.scheme == "reynard", url.host == "webauthn" else {
            return false
        }
        
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(of name: String) -> String? {
            return queryItems.first(where: { $0.name == name })?.value
        }
        
        guard let pendingRequest, value(of: "id") == pendingRequest.id else {
            return true
        }
        
        if let response = value(of: "response")?.data(using: .utf8),
           let credential = try? JSONSerialization.jsonObject(with: response) as? [String: Any] {
            finishPendingRequest(with: .success(credential))
        } else {
            finishPendingRequest(with: .failure(WebAuthnError(name: value(of: "error") ?? "UnknownError")))
        }
        return true
    }
    
    private func finishPendingRequest(with result: Result<[String: Any], Error>) {
        guard let pendingRequest else {
            return
        }
        
        self.pendingRequest = nil
        pendingRequest.continuation.resume(with: result)
    }
}
