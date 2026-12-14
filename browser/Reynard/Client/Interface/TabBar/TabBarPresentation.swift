//
//  TabBarPresentation.swift
//  Reynard
//
//  Created by Minh Ton on 10/6/26.
//

import UIKit

final class TabBarPresentation {
    private enum UX {
        static let visibilityAnimationDuration: TimeInterval = 0.25
    }
    
    private unowned let tabBar: TabBar
    
    init(tabBar: TabBar) {
        self.tabBar = tabBar
    }
    
    func setVisibility(_ visibility: TabBar.Visibility, animated: Bool) {
        guard visibility != tabBar.visibility else {
            return
        }
        
        if visibility == .visible {
            tabBar.isHidden = false
        }
        
        let applyVisibility = {
            self.tabBar.applyVisibility(visibility)
            self.tabBar.superview?.layoutIfNeeded()
        }
        
        if animated, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: UX.visibilityAnimationDuration,
                animations: applyVisibility,
                completion: { [weak self] _ in
                    self?.finishVisibilityChange(to: visibility)
                }
            )
        } else {
            applyVisibility()
            finishVisibilityChange(to: visibility)
        }
    }
    
    private func finishVisibilityChange(to visibility: TabBar.Visibility) {
        guard tabBar.visibility == visibility else {
            return
        }
        tabBar.isHidden = visibility != .visible
    }
}
