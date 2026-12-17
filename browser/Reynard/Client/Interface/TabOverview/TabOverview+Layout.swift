//
//  TabOverview+Layout.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

extension TabOverview {
    // MARK: - Item Layout

    func layOutItems() {
        let hasBoundsChange = bounds != lastLayoutBounds && lastLayoutBounds != .zero
        let snapsToBoundsChange = hasBoundsChange && presentationState == .presented
        if snapsToBoundsChange {
            shiftScrollPositionForBoundsChange()
        }

        if presentationState == .hidden {
            lastUsedTabLayout = presentedTabLayout
            if let item = activeItem ?? currentItem {
                var location = targetLocation(for: item, in: items)
                if presentedTabLayout == .grid, !targetItemLiftsFromGrid {
                    location.offset.y += itemHeaderHeight
                }
                interpolatedLocation.reset(to: location)
            }
        } else if suppressesItemAnimation {
            interpolatedLocation.shiftTargetLocation(
                constrainedLocation(interpolatedLocation.targetLocation))
        }

        let cameraOffset = interpolatedLocation.location.offset
        scrollingContainerView.bounds.origin = CGPoint(x: -cameraOffset.x, y: -cameraOffset.y)
        activeItemContainerView.frame = frame
        activeItemContainerView.bounds.origin = scrollingContainerView.bounds.origin

        var hasHiddenClosingItem = false
        for item in displayedItems {
            if item.isIncoming, let location = item.interpolatedLocation?.location {
                item.isIncoming = location.zOffset < 0
            } else {
                item.isIncoming = false
            }
            item.isInteractivelyInserted = item.isIncoming && item.isInteractivelyInserted

            let tabLayout = presentedTabLayout
            if item.isAlternate {
                presentedTabLayout = .grid
            }
            updateTargetLocation(for: item)
            presentedTabLayout = tabLayout
            if snapsToBoundsChange {
                if let location = item.interpolatedLocation {
                    location.reset(to: location.targetLocation)
                }
                for value in item.interpolatedValues {
                    value.reset(to: value.targetValue)
                }
            }
            layOutDisplayedItem(item, forceVisible: false)
            if !item.isVisibleInTabOverview, item.isClosing {
                hasHiddenClosingItem = true
            }
        }

        if hasHiddenClosingItem || displayedItemsNeedUpdate {
            updateDisplayedItems()
            displayedItemsNeedUpdate = false
        }

        if presentationState == .dismissing, let item = activeItem ?? currentItem {
            if isCameraSteady, item.interpolatedValuesAreSteady, !isInSteadyState,
                !isPresentingInteractively
            {
                resetInterpolatedValues()
            }
        }

        lastLayoutBounds = bounds
        lastScrollBounds = scrollBounds
        lastContentSize = contentSize
        syncBorrowedContent()
        updateDisplayLink()
    }

    private func shiftScrollPositionForBoundsChange() {
        var target = interpolatedLocation.targetLocation
        let lastScrollRange = max(lastContentSize.height - lastScrollBounds.height, 0)
        let scrollRange = max(contentSize.height - scrollBounds.height, 0)
        target.offset.y = lastScrollRange == 0 ? 0 : target.offset.y * scrollRange / lastScrollRange
        interpolatedLocation.shiftTargetLocation(target)
    }

