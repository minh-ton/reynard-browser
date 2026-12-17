//
//  ToolbarAnimator.swift
//  Reynard
//
//  Created by Minh Ton on 16/12/26.
//

import UIKit

protocol ToolbarAnimatorDelegate: AnyObject {
    func toolbarAnimatorOutputsDidChange(_ animator: ToolbarAnimator)
    func toolbarAnimator(
        _ animator: ToolbarAnimator,
        canTransitionTo state: ToolbarAnimator.State,
        byDraggingWithOffset offset: CGFloat
    ) -> Bool
    func toolbarAnimator(_ animator: ToolbarAnimator, minimumTopBarHeightForOffset offset: CGFloat) -> CGFloat
}

final class ToolbarAnimator {
    enum State: Int {
        case minimized
        case expanded
    }
    
    private enum UX {
        static let springStiffness: CGFloat = 900
        static let springDamping: CGFloat = 50
        static let dragFalloff: CGFloat = 3
        static let steadyStateHeightFraction: CGFloat = 0.9
        static let expandingVelocity: CGFloat = -250
        static let settledDistance: CGFloat = 0.1
        static let settledStep: CGFloat = 10
        static let heightEpsilon: CGFloat = 0.001
        static let minimumFrameRate: Float = 80
        static let maximumFrameRate: Float = 120
        static let highFrameRateReason: UInt32 = 0x190005
    }
    
    weak var delegate: ToolbarAnimatorDelegate?
    var pixelScale: CGFloat = 1
    
    private(set) var state: State = .expanded
    private(set) var topBarHeight: CGFloat = 0
    private(set) var bottomBarOffset: CGFloat = 0
    private(set) var isTrackingDrag = false
    
    private var topBarHeightForState: [CGFloat] = [0, 0]
    private var bottomBarOffsetForState: [CGFloat] = [0, 0]
    private var displayLink: CADisplayLink?
    private var targetTopBarHeight: CGFloat = 0
    private var unroundedTopBarHeight: CGFloat = 0
    private var lastUnroundedTopBarHeight: CGFloat = 0
    private var didHideOrShowBarsExplicitly = false
    private var lastOffset: CGFloat = 0
    private var isPerformingBatchUpdates = false
    
    var minimumTopBarHeight: CGFloat = 0 {
        didSet {
            guard minimumTopBarHeight != oldValue else {
                return
            }
            updateOutputs()
        }
    }
    
    var targetState: State {
        return targetTopBarHeight != topBarHeightForState[State.minimized.rawValue] ? .expanded : .minimized
    }
    
    deinit {
        displayLink?.invalidate()
    }
    
    // MARK: - Configuration
    
    func setTopBarHeight(_ height: CGFloat, for state: State) {
        guard topBarHeightForState[state.rawValue] != height else {
            return
        }
        
        topBarHeightForState[state.rawValue] = height
        guard self.state == state, displayLink == nil else {
            return
        }
        
        lastUnroundedTopBarHeight = height
        unroundedTopBarHeight = height
        targetTopBarHeight = height
        updateOutputs()
    }
    
    func setBottomBarOffset(_ offset: CGFloat, for state: State) {
        guard bottomBarOffsetForState[state.rawValue] != offset else {
            return
        }
        
        bottomBarOffsetForState[state.rawValue] = offset
        guard self.state == state else {
            return
        }
        updateOutputs()
    }
    
    func performBatchUpdates(_ updates: () -> Void) {
        isPerformingBatchUpdates = true
        updates()
        isPerformingBatchUpdates = false
        updateOutputs()
    }
    
    // MARK: - Transitions
    
    func canTransition(to state: State) -> Bool {
        return canTransition(to: state, minimumTopBarHeight: minimumTopBarHeight)
    }
    
    func attemptTransition(to state: State, animated: Bool) {
        guard canTransition(to: state) else {
            return
        }
        
        didHideOrShowBarsExplicitly = true
        targetTopBarHeight = topBarHeightForState[state.rawValue]
        if !animated {
            lastUnroundedTopBarHeight = topBarHeightForState[state.rawValue]
            unroundedTopBarHeight = topBarHeightForState[state.rawValue]
        }
        updateOutputs()
    }
    
