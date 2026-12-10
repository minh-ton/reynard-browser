//
//  SafariWebExtensionHandler.swift
//  Reynard
//
//  Created by Minh Ton on 10/12/26.
//

import Foundation

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        context.completeRequest(returningItems: nil)
    }
}