    func updateTargetLocation(for item: TabOverviewItem) {
        updateSnapshotAlpha(for: item)
        guard let itemLocation = item.interpolatedLocation else {
            return
        }

        let containingItems = item.isAlternate ? alternateItems : items
        var target: TabOverviewLocation

        if swipeClosingItem === item || item.isClosing {
            target = item.closeStartLocation
            if swipeClosingItem === item {
                target.offset.x -= swipeCloseTranslation
            } else if item.isCloseSynchronized {
                target.offset.x += bounds.width * UX.closeOvershoot * exp(target.logScale)
            } else if item.dragState == .lifted {
                target.zOffset = UX.closeLiftedZOffset
            } else {
                let current = itemLocation.targetLocation.offset.x
                if effectiveUserInterfaceLayoutDirection == .leftToRight {
                    target.offset.x = max(current, bounds.width * UX.closeTravel)
                } else {
                    target.offset.x = min(
                        current, exp(target.logScale) * bounds.width * -UX.closeOvershoot)
                }
            }
        } else if presentedTabLayout == .grid, targetItemLiftsFromGrid,
            presentationState == .hidden || presentationState == .dismissing
        {
            if item === (activeItem ?? currentItem) {
                target =
                    presentationState == .hidden
                    ? targetLocationForPresentation() : interpolatedLocation.targetLocation
                target.offset.y -= itemHeaderHeight
            } else {
                target = targetLocation(for: item, in: containingItems)
                if !item.isAlternate {
                    target.zOffset = UX.liftedOtherItemZOffset
                }
            }
        } else if let liftingItem = interactivelyLiftingItem {
            if liftingItem === item {
                target = itemLocation.targetLocation
            } else {
                target = targetLocation(for: item, in: containingItems)
                if !item.isAlternate,
                    let liftingLocation = liftingItem.interpolatedLocation?.location
                {
                    let progress = max(min(1 - currentScalePercentage(for: liftingLocation), 1), 0)
                    target.zOffset = progress * UX.liftedOtherItemZOffset
                }
            }
        } else {
            target = targetLocation(for: item, in: containingItems)
            if presentedTabLayout == .row {
                target.offset.y -= itemHeaderHeight
            }
        }

        if item.isAlternate {
            target = applyAlternatePosition(to: target)
        }

        let defersActivation =
            itemToActivate === item && defersItemActivation && presentationState != .dismissing
        if (item.isClosing && item.dragState == .none) || defersActivation {
            target.zOffset += UX.closingZOffset
        }

        if item.isInteractivelyInserted {
            let progress = item.isClosing ? 0 : item.interactiveInsertionProgress
            if progress < 1 {
                let zOffset =
                    targetItemLiftsFromGrid
                    ? UX.interactiveInsertionZOffset : UX.classicInteractiveInsertionZOffset
                target.zOffset = min(
                    target.zOffset, TabOverviewMath.interpolate(zOffset, 0, progress))
            }
            if presentedTabLayout == .row {
                let cameraLocation = interpolatedLocation.location
                target.offset.x =
                    exp(target.logScale - cameraLocation.logScale) * cameraLocation.offset.x
            }
        }

        if presentationState == .hidden || (item.isAlternate && !updatingAlternateItemPosition) {
            itemLocation.reset(to: target)
        } else if suppressesItemAnimation || (item.isIncoming && presentedTabLayout == .row) {
            itemLocation.shiftTargetLocation(target)
        } else {
            itemLocation.targetLocation = target
        }

        let cornerRadius = self.cornerRadius(
            for: itemLocation.location, scale: exp(interpolatedLocation.location.logScale))
        if presentationState == .hidden {
            item.cornerRadius.reset(to: cornerRadius)
        } else {
            item.cornerRadius.setTargetValue(cornerRadius)
        }

        updateHeightTransitionPercent(for: item)

        guard !item.isClosing else {
            return
        }

        let gridLogScale = log(thumbnailScale(itemCount: containingItems.count, layout: .grid))
        if presentationState == .hidden {
            item.boundsLogScale.reset(to: gridLogScale)
        } else {
            item.boundsLogScale.setTargetValue(gridLogScale)
        }
    }

    private func updateHeightTransitionPercent(for item: TabOverviewItem) {
        let isPresenting = presentationState == .presenting || presentationState == .presented
        let isLiftedActiveItem = item === (activeItem ?? currentItem) && !isPresenting
        let followsCamera = !targetItemLiftsFromGrid || interactivelyLiftingItem === item

        let percent: CGFloat
        if followsCamera {
            percent = max(
                min(currentScalePercentage(for: item.interpolatedLocation?.location), 1), 0)
        } else if presentationState != .dismissing || isLiftedActiveItem {
            percent = presentedTabLayout != .grid ? 0 : (isLiftedActiveItem ? 0 : 1)
        } else {
            percent = item.heightTransitionPercent.targetValue
        }

        if presentationState == .hidden || followsCamera {
            item.heightTransitionPercent.reset(to: percent)
        } else {
            item.heightTransitionPercent.setTargetValue(percent)
        }
    }

