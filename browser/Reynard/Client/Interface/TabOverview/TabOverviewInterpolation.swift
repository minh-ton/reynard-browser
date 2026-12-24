//
//  TabOverviewInterpolation.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

struct TabOverviewLocation: Equatable {
    static let zero = TabOverviewLocation(offset: .zero, zOffset: 0, logScale: 0)
    
    var offset: CGPoint
    var zOffset: CGFloat
    var logScale: CGFloat
    
    func isEqual(to location: TabOverviewLocation, epsilon: CGFloat) -> Bool {
        return TabOverviewMath.isEqual(offset.x, location.offset.x, epsilon: epsilon)
        && TabOverviewMath.isEqual(offset.y, location.offset.y, epsilon: epsilon)
        && TabOverviewMath.isEqual(zOffset, location.zOffset, epsilon: epsilon)
        && TabOverviewMath.isEqual(logScale, location.logScale, epsilon: epsilon)
    }
    
    func interpolated(to location: TabOverviewLocation, fraction: CGFloat) -> TabOverviewLocation {
        var fraction = fraction
        var logScale = self.logScale
        let scaleChange = expm1(location.logScale - self.logScale)
        if !TabOverviewMath.isEqual(scaleChange, 0, epsilon: 1e-5) {
            logScale = (1 - fraction) * self.logScale + fraction * location.logScale
            fraction = expm1(logScale - self.logScale) / scaleChange
        }
        
        return TabOverviewLocation(
            offset: CGPoint(
                x: (1 - fraction) * offset.x + fraction * location.offset.x,
                y: (1 - fraction) * offset.y + fraction * location.offset.y
            ),
            zOffset: (1 - fraction) * zOffset + fraction * location.zOffset,
            logScale: logScale
        )
    }
    
    fileprivate func scaled(to logScale: CGFloat) -> TabOverviewLocation {
        let scale = exp(logScale - self.logScale)
        return TabOverviewLocation(
            offset: CGPoint(x: offset.x * scale, y: offset.y * scale),
            zOffset: zOffset,
            logScale: logScale
        )
    }
    
    mutating func round(to location: TabOverviewLocation, size: CGSize, zScaleFactor: CGFloat) {
        let targetScale = exp(location.logScale) / (location.zOffset * zScaleFactor + 1)
        let scale = exp(logScale) / (zOffset * zScaleFactor + 1)
        let targetRect = CGRect(
            x: location.offset.x,
            y: location.offset.y,
            width: size.width * targetScale,
            height: size.height * targetScale
        )
        let rect = CGRect(
            x: offset.x * targetScale / scale,
            y: offset.y * targetScale / scale,
            width: size.width * scale,
            height: size.height * scale
        )
        let intersection = targetRect.intersection(rect)
        let widthMatches = abs(intersection.width - max(targetRect.width, rect.width)) < 0.5
        let heightMatches = abs(intersection.height - max(targetRect.height, rect.height)) < 0.5
        if widthMatches && heightMatches {
            self = location
        }
    }
}

enum TabOverviewMath {
    static func isEqual(_ a: CGFloat, _ b: CGFloat, epsilon: CGFloat) -> Bool {
        return a == b || abs(a - b) <= epsilon
    }
    
    static func interpolate(_ from: CGFloat, _ to: CGFloat, _ fraction: CGFloat) -> CGFloat {
        return (1 - fraction) * from + fraction * to
    }
    
    static func clampPercent(_ value: CGFloat, _ minimum: CGFloat, _ maximum: CGFloat) -> CGFloat {
        return max(min((value - minimum) / (maximum - minimum), 1), 0)
    }
    
    static func rubberBand(_ offset: CGFloat, minimum: CGFloat, maximum: CGFloat, range: CGFloat) -> CGFloat {
        guard range != 0 else {
            return offset
        }
        
        if offset > maximum {
            return maximum + (1 - 1 / ((offset - maximum) / range * 0.55 + 1)) * range
        }
        
        if offset < minimum {
            return minimum - (1 - 1 / ((minimum - offset) / range * 0.55 + 1)) * range
        }
        
        return offset
    }
    
