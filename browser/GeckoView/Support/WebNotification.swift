//
//  WebNotification.swift
//  Reynard
//
//  Created by Minh Ton on 6/12/26.
//

import Foundation

public struct WebNotification {
    public let tag: String
    public let title: String
    public let text: String
    public let source: String
    public let silent: Bool
    
    public func show() {
        GeckoViewNotifyAlertListener(tag, .show)
    }
    
    public func click() {
        GeckoViewNotifyAlertListener(tag, .click)
    }
    
    public func dismiss() {
        GeckoViewNotifyAlertListener(tag, .finished)
    }
}