    private func applyAlternatePosition(to location: TabOverviewLocation) -> TabOverviewLocation {
        var location = location
        switch alternateItemPosition {
        case .behind:
            location.zOffset += UX.alternateZOffset
        case .beside:
            location.offset.x +=
                itemReferenceBounds.width * -UX.closeOvershoot * exp(location.logScale)
        }

        let alternateMode: Mode = mode == .privateTabs ? .regularTabs : .privateTabs
        let alternateCameraOffset = cameraOffsets[alternateMode] ?? .zero
        let cameraOffset = interpolatedLocation.targetLocation.offset
        let scale = exp(location.logScale)
        location.offset.x += (cameraOffset.x - alternateCameraOffset.x) * scale
        location.offset.y += (cameraOffset.y - alternateCameraOffset.y) * scale
        return location
    }

    func layOutPrivateModeIntro() {
        let isPrivateModeEmpty = mode == .privateTabs && items.isEmpty
        let depth = isPrivateModeEmpty ? 0 : UX.alternateZOffset
        if privateModeIntroDepth.targetValue != depth {
            privateModeIntroDepth.decelerationFactor =
                isPrivateModeEmpty ? UX.itemDeceleration : UX.alternateItemDeceleration
            privateModeIntroDepth.setTargetValue(depth)
        }

        let hasPrivateTabs = mode == .privateTabs && !items.isEmpty
        if presentationState == .hidden || hasPrivateTabs {
            privateModeIntroDepth.resetToTargetValue()
        }

        let top = toolbarPosition == .top ? topToolbar.frame.maxY : safeAreaInsets.top
        let bottom =
            toolbarPosition == .bottom
            ? bottomToolbar.frame.minY : bounds.maxY - safeAreaInsets.bottom
        let frame = CGRect(
            x: safeAreaInsets.left,
            y: top,
            width: bounds.width - safeAreaInsets.left - safeAreaInsets.right,
            height: max(bottom - top, 0)
        )
        let zPosition = privateModeIntroDepth.value
        privateModeIntroView.bounds = CGRect(origin: .zero, size: frame.size)
        privateModeIntroView.layer.position = frame.origin
        privateModeIntroView.layer.transform = thumbnailTransform(
            for: convert(frame, to: scrollingContainerView), scale: 1, zPosition: zPosition)
        privateModeIntroView.alpha = TabOverviewMath.clampPercent(zPosition, -UX.fadeDistance, 0)
        privateModeIntroView.isHidden = privateModeIntroView.alpha == 0
    }