    private func canTransition(to state: State, minimumTopBarHeight: CGFloat) -> Bool {
        let height = topBarHeightForState[state.rawValue]
        return constrainTopBarHeight(height, minimumTopBarHeight: minimumTopBarHeight) == height
    }
    
    private func transitionToSteadyState() {
        let expandedHeight = topBarHeightForState[State.expanded.rawValue]
        let minimizes = topBarHeight < expandedHeight * UX.steadyStateHeightFraction && canTransition(to: .minimized)
        attemptTransition(to: minimizes ? .minimized : .expanded, animated: true)
    }
    
    // MARK: - Dragging
    
    func beginDragging(offset: CGFloat) {
        isTrackingDrag = true
        didHideOrShowBarsExplicitly = false
        lastOffset = offset
    }
    
    func updateDragging(offset: CGFloat) {
        guard isTrackingDrag else {
            return
        }
        
        defer { lastOffset = offset }
        guard state == .expanded, !didHideOrShowBarsExplicitly else {
            return
        }
        
        let delta = offset - lastOffset
        let remainingHeight = max(topBarHeight - topBarHeightForState[State.minimized.rawValue] - delta, 0)
        let canMinimize = delegate?.toolbarAnimator(self, canTransitionTo: .minimized, byDraggingWithOffset: remainingHeight) == true
        guard canMinimize else {
            return
        }
        moveBars(by: delta)
    }
    
    func endDragging(targetOffset: CGFloat, velocity: CGFloat) {
        let targetMinimumHeight = delegate?.toolbarAnimator(self, minimumTopBarHeightForOffset: targetOffset) ?? 0
        let finishesMinimizingAfterDeceleration = velocity > 0
        && !canTransition(to: .minimized)
        && canTransition(to: .minimized, minimumTopBarHeight: targetMinimumHeight)
        guard !finishesMinimizingAfterDeceleration else {
            return
        }
        endDragging(velocity: velocity)
    }
    
    func endScrolling() {
        guard isTrackingDrag else {
            return
        }
        endDragging(velocity: 0)
    }
    
    private func endDragging(velocity: CGFloat) {
        isTrackingDrag = false
        if didHideOrShowBarsExplicitly {
            let minimizes = targetState == .minimized && canTransition(to: .minimized)
            attemptTransition(to: minimizes ? .minimized : .expanded, animated: true)
            return
        }
        
        let expandsByVelocity = velocity < UX.expandingVelocity
        && delegate?.toolbarAnimator(self, canTransitionTo: .expanded, byDraggingWithOffset: lastOffset) == true
        guard expandsByVelocity else {
            transitionToSteadyState()
            return
        }
        attemptTransition(to: .expanded, animated: true)
    }
    
    private func moveBars(by delta: CGFloat) {
        targetTopBarHeight -= delta
        let heightRange = topBarHeightForState[State.expanded.rawValue] - topBarHeightForState[State.minimized.rawValue]
        let lag = abs(unroundedTopBarHeight - targetTopBarHeight) * UX.dragFalloff / heightRange
        unroundedTopBarHeight -= delta * exp(-lag * lag)
        updateOutputs()
    }
    
    // MARK: - Outputs
    
    private func constrainTopBarHeight(_ height: CGFloat, minimumTopBarHeight: CGFloat) -> CGFloat {
        let lowerBound = max(minimumTopBarHeight, topBarHeightForState[State.minimized.rawValue])
        return min(max(height, lowerBound), topBarHeightForState[State.expanded.rawValue])
    }
    
