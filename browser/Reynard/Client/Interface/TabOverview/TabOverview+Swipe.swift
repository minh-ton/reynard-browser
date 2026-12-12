//
//  TabOverview+Swipe.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

extension TabOverview {
    // MARK: - Swipe Presentation
    
    func beginSwipePresentation() {
        syncItems()
        isSwipePresenting = true
        setPresentedTabLayout(.row)
        beginInteractivePresentation(offset: .zero, scale: 1)
    }
    
    func updateSwipePresentation(translation: CGPoint, barHeight: CGFloat) {
        let offset = Self.swipeOffset(for: translation, height: bounds.height, barHeight: barHeight, bottomMargin: safeAreaInsets.bottom)
        let progress = Self.progressToTabOverview(for: offset, height: bounds.height)
        setToolbarAppearance(-translation.y > bounds.height / 3 ? .pending : .hidden)
        let scale = (targetScale(for: .grid) - 1) * progress + 1
        updateInteractivePresentation(
            offset: CGPoint(
                x: (1 - scale) * bounds.width * 0.5 + offset.x,
                y: (1 - scale) * bounds.height * 0.5 + scale * offset.y * 0.5
            ),
            scale: scale,
            animated: false
        )
    }
    
    func endSwipePresentation(translation: CGPoint, velocity: CGPoint, barHeight: CGFloat, didEnd: Bool) {
        let offset = Self.swipeOffset(for: translation, height: bounds.height, barHeight: barHeight, bottomMargin: safeAreaInsets.bottom)
        let deceleration = log(UIScrollView.DecelerationRate.normal.rawValue)
        let projectedOffset = CGPoint(
            x: offset.x - velocity.x / 1000 / deceleration,
            y: offset.y - velocity.y / 1000 / deceleration
        )
        let isVertical = abs(offset.x) <= abs(offset.y)
        let projectedProgress = Self.progressToTabOverview(for: projectedOffset, height: bounds.height)
        let opensTabOverview = didEnd && isVertical && projectedProgress >= 0.5
        
        endInteractivePresentation()
        if opensTabOverview {
            setToolbarAppearance(.presented)
            setPresentedTabLayout(.grid)
        } else {
            dismiss(animated: true)
        }
        
        isSwipePresenting = false
    }
    
    // MARK: - Swipe Geometry
    
    static func swipeOffset(for translation: CGPoint, height: CGFloat, barHeight: CGFloat, bottomMargin: CGFloat) -> CGPoint {
        let x = TabOverviewMath.rubberBand(translation.x, minimum: 0, maximum: 0, range: barHeight * 0.5)
        let y = TabOverviewMath.rubberBand(translation.y, minimum: height / -3, maximum: bottomMargin, range: barHeight)
        return CGPoint(x: x, y: min(y, 0))
    }
    
    static func progressToTabOverview(for offset: CGPoint, height: CGFloat) -> CGFloat {
        let progress = offset.y / (height / -3)
        return max(TabOverviewMath.rubberBand(progress, minimum: 0, maximum: 1, range: 1), 0)
    }
}