    func layOutDisplayedItem(_ item: TabOverviewItem, forceVisible: Bool) {
        guard let itemLocation = item.interpolatedLocation else {
            return
        }

        let camera = interpolatedLocation.location
        let cameraScale = exp(camera.logScale)
        let location = itemLocation.location
        let itemScale = exp(location.logScale)
        let boundsScale = exp(item.boundsLogScale.value)
        let heightSource =
            presentedTabLayout != .grid || !targetItemLiftsFromGrid
            ? (activeItem ?? currentItem) : item
        let heightPercent =
            heightSource?.heightTransitionPercent.value ?? item.heightTransitionPercent.value

        let itemFrame = { (scale: CGFloat) -> CGRect in
            let referenceBounds = self.itemReferenceBounds
            let height = TabOverviewMath.interpolate(
                (self.bounds.height - self.itemHeaderHeight) / scale,
                referenceBounds.height / scale,
                heightPercent
            )
            return self.roundToPixels(
                CGRect(
                    x: -location.offset.x / itemScale * cameraScale,
                    y: -location.offset.y / itemScale * cameraScale,
                    width: referenceBounds.width / scale,
                    height: height
                ))
        }
        let placementFrame = itemFrame(itemScale)
        item.setFrame(itemFrame(boundsScale))

        var zPosition =
            (location.zOffset - camera.zOffset) + min(placementFrame.minY / bottomEdgeOfTabs, 1)
        if item.dragState == .lifted || item.dragState == .dropping {
            zPosition -= location.zOffset
        }

        let thumbnailTransform = self.thumbnailTransform(
            for: placementFrame, scale: cameraScale, zPosition: zPosition)

        item.dimmingAlpha = max(1 - UX.dimmingDistance / (UX.dimmingDistance - location.zOffset), 0)

        var fadeDistance: CGFloat
        if item.dragState == .lifted {
            fadeDistance = UX.liftedFadeDistance
        } else {
            fadeDistance =
                isAccessibilityContentSize ? UX.accessibilityFadeDistance : UX.fadeDistance
        }

        if targetItemLiftsFromGrid,
            let activeLocation = (activeItem ?? currentItem)?.interpolatedLocation?.location
        {
            let progress = max(min(currentScalePercentage(for: activeLocation), 1), 0)
            fadeDistance = TabOverviewMath.interpolate(
                UX.liftingFadeDistance, fadeDistance, progress)
        }

        var alpha = TabOverviewMath.clampPercent(location.zOffset, -fadeDistance, 0)
        let maximumColumnCount: Int
        if isAccessibilityContentSize {
            maximumColumnCount = bounds.width <= 896 ? 2 : 3
        } else {
            maximumColumnCount = bounds.width < 981 ? 3 : 4
        }

        let columnScale = thumbnailScale(itemCount: maximumColumnCount)
        alpha *= 1 - TabOverviewMath.clampPercent(itemScale, columnScale, UX.maximumItemScale)
        if item.dragState == .lifted {
            alpha *= 0.5
        }

        item.alpha = alpha

        if item === activeItem, let borrowedContentView = item.borrowedContentView {
            borrowedContentView.layer.transform = CATransform3DMakeScale(
                1 / boundsScale, 1 / boundsScale, 1)
        }

        item.renderedSnapshotAlpha = item.snapshotAlpha.value
        item.borrowedContentView?.isHidden = item.renderedSnapshotAlpha == 1

        var isVisible = false
        if placementFrame.minX.isFinite, placementFrame.minY.isFinite {
            let transformedFrame = CGRect(origin: .zero, size: placementFrame.size)
                .applying(CATransform3DGetAffineTransform(thumbnailTransform))
                .offsetBy(dx: placementFrame.minX, dy: placementFrame.minY)
            let frameInOverview = scrollingContainerView.convert(transformedFrame, to: self)
            isVisible = bounds.intersects(frameInOverview) && item.alpha > 0
        }

        if item.isAlternate, itemLocation.isInSteadyState(constraints: nil) {
            item.isVisibleInTabOverview = false
        } else if item.isPlaceholder || isVisible {
            item.isVisibleInTabOverview = !item.isPlaceholder
        } else {
            item.isVisibleInTabOverview = item.dragState != .none || forceVisible
        }

        updateItemView(
            for: item, thumbnailTransform: thumbnailTransform, zPosition: zPosition,
            itemScale: itemScale, boundsScale: boundsScale)
    }

    private func updateItemView(
        for item: TabOverviewItem,
        thumbnailTransform: CATransform3D,
        zPosition: CGFloat,
        itemScale: CGFloat,
        boundsScale: CGFloat
    ) {
        guard item.isVisibleInTabOverview else {
            if let itemView = item.removeItemView() {
                relinquishItemView(itemView)
            }
            return
        }

        let containerView = item === activeItem ? activeItemContainerView : scrollingContainerView
        let itemView = item.ensureItemView(in: containerView) { dequeueItemView(for: item) }
        let targetZOffset = item.interpolatedLocation?.targetLocation.zOffset ?? 0
        itemView.layer.transform = CATransform3DScale(
            thumbnailTransform, boundsScale / itemScale, boundsScale / itemScale, 1)
        let location = item.interpolatedLocation?.location
        itemView.shadowOpacity = max((location?.zOffset ?? 0) - targetZOffset, 0) * 0.15 / 100 + 0.2
        itemView.showsCloseButton = canClose(item)
        itemView.topBackdropHeight = itemHeaderHeight
        itemView.windowSize = bounds.size
        itemView.previewView.isHidden =
            item.dragState == .dropped && presentationState != .dismissing
        itemView.cornerRadius = item.cornerRadius.value * itemScale / boundsScale
        itemView.usesRowLayout = presentedTabLayout == .row

        var layerZPosition = zPosition
        let liftsActiveItem =
            targetItemLiftsFromGrid
            && (presentationState == .presenting || presentationState == .dismissing
                || interactivelyLiftingItem != nil)
            && (location?.zOffset ?? 0) >= 0
            && item === (activeItem ?? currentItem)
        if liftsActiveItem {
            layerZPosition = UX.liftedItemZPosition
        }

        itemView.layer.zPosition = layerZPosition

        let isActiveItemDismissingWithAddTab =
            item === (activeItem ?? currentItem) && isDismissingWithAddTabAnimation
        itemView.transitionProgress =
            isActiveItemDismissingWithAddTab ? 0 : currentScalePercentage(for: location)
    }