    static func rubberBand(_ value: CGFloat, bound: CGFloat, range: CGFloat) -> CGFloat {
        guard range >= 0.001 else {
            return value
        }
        
        let signedRange = value < bound ? -range : range
        return bound + signedRange * (1 - 1 / ((value - bound) / signedRange * 0.55 + 1))
    }
    
    static func removeRubberBand(_ value: CGFloat, bound: CGFloat, range: CGFloat) -> CGFloat {
        guard range >= 0.001 else {
            return value
        }
        
        let signedRange = value < bound ? -range : range
        let ratio = (value - bound) / signedRange - 1
        guard abs(ratio) >= 0.001 else {
            return value
        }
        
        return bound + signedRange * ((-1 / ratio - 1) / 0.55)
    }
}

final class TabOverviewInterpolatedLocation {
    typealias Constraints = (TabOverviewLocation) -> TabOverviewLocation
    
    private(set) var location: TabOverviewLocation
    var targetLocation: TabOverviewLocation
    var minimumTranslationSpeed: CGFloat = 0
    private(set) var decelerationFactor: CGFloat
    
    private var scrollAxisDeceleration: (isHorizontal: Bool, factor: CGFloat)?
    
    private var instantaneousTargetLocation: TabOverviewLocation
    private var lastRenderedLocation = TabOverviewLocation.zero
    private var interactionLocation = TabOverviewLocation.zero
    private var interactionFixedPoint = CGPoint.zero
    private var interactionIncludesScale = false
    private var interacting = false
    private var interactionLogScaleVelocity: CGFloat = 0
    private var previousInteractionLogScaleVelocity: CGFloat = 0
    private var interactionVelocity = CGPoint.zero
    private var lastInteractionTimestamp: CFTimeInterval = 0
    
    init(location: TabOverviewLocation, decelerationFactor: CGFloat) {
        self.location = location
        targetLocation = location
        instantaneousTargetLocation = location
        self.decelerationFactor = decelerationFactor
    }
    
    // MARK: - Updates
    
    func reset(to location: TabOverviewLocation) {
        self.location = location
        instantaneousTargetLocation = location
        targetLocation = location
    }
    
    func resetRenderedLocation() {
        lastRenderedLocation = location
    }
    
    func setDecelerationFactor(_ factor: CGFloat) {
        let previousScrollAxisDeceleration = scrollAxisDeceleration
        let scrollAxisTarget = previousScrollAxisDeceleration.map { instantaneousTarget(from: $0.factor, to: factor) }
        instantaneousTargetLocation = instantaneousTarget(from: decelerationFactor, to: factor)
        if let previousScrollAxisDeceleration, let scrollAxisTarget {
            copyScrollAxis(of: scrollAxisTarget, to: &instantaneousTargetLocation, isHorizontal: previousScrollAxisDeceleration.isHorizontal)
        }
        
        decelerationFactor = factor
        scrollAxisDeceleration = nil
    }
    
    func setScrollAxisDecelerationFactor(_ factor: CGFloat, isHorizontal: Bool) {
        let scrollAxisTarget = instantaneousTarget(from: scrollAxisDeceleration?.factor ?? decelerationFactor, to: factor)
        copyScrollAxis(of: scrollAxisTarget, to: &instantaneousTargetLocation, isHorizontal: isHorizontal)
        scrollAxisDeceleration = (isHorizontal, factor)
    }
    
    var hasScrollAxisDeceleration: Bool {
        return scrollAxisDeceleration != nil
    }
    
    private func instantaneousTarget(from previousFactor: CGFloat, to factor: CGFloat) -> TabOverviewLocation {
        guard factor != previousFactor, factor <= 0.99999 else {
            return instantaneousTargetLocation
        }
        
        let fraction = (1 - previousFactor) * factor / ((1 - factor) * previousFactor)
        return location.interpolated(to: instantaneousTargetLocation, fraction: fraction)
    }
    
