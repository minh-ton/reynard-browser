//
//  UITraitCollection+BrowserLayout.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

extension UITraitCollection {
    func hasDifferentBrowserLayout(comparedTo traitCollection: UITraitCollection) -> Bool {
        let hasDifferentSizeClass = horizontalSizeClass != traitCollection.horizontalSizeClass
        || verticalSizeClass != traitCollection.verticalSizeClass
        let hasDifferentTextMetrics = preferredContentSizeCategory != traitCollection.preferredContentSizeCategory
        || legibilityWeight != traitCollection.legibilityWeight
        let hasDifferentDisplayMetrics = displayScale != traitCollection.displayScale
        || layoutDirection != traitCollection.layoutDirection
        
        return hasDifferentSizeClass
        || hasDifferentTextMetrics
        || hasDifferentDisplayMetrics
        || hasDifferentColorAppearance(comparedTo: traitCollection)
    }
}
