//
//  TabOverview+Presentation.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

extension TabOverview {
    enum PresentationState {
        case hidden
        case presenting
        case presented
        case dismissing
    }
    
    // MARK: - State
    
    func setPresentationState(_ state: PresentationState) {
        guard state != presentationState else {
            return
        }
        
        let previousState = presentationState
        presentationState = state
        itemActivationTimer?.invalidate()
        itemActivationTimer = nil
        isDismissingWithAddTabAnimation = isDismissingWithAddTabAnimation && state == .dismissing
        
        if previousState == .dismissing, state != .dismissing, state != .hidden {
            didCancelDismissal()
        }
        
        switch state {
        case .hidden:
            updateBorrowedContentView()
            didDismiss()
        case .presenting:
            if previousState == .hidden {
                willPresent()
                setNeedsLayout()
            }
            
            presentationState = previousState
            withCachedCurrentItem {
                if displayedItemsNeedUpdate {
                    updateDisplayedItems()
                    displayedItemsNeedUpdate = false
                }
                
                layoutIfNeeded()
                presentationState = .presenting
                for item in displayedItems {
                    updateTargetLocation(for: item)
                }
            }
        case .presented:
            break
        case .dismissing:
            if previousState != .hidden {
                willDismiss()
            }
        }
        
        if (previousState == .dismissing) != (state == .dismissing) {
            didChangeDismissing(state == .dismissing)
        }
        
        if (previousState != .hidden) != (state != .hidden) {
            didChangeVisibility(state != .hidden)
        }
        
        updateTabCloseRecognizer()
    }
    
    private func didChangeDismissing(_ isDismissing: Bool) {
        updatePanGesture()
        tapGestureRecognizer.isEnabled = !isDismissing
        topToolbar.isUserInteractionEnabled = !isDismissing
        bottomToolbar.isUserInteractionEnabled = !isDismissing
        activeItem?.borrowedContentView?.isUserInteractionEnabled = isDismissing
        
        if isDismissing {
            defersItemActivation = false
        }
    }
    
    private func didChangeVisibility(_ isVisible: Bool) {
        updateBorrowedContentView()
        
        if isVisible, let activeItem, activeItem.borrowedContentView != nil {
            activeItem.snapshotAlpha.reset(to: 0)
            activeItem.topBackdropHeight.reset(to: itemHeaderHeight)
        }
    }
    
    // MARK: - Presentation Observers
    
    private func willPresent() {
        if let dataSource {
            dataSource.captureThumbnail(forTabAt: dataSource.selectedTabIndex, mode: dataSource.selectedTabMode)
        }
        
        isHidden = false
        alpha = 1
        backdropView.isHidden = false
        setToolbarAppearance(.hidden, animated: false)
        isPreparingPresentation = true
        presentationContext?.prepareTabOverviewPresentation()
        isPreparingPresentation = false
        
        if !isSwipePresenting {
            setBrowserToolbarsHidden(true)
            setPresentedTabLayout(.grid)
        }
    }
    
    private func willDismiss() {
        if !keepsBrowserChromeUntilDismissal {
            presentationContext?.updateLayout(animated: false, duration: 0)
        }
        setBrowserToolbarsHidden(false)
        setToolbarAppearance(.hidden)
    }
    
    private func didDismiss() {
        if !keepsBrowserChromeUntilDismissal {
            presentationContext?.updateLayout(animated: false, duration: 0)
        }
        keepsBrowserChromeUntilDismissal = false
        setPresentedTabLayout(.grid)
        isHidden = true
        backdropView.isHidden = true
        presentationContext?.tabOverviewDidFinishDismissal()
    }
    
    private func didCancelDismissal() {
        if !isSwipePresenting {
            setBrowserToolbarsHidden(true)
            setPresentedTabLayout(.grid)
        }
    }
    