    private func copyScrollAxis(of source: TabOverviewLocation, to location: inout TabOverviewLocation, isHorizontal: Bool) {
        let scaledSource = source.scaled(to: location.logScale)
        if isHorizontal {
            location.offset.x = scaledSource.offset.x
        } else {
            location.offset.y = scaledSource.offset.y
        }
    }
    
    func shiftTargetLocation(_ newTarget: TabOverviewLocation) {
        let previousLogScale = targetLocation.logScale
        let scale = exp(previousLogScale - newTarget.logScale)
        let delta = CGPoint(
            x: newTarget.offset.x * scale - targetLocation.offset.x,
            y: newTarget.offset.y * scale - targetLocation.offset.y
        )
        let instantaneousScale = exp(instantaneousTargetLocation.logScale - previousLogScale)
        instantaneousTargetLocation.offset.x += delta.x * instantaneousScale
        instantaneousTargetLocation.offset.y += delta.y * instantaneousScale
        let locationScale = exp(location.logScale - previousLogScale)
        location.offset.x += delta.x * locationScale
        location.offset.y += delta.y * locationScale
        targetLocation = newTarget
    }
    
    func moveInstantaneously(by delta: CGPoint) {
        location.offset.x += delta.x
        location.offset.y += delta.y
        let scale = exp(instantaneousTargetLocation.logScale - location.logScale)
        instantaneousTargetLocation.offset.x += delta.x * scale
        instantaneousTargetLocation.offset.y += delta.y * scale
    }
    
    // MARK: - Interaction
    
    func beginInteraction(at time: CFTimeInterval) {
        lastInteractionTimestamp = time
        interactionIncludesScale = false
        interacting = true
        interactionLocation = location
    }
    
    func move(by delta: CGPoint, at time: CFTimeInterval) {
        move(by: delta, shiftingLocation: true)
        let interval = time - lastInteractionTimestamp
        if interval > 0.008 {
            interactionVelocity = CGPoint(x: delta.x / interval, y: delta.y / interval)
        }
        lastInteractionTimestamp = time
        interactionIncludesScale = false
    }
    
    private func move(by delta: CGPoint, shiftingLocation: Bool) {
        if shiftingLocation {
            location.offset.x += delta.x
            location.offset.y += delta.y
        }
        interactionLocation.offset.x += delta.x
        interactionLocation.offset.y += delta.y
        let referenceLogScale = interacting ? interactionLocation.logScale : location.logScale
        let targetScale = exp(targetLocation.logScale - referenceLogScale)
        targetLocation.offset.x += delta.x * targetScale
        targetLocation.offset.y += delta.y * targetScale
        if shiftingLocation {
            let instantaneousScale = exp(instantaneousTargetLocation.logScale - referenceLogScale)
            instantaneousTargetLocation.offset.x += delta.x * instantaneousScale
            instantaneousTargetLocation.offset.y += delta.y * instantaneousScale
        }
    }
    
