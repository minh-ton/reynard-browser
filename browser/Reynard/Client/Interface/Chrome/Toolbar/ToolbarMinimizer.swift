//
//  ToolbarMinimizer.swift
//  Reynard
//
//  Created by Minh Ton on 16/12/26.
//

import UIKit

protocol ToolbarMinimizerDelegate: AnyObject {
    var toolbarMinimizerIsMinimized: Bool { get }
    var toolbarMinimizerUsesTopLayout: Bool { get }
    var toolbarMinimizerTravel: CGFloat { get }
    var toolbarMinimizerIsAtTop: Bool { get }
    var toolbarMinimizerIsAtBottom: Bool { get }
    func toolbarMinimizerDistanceToTop(includingDeceleration: Bool) -> CGFloat
    func toolbarMinimizer(_ minimizer: ToolbarMinimizer, didTrackDistance distance: CGFloat)
    func toolbarMinimizer(_ minimizer: ToolbarMinimizer, didToggleAnimated animated: Bool)
    func toolbarMinimizerDidCancelTracking(_ minimizer: ToolbarMinimizer)
}

final class ToolbarMinimizer {
    private enum UX {
        static let minimizeDistance: CGFloat = 31
        static let unminimizeDistance: CGFloat = 62
        static let bottomTrackingFraction: CGFloat = 1.0 / 3.0
        static let unminimizeVelocity: CGFloat = 250
        static let verticalSwipeThreshold: CGFloat = tan(40 * .pi / 180)
        static let velocitySmoothing: CGFloat = 0.5
        static let projectionDecelerationRate: CGFloat = 0.99
        static let snapBackDistance: CGFloat = 0.1
    }
    
    private struct Flags: OptionSet {
        let rawValue: Int
        static let ignoresGesture = Flags(rawValue: 1 << 0)
        static let startedMinimizedAtBottom = Flags(rawValue: 1 << 1)
        static let tracksMinimizedToolbar = Flags(rawValue: 1 << 2)
        static let hasMoved = Flags(rawValue: 1 << 3)
    }
    
    weak var delegate: ToolbarMinimizerDelegate?
    
    private var flags: Flags = []
    private var smoothedVelocity = CGPoint.zero
    private var trackedDistance: CGFloat = 0
    private var distanceToTopAtBegan: CGFloat = 0
    
    var isTrackingMinimizedToolbar: Bool {
        return flags.contains(.tracksMinimizedToolbar)
    }
    
    // MARK: - Pan Handling
    
    func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard let delegate else {
            return
        }
        
        if recognizer.state == .began {
            beginTracking(delegate: delegate)
        }
        
        let isActive = [.began, .changed, .ended, .cancelled].contains(recognizer.state)
        guard isActive, !flags.contains(.ignoresGesture) else {
            return
        }
        
        let velocity = recognizer.velocity(in: nil)
        smoothedVelocity = CGPoint(
            x: smoothedVelocity.x + (velocity.x - smoothedVelocity.x) * UX.velocitySmoothing,
            y: smoothedVelocity.y + (velocity.y - smoothedVelocity.y) * UX.velocitySmoothing
        )
        let pannedTranslation = recognizer.translation(in: nil)
        let pannedDistance = pannedTranslation.y
        let translation = projectedTranslation(pannedTranslation, state: recognizer.state)
        let isMinimized = delegate.toolbarMinimizerIsMinimized
        let verticalTranslation = max(verticalDistance(translation.y, isMinimized: isMinimized), 0)
        let gestureEnded = recognizer.state == .ended || recognizer.state == .cancelled
        
        if shouldToggle(
            translation: CGPoint(x: translation.x, y: verticalTranslation),
            pannedDistance: pannedDistance,
            gestureEnded: gestureEnded,
            delegate: delegate
        ) {
            let animated = gestureEnded || !delegate.toolbarMinimizerUsesTopLayout || trackedDistance == 0
            smoothedVelocity = .zero
            trackedDistance = 0
            recognizer.setTranslation(.zero, in: nil)
            if flags.contains(.startedMinimizedAtBottom) {
                flags.insert(.ignoresGesture)
            }
            if isMinimized {
                flags.remove(.tracksMinimizedToolbar)
            } else {
                flags.insert(.tracksMinimizedToolbar)
            }
            delegate.toolbarMinimizer(self, didToggleAnimated: animated)
            return
        }
        
        if gestureEnded {
            endTracking(delegate: delegate)
            return
        }
        
        let isVerticalPan = !isAlmostHorizontal(CGPoint(x: translation.x, y: verticalTranslation)) || flags.contains(.hasMoved)
        guard !delegate.toolbarMinimizerIsAtBottom, isVerticalPan else {
            delegate.toolbarMinimizer(self, didTrackDistance: trackedDistance)
            return
        }
        