    func beginPresentation() {
        setPresentationState(.presenting)
        if let activeItem {
            updateSnapshotAlpha(for: activeItem)
        }
        for item in displayedItems {
            item.snapshotAlpha.decelerationFactor = UX.snapshotAlphaDeceleration
            item.topBackdropHeight.decelerationFactor = UX.topBackdropHeightDeceleration
            let locationDeceleration = item.isAlternate && alternateItemPosition == .behind ? UX.alternateItemDeceleration : UX.itemDeceleration
            item.interpolatedLocation?.setDecelerationFactor(locationDeceleration)
            item.heightTransitionPercent.decelerationFactor = UX.itemDeceleration
        }
    }
    
    func present(animated: Bool) {
        guard presentationState != .presented else {
            return
        }
        
        beginPresentation()
        setToolbarAppearance(.presented)
        let item = currentItem
        let target = targetLocationForPresentation()
        let liftsActiveItem = presentedTabLayout == .grid && targetItemLiftsFromGrid
        var updatesDisplayedItems = true
        if animated && !liftsActiveItem {
            interpolatedLocation.targetLocation = target
            setNeedsLayout()
            updatesDisplayedItems = false
        } else {
            interpolatedLocation.reset(to: target)
            setNeedsLayout()
        }
        
        if animated {
            if liftsActiveItem {
                item?.interpolatedLocation?.setDecelerationFactor(UX.presentationItemDeceleration)
            }
            interpolatedLocation.setDecelerationFactor(itemToActivate == nil ? UX.cameraDeceleration : UX.releaseDeceleration)
        } else {
            setPresentationState(.presented)
        }
        
        if itemToActivate != nil {
            scheduleItemActivation()
            if !defersItemActivation {
                setPresentationState(.dismissing)
            }
        }
        crossDissolveToSteadyStateIfNeeded { [weak self] in
            guard animated, let self, let item else {
                return
            }
            
            self.pulseDimmingView(of: item)
        }
        if updatesDisplayedItems {
            updateDisplayedItems()
        }
        if !animated {
            resetToSteadyState()
        }
    }
    
    func dismiss(animated: Bool) {
        guard presentationState != .hidden else {
            return
        }
        
        dismiss(with: currentItem)
        if !animated {
            resetToSteadyState()
        }
    }
    
    func dismiss(with item: TabOverviewItem?) {
        guard item?.isClosing != true else {
            return
        }
        
        if presentedTabLayout == .grid, targetItemLiftsFromGrid {
            item?.interpolatedLocation?.setDecelerationFactor(UX.presentationItemDeceleration)
        }
        
        for item in displayedItems {
            item.heightTransitionPercent.decelerationFactor = UX.itemDeceleration
        }
        
        interpolatedLocation.setDecelerationFactor(UX.cameraDeceleration)
        dismissWithItemAtCurrentDecelerationFactor(item)
    }
    
    func dismissWithItemAtCurrentDecelerationFactor(_ item: TabOverviewItem?) {
        if let item {
            selectTab(for: item)
        }
        
        updateBorrowedContentView()
        if presentedTabLayout == .grid, targetItemLiftsFromGrid {
            var target = interpolatedLocation.targetLocation
            target.offset.y -= itemHeaderHeight
            item?.interpolatedLocation?.targetLocation = target
        } else if let item {
            interpolatedLocation.targetLocation = targetLocationForDismissal(with: item)
        }
        
        itemToActivate = nil
        setPresentationState(.dismissing)
        if let item {
            updateSnapshotAlpha(for: item)
        }
        
        updateDisplayLink()
        crossDissolveToSteadyStateIfNeeded(completion: nil)
    }
    
    func crossDissolveToSteadyStateIfNeeded(completion: (() -> Void)?) {
        guard UIAccessibility.isReduceMotionEnabled, let superview else {
            return
        }
        
        UIView.transition(
            with: superview,
            duration: UX.reduceMotionCrossDissolveDuration,
            options: .transitionCrossDissolve,
            animations: { self.resetToSteadyState() },
            completion: { _ in completion?() }
        )
    }
    