    func moveLogScale(
        by logScaleDelta: CGFloat,
        centeringOffset: CGPoint,
        lastCenteringOffset: CGPoint,
        at time: CFTimeInterval,
        shiftingLocation: Bool
    ) {
        let startOffset = interactionLocation.offset
        let startScale = exp(interactionLocation.logScale)
        targetLocation.logScale += logScaleDelta
        interactionLocation.logScale += logScaleDelta
        if shiftingLocation {
            location.logScale += logScaleDelta
            instantaneousTargetLocation.logScale += logScaleDelta
        }
        
        let scale = exp(logScaleDelta)
        move(
            by: CGPoint(
                x: centeringOffset.x - startOffset.x - scale * (lastCenteringOffset.x - startOffset.x),
                y: centeringOffset.y - startOffset.y - scale * (lastCenteringOffset.y - startOffset.y)
            ),
            shiftingLocation: shiftingLocation
        )
        
        let scaleChange = exp(interactionLocation.logScale) - startScale
        if !TabOverviewMath.isEqual(scaleChange, 0, epsilon: 0.001) {
            interactionFixedPoint = CGPoint(
                x: (interactionLocation.offset.x - startOffset.x) / scaleChange,
                y: (interactionLocation.offset.y - startOffset.y) / scaleChange
            )
        }
        
        let interval = time - lastInteractionTimestamp
        if interval > 0.008 {
            let velocity = logScaleDelta / interval
            interactionLogScaleVelocity = velocity * 0.2 + previousInteractionLogScaleVelocity * 0.8
            previousInteractionLogScaleVelocity = velocity
            lastInteractionTimestamp = time
        }
        
        interactionIncludesScale = true
    }
    
    func endInteraction() {
        interacting = false
        let projection = Self.projection(for: decelerationFactor)
        let targetScale = exp(targetLocation.logScale - location.logScale)
        
        if interactionIncludesScale {
            let instantaneousScale = exp(instantaneousTargetLocation.logScale - location.logScale)
            let logScaleChange = projection * interactionLogScaleVelocity
            targetLocation.logScale += logScaleChange
            instantaneousTargetLocation.logScale += logScaleChange
            let locationScale = exp(location.logScale)
            let targetChange = (exp(targetLocation.logScale) - locationScale) * targetScale
            targetLocation.offset.x += interactionFixedPoint.x * targetChange
            targetLocation.offset.y += interactionFixedPoint.y * targetChange
            let instantaneousChange = (exp(instantaneousTargetLocation.logScale) - locationScale) * instantaneousScale
            instantaneousTargetLocation.offset.x += interactionFixedPoint.x * instantaneousChange
            instantaneousTargetLocation.offset.y += interactionFixedPoint.y * instantaneousChange
        } else {
            var velocity = CGPoint(x: interactionVelocity.x * projection, y: interactionVelocity.y * projection)
            if let scrollAxisDeceleration {
                let scrollAxisProjection = Self.projection(for: scrollAxisDeceleration.factor)
                if scrollAxisDeceleration.isHorizontal {
                    velocity.x = interactionVelocity.x * scrollAxisProjection
                } else {
                    velocity.y = interactionVelocity.y * scrollAxisProjection
                }
            }
            targetLocation.offset.x += velocity.x * targetScale
            targetLocation.offset.y += velocity.y * targetScale
            let instantaneousScale = exp(instantaneousTargetLocation.logScale - location.logScale)
            instantaneousTargetLocation.offset.x += velocity.x * instantaneousScale
            instantaneousTargetLocation.offset.y += velocity.y * instantaneousScale
        }
    }
    
    private static func projection(for decelerationFactor: CGFloat) -> CGFloat {
        return decelerationFactor <= 0.99999 ? decelerationFactor / ((1 - decelerationFactor) * 1000) : 1
    }
    
    // MARK: - Interpolation
    