    private func thumbnailTransform(for frame: CGRect, scale: CGFloat, zPosition: CGFloat)
        -> CATransform3D
    {
        var transform = CATransform3DMakeScale(scale, scale, scale)
        let depth = zPosition * UX.zScaleFactor
        if zPosition < 0 {
            let position = convert(frame.origin, from: scrollingContainerView)
            let screenCenter: CGPoint
            if let screen = window?.screen {
                screenCenter = convert(
                    CGPoint(x: screen.bounds.midX, y: screen.bounds.midY),
                    from: screen.coordinateSpace)
            } else {
                screenCenter = CGPoint(x: bounds.midX, y: bounds.midY)
            }
            transform = CATransform3DTranslate(
                transform, depth * (screenCenter.x - position.x),
                depth * (screenCenter.y - position.y), 0)
        } else {
            transform = CATransform3DTranslate(
                transform, depth * frame.width * 0.5, depth * frame.height * 0.5, 0)
        }

        return CATransform3DScale(transform, 1 - depth, 1 - depth, 1 - depth)
    }

    func updateDisplayedItems() {
        var displayed: [TabOverviewItem] = items + alternateItems
        var removed: [TabOverviewItem] = []
        for item in displayedItems where !displayed.contains(where: { $0 === item }) {
            if item.isClosing, item.isVisibleInTabOverview {
                displayed.append(item)
            } else {
                removed.append(item)
            }
        }

        for item in removed {
            removeViews(for: item)
        }

        for item in displayed {
            let tabLayout = presentedTabLayout
            if item.isAlternate {
                presentedTabLayout = .grid
            }
            updateTargetLocation(for: item)
            presentedTabLayout = tabLayout
            layOutDisplayedItem(item, forceVisible: false)
        }

        displayedItems = displayed
    }

    // MARK: - Animation

    func interpolateValues(by interval: CFTimeInterval) -> Bool {
        var constraints: TabOverviewInterpolatedLocation.Constraints?
        if !isScrollDragging && !isPresentingInteractively {
            if shouldBounceToConstrainedLocation {
                constraints = { [unowned self] location in self.constrainedLocation(location) }
            } else {
                interpolatedLocation.targetLocation = constrainedLocation(
                    interpolatedLocation.targetLocation)
            }
        }

        var changed = interpolatedLocation.interpolate(
            by: interval,
            roundingAt: bounds.size,
            zScaleFactor: UX.zScaleFactor,
            horizontalBounceFactor: UX.bounceFactor,
            verticalBounceFactor: UX.bounceFactor,
            constraints: constraints
        )
        changed = privateModeIntroDepth.interpolate(by: interval) || changed

        for item in displayedItems {
            for value in item.interpolatedValues {
                changed = value.interpolate(by: interval) || changed
            }
            if let location = item.interpolatedLocation {
                changed =
                    location.interpolate(
                        by: interval,
                        roundingAt: bounds.size,
                        zScaleFactor: UX.zScaleFactor,
                        horizontalBounceFactor: 0,
                        verticalBounceFactor: 0,
                        constraints: nil
                    ) || changed
            }
        }

        return changed
    }

    func resetRenderedLocations() {
        interpolatedLocation.resetRenderedLocation()
        privateModeIntroDepth.resetLastRenderedValue()
        for item in displayedItems {
            item.interpolatedLocation?.resetRenderedLocation()
            for value in item.interpolatedValues {
                value.resetLastRenderedValue()
            }
        }
    }

    var isCameraSteady: Bool {
        return interpolatedLocation.isInSteadyState(
            constraints: { [unowned self] location in
                self.constrainedLocation(location)
            }, epsilon: UX.steadyStateEpsilon)
    }