        trackedDistance = trackingDistance(
            verticalTranslation: verticalTranslation,
            pannedDistance: pannedDistance,
            isMinimized: isMinimized,
            pixelScale: recognizer.view?.window?.screen.scale ?? 1,
            delegate: delegate
        )
        let didMove = translation.x != 0 || verticalTranslation != 0
        if recognizer.state != .began && didMove {
            flags.insert(.hasMoved)
        }
        delegate.toolbarMinimizer(self, didTrackDistance: trackedDistance)
    }
    
    func cancelTracking() {
        guard let delegate, !flags.contains(.ignoresGesture) else {
            return
        }
        flags.insert(.ignoresGesture)
        endTracking(delegate: delegate)
    }
    
    private func beginTracking(delegate: ToolbarMinimizerDelegate) {
        let isMinimized = delegate.toolbarMinimizerIsMinimized
        let startsAtBottom = delegate.toolbarMinimizerIsAtBottom && !delegate.toolbarMinimizerIsAtTop
        if startsAtBottom {
            flags = isMinimized ? [.startedMinimizedAtBottom, .tracksMinimizedToolbar] : [.ignoresGesture]
        } else {
            flags = isMinimized ? [.tracksMinimizedToolbar] : []
        }
        distanceToTopAtBegan = delegate.toolbarMinimizerDistanceToTop(includingDeceleration: false)
    }
    
    private func endTracking(delegate: ToolbarMinimizerDelegate) {
        smoothedVelocity = .zero
        let snapsBack = abs(trackedDistance) > UX.snapBackDistance
        trackedDistance = 0
        guard snapsBack else {
            delegate.toolbarMinimizer(self, didTrackDistance: 0)
            return
        }
        delegate.toolbarMinimizerDidCancelTracking(self)
    }
    
    private func projectedTranslation(_ translation: CGPoint, state: UIGestureRecognizer.State) -> CGPoint {
        guard state == .ended else {
            return translation
        }
        
        let factor = -1 / (1000 * log(UX.projectionDecelerationRate))
        return CGPoint(
            x: translation.x + smoothedVelocity.x * factor,
            y: translation.y + smoothedVelocity.y * factor
        )
    }
    
    private func verticalDistance(_ translationY: CGFloat, isMinimized: Bool) -> CGFloat {
        guard !flags.contains(.startedMinimizedAtBottom) else {
            return abs(translationY)
        }
        return isMinimized ? translationY : -translationY
    }
    
    private func trackingDistance(
        verticalTranslation: CGFloat,
        pannedDistance: CGFloat,
        isMinimized: Bool,
        pixelScale: CGFloat,
        delegate: ToolbarMinimizerDelegate
    ) -> CGFloat {
        let travel = delegate.toolbarMinimizerTravel
        guard delegate.toolbarMinimizerUsesTopLayout else {
            let distance = isMinimized ? UX.unminimizeDistance : UX.minimizeDistance
            let progress = min(max(verticalTranslation / distance, 0), 1)
            return (progress * travel * UX.bottomTrackingFraction * pixelScale).rounded() / pixelScale
        }
        
        let limit = isMinimized ? min(travel, overscrollDistance(pannedDistance: pannedDistance)) : travel
        return max(min(limit, verticalTranslation), 0)
    }
    
    // MARK: - Toggling
    
    private func shouldToggle(
        translation: CGPoint,
        pannedDistance: CGFloat,
        gestureEnded: Bool,
        delegate: ToolbarMinimizerDelegate
    ) -> Bool {
        guard !isAlmostHorizontal(translation) else {
            return false
        }
        
        let isTop = delegate.toolbarMinimizerUsesTopLayout
        guard !delegate.toolbarMinimizerIsMinimized else {
            let velocityY = flags.contains(.startedMinimizedAtBottom) ? abs(smoothedVelocity.y) : smoothedVelocity.y
            let isVerticalFling = abs(velocityY) > abs(smoothedVelocity.x) * UX.verticalSwipeThreshold
            let isUnminimizingFling = velocityY >= UX.unminimizeVelocity && isVerticalFling
            let isOverscrolledAtTop = isTop && overscrollDistance(pannedDistance: pannedDistance) != 0
            if gestureEnded && (isUnminimizingFling || isOverscrolledAtTop) {
                return true
            }
            return translation.y >= UX.unminimizeDistance && !isTop
        }
        
        let travel = isTop ? delegate.toolbarMinimizerTravel : 0
        if isTop && !gestureEnded {
            return translation.y >= travel
        }
        
        // Not written as >= so that a NaN distance does not block minimizing.
        guard !(delegate.toolbarMinimizerDistanceToTop(includingDeceleration: true) < travel) else {
            return false
        }
        return translation.y >= UX.minimizeDistance
    }
    
    private func isAlmostHorizontal(_ translation: CGPoint) -> Bool {
        return abs(translation.y) <= abs(translation.x) * UX.verticalSwipeThreshold
    }
    
    private func overscrollDistance(pannedDistance: CGFloat) -> CGFloat {
        return max(pannedDistance - distanceToTopAtBegan, 0)
    }
}