    func interpolate(
        by interval: CFTimeInterval,
        roundingAt size: CGSize,
        zScaleFactor: CGFloat,
        horizontalBounceFactor: CGFloat,
        verticalBounceFactor: CGFloat,
        constraints: Constraints?
    ) -> Bool {
        let wasRendered = lastRenderedLocation == location
        let milliseconds = interval * 1000
        let decay = pow(decelerationFactor, milliseconds)
        let fraction = CGFloat.maximum(CGFloat.minimum(minimumInterpolationFactor(for: interval), decay), 0)
        let previousInstantaneousTargetLocation = instantaneousTargetLocation
        let previousLocation = location
        instantaneousTargetLocation = targetLocation.interpolated(to: previousInstantaneousTargetLocation, fraction: fraction)
        location = instantaneousTargetLocation.interpolated(to: previousLocation, fraction: fraction)
        if let scrollAxisDeceleration {
            let scrollAxisFraction = pow(scrollAxisDeceleration.factor, milliseconds)
            let scrollAxisInstantaneousTarget = targetLocation.interpolated(to: previousInstantaneousTargetLocation, fraction: scrollAxisFraction)
            let scrollAxisLocation = scrollAxisInstantaneousTarget.interpolated(to: previousLocation, fraction: scrollAxisFraction)
            copyScrollAxis(of: scrollAxisInstantaneousTarget, to: &instantaneousTargetLocation, isHorizontal: scrollAxisDeceleration.isHorizontal)
            copyScrollAxis(of: scrollAxisLocation, to: &location, isHorizontal: scrollAxisDeceleration.isHorizontal)
        }
        
        if let constraints {
            let constrained = constraints(location)
            if constrained.offset.x != location.offset.x {
                let bounce = pow(horizontalBounceFactor, milliseconds)
                location.offset.x = bounce * location.offset.x + (1 - bounce) * constrained.offset.x * exp(location.logScale - constrained.logScale)
                instantaneousTargetLocation.offset.x = bounce * instantaneousTargetLocation.offset.x
                + (1 - bounce) * constrained.offset.x * exp(instantaneousTargetLocation.logScale - constrained.logScale)
                targetLocation.offset.x = bounce * targetLocation.offset.x
                + (1 - bounce) * constrained.offset.x * exp(targetLocation.logScale - constrained.logScale)
            }
            
            if constrained.offset.y != location.offset.y {
                let bounce = pow(verticalBounceFactor, milliseconds)
                location.offset.y = bounce * location.offset.y + (1 - bounce) * constrained.offset.y * exp(location.logScale - constrained.logScale)
                instantaneousTargetLocation.offset.y = bounce * instantaneousTargetLocation.offset.y
                + (1 - bounce) * constrained.offset.y * exp(instantaneousTargetLocation.logScale - constrained.logScale)
                targetLocation.offset.y = bounce * targetLocation.offset.y
                + (1 - bounce) * constrained.offset.y * exp(targetLocation.logScale - constrained.logScale)
            }
            
            if location != constrained {
                targetLocation.round(to: constrained.scaled(to: targetLocation.logScale), size: size, zScaleFactor: zScaleFactor)
                location.round(to: constrained.scaled(to: location.logScale), size: size, zScaleFactor: zScaleFactor)
                instantaneousTargetLocation.round(to: constrained.scaled(to: instantaneousTargetLocation.logScale), size: size, zScaleFactor: zScaleFactor)
            }
        }
        
        instantaneousTargetLocation.round(to: targetLocation, size: size, zScaleFactor: zScaleFactor)
        location.round(to: instantaneousTargetLocation, size: size, zScaleFactor: zScaleFactor)
        
        guard wasRendered else {
            return true
        }
        
        guard lastRenderedLocation != location else {
            return false
        }
        
        var rendered = lastRenderedLocation
        rendered.round(to: location, size: size, zScaleFactor: zScaleFactor)
        return rendered != location
    }
    
    func isInSteadyState(constraints: Constraints?, epsilon: CGFloat = 0) -> Bool {
        let reachedInstantaneousTarget = location.isEqual(to: instantaneousTargetLocation, epsilon: epsilon)
        let instantaneousTargetReachedTarget = instantaneousTargetLocation.isEqual(to: targetLocation, epsilon: epsilon)
        guard reachedInstantaneousTarget, instantaneousTargetReachedTarget else {
            return false
        }
        
        guard let constraints else {
            return true
        }
        
        return location.isEqual(to: constraints(location), epsilon: epsilon)
    }
    
