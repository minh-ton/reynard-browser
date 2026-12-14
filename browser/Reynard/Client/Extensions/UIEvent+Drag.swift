//
//  UIEvent+Drag.swift
//  Reynard
//
//  Created by Minh Ton on 14/12/26.
//

import UIKit

extension UIEvent {
    private static let dragEventType = 9
    
    var isDragEvent: Bool {
        return type.rawValue == Self.dragEventType
    }
}