    var isInSteadyState: Bool {
        return isCameraSteady && privateModeIntroDepth.isInSteadyState
            && displayedItems.allSatisfy(\.interpolatedValuesAreSteady)
    }

    func updateDisplayLink() {
        guard presentationState != .hidden else {
            return
        }

        if presentationState == .dismissing, itemActivationTimer == nil, !targetItemLiftsFromGrid,
            let item = currentItem
        {
            interpolatedLocation.shiftTargetLocation(targetLocationForDismissal(with: item))
        }

        updateBorrowedContentView()

        guard !isInSteadyState else {
            updatingAlternateItemPosition = false
            if let displayLink {
                displayLink.invalidate()
                self.displayLink = nil
                if presentationState == .dismissing {
                    setPresentationState(.hidden)
                } else if presentationState == .presenting {
                    setPresentationState(.presented)
                }
            }

            flushDeferredClosingItems()
            return
        }

        if displayLink == nil {
            let displayLink = CADisplayLink(
                target: DisplayLinkTarget(owner: self),
                selector: #selector(DisplayLinkTarget.step(_:)))
            if #available(iOS 15.0, *) {
                displayLink.preferredFrameRateRange = CAFrameRateRange(
                    minimum: 80, maximum: 120, preferred: 120)
            }
            displayLink.add(to: .main, forMode: .common)
            self.displayLink = displayLink
            lastUpdateTime = 0
        }

        let activeLocation = (activeItem ?? currentItem)?.interpolatedLocation?.location
        if presentationState == .presenting,
            TabOverviewMath.isEqual(
                currentScalePercentage(for: activeLocation), 1, epsilon: 0.00001)
        {
            setPresentationState(.presented)
        }
    }

    func displayLinkFired(_ displayLink: CADisplayLink) {
        let shifted = shiftLocationsForEffectiveLayoutIfNeeded()
        let elapsed =
            lastUpdateTime == 0 ? displayLink.duration : displayLink.timestamp - lastUpdateTime
        let interval = min(elapsed, UX.maximumFrameInterval)
        lastUpdateTime = displayLink.timestamp

        let changed = interpolateValues(by: interval)
        if !Self.canSkipFrames || changed || shifted {
            setNeedsLayout()
            resetRenderedLocations()
        }

        updateDisplayLink()
    }

    private static let canSkipFrames: Bool = {
        let refreshInterval = UIScreen.main.value(forKey: "_refreshRate") as? Double ?? 1 / 60
        return refreshInterval < 1 / 60
    }()

    @discardableResult
    func shiftLocationsForEffectiveLayoutIfNeeded() -> Bool {
        guard presentedTabLayout != lastUsedTabLayout else {
            return false
        }

        lastUsedTabLayout = presentedTabLayout
        for item in items {
            updateTargetLocation(for: item)
        }

        guard let currentLocation = currentItem?.interpolatedLocation else {
            return true
        }

        let location = currentLocation.location
        let target = currentLocation.targetLocation
        let targetScale = exp(location.logScale - target.logScale)
        let delta = CGPoint(
            x: target.offset.x * targetScale - location.offset.x,
            y: target.offset.y * targetScale - location.offset.y
        )
        let cameraScale = exp(interpolatedLocation.location.logScale - location.logScale)
        interpolatedLocation.moveInstantaneously(
            by: CGPoint(x: delta.x * cameraScale, y: delta.y * cameraScale))
        for item in items {
            guard let itemLocation = item.interpolatedLocation else {
                continue
            }

            let itemScale = exp(itemLocation.location.logScale - location.logScale)
            itemLocation.moveInstantaneously(
                by: CGPoint(x: delta.x * itemScale, y: delta.y * itemScale))
        }

        shouldBounceToConstrainedLocation = false
        return true
    }
}

final class DisplayLinkTarget {
    private weak var owner: TabOverview?

    init(owner: TabOverview) {
        self.owner = owner
    }

    @objc func step(_ displayLink: CADisplayLink) {
        guard let owner else {
            displayLink.invalidate()
            return
        }

        owner.displayLinkFired(displayLink)
    }
}