    private func updateOutputs() {
        guard !isPerformingBatchUpdates else {
            return
        }
        
        let previousTopBarHeight = topBarHeight
        let previousBottomBarOffset = bottomBarOffset
        let previousState = state
        unroundedTopBarHeight = constrainTopBarHeight(unroundedTopBarHeight, minimumTopBarHeight: minimumTopBarHeight)
        targetTopBarHeight = constrainTopBarHeight(targetTopBarHeight, minimumTopBarHeight: minimumTopBarHeight)
        if !isTrackingDrag && targetTopBarHeight != topBarHeightForState[State.minimized.rawValue] {
            targetTopBarHeight = topBarHeightForState[State.expanded.rawValue]
        }
        topBarHeight = roundToPixels(unroundedTopBarHeight)
        updateDisplayLink()
        bottomBarOffset = roundToPixels(bottomBarOffset(forTopBarHeight: unroundedTopBarHeight))
        
        let isMinimized = isEqual(bottomBarOffset, bottomBarOffsetForState[State.minimized.rawValue])
        && isEqual(topBarHeight, topBarHeightForState[State.minimized.rawValue])
        let isExpanded = isEqual(bottomBarOffset, bottomBarOffsetForState[State.expanded.rawValue])
        && isEqual(topBarHeight, topBarHeightForState[State.expanded.rawValue])
        state = isMinimized ? .minimized : .expanded
        let outputsChanged = topBarHeight != previousTopBarHeight
        || bottomBarOffset != previousBottomBarOffset
        || state != previousState
        guard outputsChanged else {
            return
        }
        
        delegate?.toolbarAnimatorOutputsDidChange(self)
        let isBetweenStates = !isMinimized && !isExpanded
        let isIdle = !isTrackingDrag && displayLink == nil
        if isBetweenStates && isIdle {
            transitionToSteadyState()
        }
    }
    
    private func bottomBarOffset(forTopBarHeight height: CGFloat) -> CGFloat {
        let minimizedHeight = topBarHeightForState[State.minimized.rawValue]
        let expandedHeight = topBarHeightForState[State.expanded.rawValue]
        guard !isEqual(expandedHeight, minimizedHeight) else {
            return bottomBarOffsetForState[State.expanded.rawValue]
        }
        let progress = (height - minimizedHeight) / (expandedHeight - minimizedHeight)
        return bottomBarOffsetForState[State.minimized.rawValue] * (1 - progress)
        + bottomBarOffsetForState[State.expanded.rawValue] * progress
    }
    
    private func roundToPixels(_ value: CGFloat) -> CGFloat {
        return (value * pixelScale).rounded() / pixelScale
    }
    
    private func isEqual(_ value: CGFloat, _ other: CGFloat) -> Bool {
        return value == other || abs(value - other) <= UX.heightEpsilon
    }
    
    // MARK: - Spring
    
    private func updateDisplayLink() {
        let isSettled = abs(topBarHeight - targetTopBarHeight) < UX.settledDistance
        && abs(lastUnroundedTopBarHeight - unroundedTopBarHeight) < UX.settledStep
        if isSettled {
            guard let displayLink else {
                return
            }
            
            displayLink.invalidate()
            self.displayLink = nil
            targetTopBarHeight = topBarHeight
            unroundedTopBarHeight = topBarHeight
            lastUnroundedTopBarHeight = topBarHeight
            return
        }
        
        guard displayLink == nil else {
            return
        }
        
        let displayLink = CADisplayLink(target: self, selector: #selector(displayLinkFired(_:)))
        if #available(iOS 15.0, *) {
            displayLink.preferredFrameRateRange = CAFrameRateRange(
                minimum: UX.minimumFrameRate,
                maximum: UX.maximumFrameRate,
                preferred: UX.maximumFrameRate
            )
            setHighFrameRateReason(of: displayLink)
        }
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
        lastUnroundedTopBarHeight = unroundedTopBarHeight
    }
    
    private func setHighFrameRateReason(of displayLink: CADisplayLink) {
        typealias SetReason = @convention(c) (AnyObject, Selector, UInt32) -> Void
        let selector = NSSelectorFromString("setHighFrameRateReason:")
        guard displayLink.responds(to: selector) else {
            return
        }
        unsafeBitCast(displayLink.method(for: selector), to: SetReason.self)(displayLink, selector, UX.highFrameRateReason)
    }
    
    @objc private func displayLinkFired(_ displayLink: CADisplayLink) {
        let duration = CGFloat(displayLink.duration)
        let current = unroundedTopBarHeight
        let reversedVelocity = (lastUnroundedTopBarHeight - current) / duration
        let reversedAcceleration = (current - targetTopBarHeight) * UX.springStiffness
        - reversedVelocity * UX.springDamping
        let nextReversedVelocity = reversedVelocity + duration * reversedAcceleration
        unroundedTopBarHeight = current - duration * nextReversedVelocity
        lastUnroundedTopBarHeight = current
        updateOutputs()
    }
}
