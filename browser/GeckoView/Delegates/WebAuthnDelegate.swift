//
//  WebAuthnDelegate.swift
//  Reynard
//
//  Created by Minh Ton on 10/12/26.
//

import Foundation

// MARK: - WebAuthn Models

public struct WebAuthnRequest {
    public enum Kind {
        case makeCredential
        case getAssertion
    }
    
    public let kind: Kind
    public let origin: String
    public let url: String
    public let options: String
}

public struct WebAuthnError: Error {
    public let name: String
    
    public init(name: String) {
        self.name = name
    }
}

// MARK: - WebAuthn Delegate

public protocol WebAuthnDelegate: AnyObject {
    @MainActor
    func onRequest(session: GeckoSession, request: WebAuthnRequest) async throws -> [String: Any]
    
    @MainActor
    func onCancel(session: GeckoSession)
    
    @MainActor
    func onConditionalRequest(session: GeckoSession) async throws
    
    @MainActor
    func onConditionalCancel(session: GeckoSession)
}

// MARK: - WebAuthn Events

private enum WebAuthnEvents: String, CaseIterable {
    case makeCredential = "GeckoView:WebAuthn:MakeCredential"
    case getAssertion = "GeckoView:WebAuthn:GetAssertion"
    case cancel = "GeckoView:WebAuthn:Cancel"
    case conditionalGet = "GeckoView:WebAuthn:ConditionalGet"
    case conditionalGetCancel = "GeckoView:WebAuthn:ConditionalGetCancel"
}

// MARK: - WebAuthn Handler

func newWebAuthnHandler(_ session: GeckoSession) -> GeckoSessionHandler {
    GeckoSessionHandler(
        moduleName: nil,
        events: WebAuthnEvents.allCases.map(\.rawValue),
        session: session
    ) { @MainActor session, delegate, type, message in
        guard let event = WebAuthnEvents(rawValue: type) else {
            throw GeckoHandlerError("unknown message \(type)")
        }
        
        let delegate = delegate as? WebAuthnDelegate
        let kind: WebAuthnRequest.Kind
        switch event {
        case .cancel:
            delegate?.onCancel(session: session)
            return nil
        
        case .conditionalGet:
            guard let delegate else {
                throw GeckoHandlerError("NotAllowedError")
            }
            
            try await delegate.onConditionalRequest(session: session)
            return [String: Any]()
        
        case .conditionalGetCancel:
            delegate?.onConditionalCancel(session: session)
            return nil
        
        case .makeCredential:
            kind = .makeCredential
        
        case .getAssertion:
            kind = .getAssertion
        }
        
        guard let delegate,
              let origin = message?["origin"] as? String,
              let url = message?["url"] as? String,
              let options = message?["options"] as? String else {
            throw GeckoHandlerError("NotAllowedError")
        }
        
        do {
            let request = WebAuthnRequest(kind: kind, origin: origin, url: url, options: options)
            return try await delegate.onRequest(session: session, request: request)
        } catch let error as WebAuthnError {
            throw GeckoHandlerError(error.name)
        }
    }
}