    private func pulseDimmingView(of item: TabOverviewItem) {
        guard let dimmingView = item.itemView?.dimmingView else {
            return
        }
        
        let restingAlpha = item.dimmingAlpha
        UIView.animateKeyframes(withDuration: UX.dimmingPulseDuration, delay: 0, options: .allowUserInteraction) {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.5) {
                dimmingView.alpha = 0.5
            }
            UIView.addKeyframe(withRelativeStartTime: 0.5, relativeDuration: 0.5) {
                dimmingView.alpha = restingAlpha
            }
        }
    }
    
    private func scheduleItemActivation() {
        let interval = -0.00230258509 / log(interpolatedLocation.decelerationFactor)
        itemActivationTimer?.invalidate()
        itemActivationTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else {
                return
            }
            
            self.itemActivationTimer = nil
            if !self.defersItemActivation {
                self.activateItemToActivate()
            }
        }
    }
    
    func activateItemToActivate() {
        guard let item = itemToActivate else {
            return
        }
        
        selectTab(for: item)
        dismissWithItemAtCurrentDecelerationFactor(item)
    }
    
    func resetToSteadyState() {
        resetInterpolatedValues()
        updateDisplayLink()
        setNeedsLayout()
    }
    
    func resetInterpolatedValues() {
        interpolatedLocation.reset(to: constrainedLocation(interpolatedLocation.targetLocation))
        privateModeIntroDepth.resetToTargetValue()
        for item in displayedItems {
            if let location = item.interpolatedLocation {
                location.reset(to: location.targetLocation)
            }
            
            for value in item.interpolatedValues {
                value.reset(to: value.targetValue)
            }
        }
    }
    
    // MARK: - Targets
    
    func targetLocationForPresentation() -> TabOverviewLocation {
        if let itemToActivate, items.contains(where: { $0 === itemToActivate }) {
            return targetLocationCentered(on: targetLocation(for: itemToActivate, in: items))
        }
        
        guard let item = currentItem else {
            return constrainedLocation(.zero)
        }
        
        let centered = targetLocationCentered(on: targetLocation(for: item, in: items))
        return constrainedLocation(centered)
    }
    
    func targetLocationForDismissal(with item: TabOverviewItem) -> TabOverviewLocation {
        var target = targetLocation(for: item, in: items)
        if presentedTabLayout == .grid, !targetItemLiftsFromGrid {
            target.offset.y += itemHeaderHeight
        }
        
        return target
    }
    
    // MARK: - Interactive Presentation
    
    func beginInteractivePresentation(offset: CGPoint, scale: CGFloat) {
        let previousState = presentationState
        if presentationState == .presenting || presentationState == .presented {
            interactivePresentationStartingItem = nil
        } else {
            interactivePresentationStartingItem = currentItem
        }
        
        isPresentingInteractively = true
        shiftLocationsForEffectiveLayoutIfNeeded()
        updatePanGesture()
        
        let now = CACurrentMediaTime()
        interactivePresentationZoomLockStartTime = -.greatestFiniteMagnitude
        if interactivePresentationStartingItem == nil, let item = item(at: offset), let itemLocation = item.interpolatedLocation?.location {
            let cameraLocation = interpolatedLocation.location
            let cameraScale = exp(cameraLocation.logScale)
            let itemScale = exp(itemLocation.logScale)
            var lockOffset = itemLocation.offset
            if !TabOverviewMath.isEqual(cameraScale, itemScale, epsilon: 0.0001) {
                lockOffset = CGPoint(
                    x: (cameraScale * itemLocation.offset.x - cameraLocation.offset.x * itemScale) / (cameraScale - itemScale),
                    y: (cameraScale * itemLocation.offset.y - cameraLocation.offset.y * itemScale) / (cameraScale - itemScale)
                )
            }
            
            interactivePresentationZoomLockOffset = lockOffset
            interactivePresentationZoomLockStartTime = now
            if presentedTabLayout == .grid, targetItemLiftsFromGrid {
                interactivelyLiftingItem = item
                selectTab(for: item)
            }
        }
        
        beginPresentation()
        
        if presentedTabLayout != .grid || !targetItemLiftsFromGrid {
            interpolatedLocation.reset(to: interpolatedLocation.location)
            interpolatedLocation.beginInteraction(at: now)
            interactivePresentationLastOffset = offset
            interactivePresentationLastLogScale = log(scale)
        } else {
            if interactivelyLiftingItem == nil {
                interactivelyLiftingItem = currentItem
            }
            
            if let itemLocation = interactivelyLiftingItem?.interpolatedLocation {
                if previousState != .hidden {
                    interpolatedLocation.reset(to: interpolatedLocation.location)
                    itemLocation.reset(to: itemLocation.location)
                } else {
                    let target = targetLocationForPresentation()
                    interpolatedLocation.reset(to: target)
                    var itemTarget = target
                    itemTarget.offset.y -= itemHeaderHeight
                    itemLocation.reset(to: itemTarget)
                }
                
                itemLocation.beginInteraction(at: now)
                let itemScale = exp(itemLocation.location.logScale)
                let referenceBounds = itemReferenceBounds
                interactivePresentationLastOffset = CGPoint(
                    x: referenceBounds.width / (itemScale + itemScale) - offset.x * itemScale,
                    y: referenceBounds.height / (itemScale + itemScale) - offset.y * itemScale
                )
            }
            
            interactivePresentationLastLogScale = -log(scale)
        }
        
        itemActivationTimer?.invalidate()
        itemActivationTimer = nil
        itemToActivate = nil
    }
    
    func updateInteractivePresentation(offset: CGPoint, scale: CGFloat, animated: Bool) {
        let liftingLocation = interactivelyLiftingItem?.interpolatedLocation
        let logScale = liftingLocation == nil ? log(scale) : -log(scale)
        let currentLogScale = (liftingLocation ?? interpolatedLocation).location.logScale
        let gridLogScale = log(thumbnailScale(itemCount: items.count))
        
        var baseLogScale = currentLogScale
        if gridLogScale >= 0.001 {
            baseLogScale = TabOverviewMath.removeRubberBand(currentLogScale, bound: max(currentLogScale, 0), range: gridLogScale)
        }
        var targetLogScale = baseLogScale + logScale - interactivePresentationLastLogScale
        let bound = liftingLocation == nil ? max(targetLogScale, 0) : max(min(gridLogScale, targetLogScale), 0)
        if gridLogScale >= 0.001 {
            targetLogScale = TabOverviewMath.rubberBand(targetLogScale, bound: bound, range: gridLogScale)
        }
        
        var offset = offset
        if liftingLocation != nil {
            let itemScale = exp(targetLogScale)
            let referenceBounds = itemReferenceBounds
            offset = CGPoint(
                x: referenceBounds.width / (itemScale + itemScale) - offset.x * itemScale,
                y: referenceBounds.height / (itemScale + itemScale) - offset.y * itemScale
            )
        }
        
        let now = CACurrentMediaTime()
        let lock = min(max(1 - (now - interactivePresentationZoomLockStartTime) * 2, 0), 1)
        let centeringOffset = CGPoint(
            x: interactivePresentationZoomLockOffset.x * lock + offset.x * (1 - lock),
            y: interactivePresentationZoomLockOffset.y * lock + offset.y * (1 - lock)
        )
        let lastCenteringOffset = CGPoint(
            x: interactivePresentationZoomLockOffset.x * lock + interactivePresentationLastOffset.x * (1 - lock),
            y: interactivePresentationZoomLockOffset.y * lock + interactivePresentationLastOffset.y * (1 - lock)
        )
        (liftingLocation ?? interpolatedLocation).moveLogScale(
            by: targetLogScale - currentLogScale,
            centeringOffset: centeringOffset,
            lastCenteringOffset: lastCenteringOffset,
            at: now,
            shiftingLocation: !animated
        )
        
        if let activeItem {
            updateSnapshotAlpha(for: activeItem)
        }
        
        setNeedsLayout()
        
        interactivePresentationLastOffset = offset
        interactivePresentationLastLogScale = logScale
    }
    
    func endInteractivePresentation() {
        isPresentingInteractively = false
        let liftingItem = interactivelyLiftingItem
        interactivelyLiftingItem = nil
        (liftingItem?.interpolatedLocation ?? interpolatedLocation).endInteraction()
        interpolatedLocation.setDecelerationFactor(UX.releaseDeceleration)
        
        for item in displayedItems {
            item.heightTransitionPercent.decelerationFactor = UX.releaseHeightDeceleration
        }
        
        if let liftingItem {
            updateTargetLocation(for: liftingItem)
        } else {
            interpolatedLocation.targetLocation = constrainedLocation(rescaleLocation(interpolatedLocation.targetLocation, centeringAt: 0))
        }
        
        if let startingItem = interactivePresentationStartingItem {
            updateSnapshotAlpha(for: startingItem)
            if startingItem !== activeItem {
                startingItem.snapshotAlpha.resetToTargetValue()
                startingItem.topBackdropHeight.resetToTargetValue()
            }
        }
        
        updatePanGesture()
        shouldBounceToConstrainedLocation = false
        updateDisplayLink()
    }
    
    func setPresentedTabLayout(_ layout: TabLayout) {
        guard layout != presentedTabLayout else {
            return
        }
        
        let item = closestItem(to: interpolatedLocation.targetLocation)
        presentedTabLayout = layout
        updateTabCloseRecognizer()
        if let item {
            interpolatedLocation.targetLocation = targetLocationCentered(on: targetLocation(for: item, in: items))
        }
        
        setNeedsLayout()
    }
    
    // MARK: - Live Content
    
    func updateBorrowedContentView() {
        let wantsBorrowedContent = wantsBorrowedContentView
        let item = currentItem
        if let activeItem, activeItem !== item || !wantsBorrowedContent {
            relinquishBorrowedContentView()
        }
        
        guard wantsBorrowedContent, let item, activeItem !== item, item.itemView != nil else {
            return
        }
        
        let slotView = UIView()
        slotView.layer.anchorPoint = .zero
        slotView.isHidden = true
        slotView.frame = bounds
        slotView.isUserInteractionEnabled = presentationState == .dismissing
        item.setBorrowedContentView(slotView)
        activeItem = item
        setContentViewBorrowed(true)
        updateSnapshotAlpha(for: item)
        item.snapshotAlpha.resetToTargetValue()
        setNeedsLayout()
    }
    
    private var wantsBorrowedContentView: Bool {
        guard !items.isEmpty, presentationState != .hidden else {
            return false
        }
        
        guard presentationState != .dismissing, !isPresentingInteractively else {
            return true
        }
        
        if let item = currentItem {
            let progress = currentScalePercentage(for: item.interpolatedLocation?.location)
            if TabOverviewMath.isEqual(progress, 0, epsilon: 0.0001) || (progress < 1 && !hasValidSnapshot(for: item)) {
                return true
            }
        }
        
        guard let activeItem else {
            return false
        }
        
        return !activeItem.snapshotAlpha.isSteady(at: 1)
    }
    
    func relinquishBorrowedContentView() {
        guard let item = activeItem, item.borrowedContentView != nil else {
            return
        }
        
        item.setBorrowedContentView(nil)
        activeItem = nil
        setContentViewBorrowed(false)
        updateSnapshotAlpha(for: item)
        item.snapshotAlpha.resetToTargetValue()
        if presentationState == .hidden {
            item.topBackdropHeight.resetToTargetValue()
        }
        
        setNeedsLayout()
    }
    
    private func setContentViewBorrowed(_ isBorrowed: Bool) {
        guard let contentView = presentationContext?.contentView, let superview, contentView.superview === superview else {
            return
        }
        
        if !isBorrowed {
            activeItemContainerView.removeFromSuperview()
        }
        
        let overviewIndex = superview.subviews.firstIndex(of: self)
        let contentIndex = superview.subviews.firstIndex(of: contentView)
        if let overviewIndex, let contentIndex, (overviewIndex < contentIndex) != isBorrowed {
            superview.exchangeSubview(at: overviewIndex, withSubviewAt: contentIndex)
        }
        
        if isBorrowed {
            superview.insertSubview(activeItemContainerView, aboveSubview: contentView)
        }
    }
    
    func syncBorrowedContent() {
        guard let contentView = presentationContext?.contentView else {
            return
        }
        
        guard let itemView = activeItem?.itemView, let slotView = itemView.borrowedContentView, !slotView.isHidden,
              let superview = contentView.superview else {
            contentView.setTransitionTransform(.identity)
            contentView.mask = nil
            contentView.setTransitionInteractionEnabled(true)
            contentView.setTransitionHidden(presentationState != .hidden)
            return
        }
        
        itemView.layoutIfNeeded()
        let slotFrame = slotView.convert(slotView.bounds, to: superview)
        let contentFrame = CGRect(
            x: contentView.center.x - contentView.bounds.width / 2,
            y: contentView.center.y - contentView.bounds.height / 2,
            width: contentView.bounds.width,
            height: contentView.bounds.height
        )
        guard contentFrame.width > 0, slotFrame.width > 0 else {
            return
        }
        
        let scale = slotFrame.width / contentFrame.width
        let center = CGPoint(x: contentFrame.midX, y: contentFrame.midY)
        contentView.setTransitionTransform(CGAffineTransform(
            a: scale,
            b: 0,
            c: 0,
            d: scale,
            tx: slotFrame.minX - center.x - scale * (contentFrame.minX - center.x),
            ty: slotFrame.minY - center.y - scale * (contentFrame.minY - center.y)
        ))
        
        let maskView = contentView.mask ?? UIView()
        maskView.backgroundColor = .black
        maskView.layer.cornerCurve = .continuous
        
        let clipFrame = itemView.previewView.convert(itemView.previewView.bounds, to: superview)
        maskView.frame = CGRect(
            x: (clipFrame.minX - slotFrame.minX) / scale,
            y: (clipFrame.minY - slotFrame.minY) / scale,
            width: clipFrame.width / scale,
            height: clipFrame.height / scale
        )
        maskView.layer.cornerRadius = itemView.renderedCornerRadius(in: superview) / scale
        contentView.mask = maskView
        contentView.setTransitionInteractionEnabled(slotView.isUserInteractionEnabled)
        contentView.setTransitionHidden(false)
    }
    
    // MARK: - Snapshots
    
    func updateSnapshotAlpha(for item: TabOverviewItem) {
        let location = item.interpolatedLocation?.location
        let squish = titleViewSquishPercentage(for: location)
        
        var snapshotAlpha: CGFloat = 1
        if activeItem === item {
            snapshotAlpha = snapshotFadePercentage(for: location)
        }
        if isPresentingInteractively {
            snapshotAlpha = snapshotAlpha.rounded()
        }
        
        let isPresentingActiveItem = activeItem === item && presentationState != .dismissing
        let showsLivePage = isPresentingActiveItem && squish <= 0 && !hasValidSnapshot(for: item)
        if showsLivePage {
            snapshotAlpha = 0
        }
        
        item.snapshotAlpha.setTargetValue(snapshotAlpha)
        item.topBackdropHeight.setTargetValue(itemHeaderHeight - squish * itemHeaderHeight)
        
        if presentationState == .hidden {
            item.snapshotAlpha.resetToTargetValue()
            item.topBackdropHeight.resetToTargetValue()
        }
        
        if displayLink == nil, isItemAnimating(item) {
            updateDisplayLink()
        }
    }
    
    func isItemAnimating(_ item: TabOverviewItem) -> Bool {
        return itemToActivate === item || !item.interpolatedValuesAreSteady
    }
}