    private func minimumInterpolationFactor(for interval: CFTimeInterval) -> CGFloat {
        let hasMinimumSpeed = minimumTranslationSpeed != 0 && interval != 0
        let keepsScale = targetLocation.logScale == instantaneousTargetLocation.logScale
        && instantaneousTargetLocation.logScale == location.logScale
        let keepsDepth = targetLocation.zOffset == instantaneousTargetLocation.zOffset
        && instantaneousTargetLocation.zOffset == location.zOffset
        guard hasMinimumSpeed, keepsScale, keepsDepth else {
            return 1
        }
        
        let movesHorizontally = targetLocation.offset.x != instantaneousTargetLocation.offset.x
        || instantaneousTargetLocation.offset.x != location.offset.x
        let movesVertically = targetLocation.offset.y != instantaneousTargetLocation.offset.y
        || instantaneousTargetLocation.offset.y != location.offset.y
        guard movesHorizontally != movesVertically else {
            return 1
        }
        
        let current = movesHorizontally ? location.offset.x : location.offset.y
        let instantaneous = movesHorizontally ? instantaneousTargetLocation.offset.x : instantaneousTargetLocation.offset.y
        let target = movesHorizontally ? targetLocation.offset.x : targetLocation.offset.y
        let isMonotonic = (current >= target || (current <= instantaneous && instantaneous <= target))
        && (target >= current || (target <= instantaneous && instantaneous <= current))
        guard isMonotonic else {
            return 1
        }
        
        let step = current < target ? minimumTranslationSpeed : -minimumTranslationSpeed
        if instantaneous == target {
            return (current + step * interval - target) / (current - target)
        }
        
        let b = current + instantaneous - target - target
        let a = target - instantaneous
        let root = sqrt(b * b + a * -4 * (target - step * interval - current))
        let numerator = current < target ? (-b - root) : (root - b)
        return numerator / (a + a)
    }
}

final class TabOverviewInterpolatedValue {
    private(set) var value: CGFloat
    private(set) var targetValue: CGFloat
    var decelerationFactor: CGFloat
    var epsilon: CGFloat = 0.0001
    
    private var instantaneousTargetValue: CGFloat
    private var lastRenderedValue: CGFloat
    
    init(value: CGFloat, decelerationFactor: CGFloat) {
        self.value = value
        targetValue = value
        instantaneousTargetValue = value
        lastRenderedValue = value
        self.decelerationFactor = decelerationFactor
    }
    
    var isInSteadyState: Bool {
        return TabOverviewMath.isEqual(value, instantaneousTargetValue, epsilon: epsilon)
        && TabOverviewMath.isEqual(instantaneousTargetValue, targetValue, epsilon: epsilon)
    }
    
    func isSteady(at value: CGFloat) -> Bool {
        return TabOverviewMath.isEqual(targetValue, value, epsilon: epsilon) && isInSteadyState
    }
    
    func setTargetValue(_ value: CGFloat) {
        if !TabOverviewMath.isEqual(targetValue, value, epsilon: epsilon) {
            targetValue = value
        }
    }
    
    func reset(to value: CGFloat) {
        self.value = value
        targetValue = value
        instantaneousTargetValue = value
    }
    
    func resetToTargetValue() {
        reset(to: targetValue)
    }
    
    func resetLastRenderedValue() {
        lastRenderedValue = value
    }
    
    func interpolate(by interval: CFTimeInterval) -> Bool {
        let wasRendered = TabOverviewMath.isEqual(value, lastRenderedValue, epsilon: epsilon)
        let fraction = pow(decelerationFactor, interval * 1000)
        instantaneousTargetValue = TabOverviewMath.interpolate(targetValue, instantaneousTargetValue, fraction)
        value = TabOverviewMath.interpolate(instantaneousTargetValue, value, fraction)
        if TabOverviewMath.isEqual(instantaneousTargetValue, targetValue, epsilon: epsilon) {
            instantaneousTargetValue = targetValue
        }
        
        if TabOverviewMath.isEqual(value, instantaneousTargetValue, epsilon: epsilon) {
            value = instantaneousTargetValue
        }
        
        return wasRendered ? !TabOverviewMath.isEqual(value, lastRenderedValue, epsilon: epsilon) : true
    }
}
