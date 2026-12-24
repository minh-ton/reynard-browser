//
//  TabOverview+Interaction.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

extension TabOverview {
    // MARK: - Gesture State

    func updatePanGesture() {
        scrollPanGestureRecognizer.isEnabled =
            presentationState != .dismissing && !isPresentingInteractively
    }

    func updateTabCloseRecognizer() {
        let canSwipeToClose = presentationState != .dismissing && presentedTabLayout != .row
        closePanGestureRecognizer.isEnabled = canSwipeToClose
        scrollPanGestureRecognizer._setCanPanHorizontally(!canSwipeToClose)
    }

    var isDecelerating: Bool {
        guard !isCameraSteady else {
            return false
        }

        let isSettledInGrid = presentationState == .presented && isGridZoomSettled
        let isScrollingWhileZooming = isZoomingIntoGrid && isScrollDecelerating
        return isSettledInGrid || isScrollingWhileZooming
    }

    var isZoomingIntoGrid: Bool {
        let isPresenting = presentationState == .presenting || presentationState == .presented
        return presentedTabLayout == .grid && isPresenting && !isPresentingInteractively
            && !isGridZoomSettled
    }

    private var isGridZoomSettled: Bool {
        let activeLocation = (activeItem ?? currentItem)?.interpolatedLocation?.location
        return TabOverviewMath.isEqual(
            currentScalePercentage(for: activeLocation), 1, epsilon: 0.00001)
    }

    private var isScrollDecelerating: Bool {
        return interpolatedLocation.decelerationFactor == UX.scrollDeceleration
            || interpolatedLocation.hasScrollAxisDeceleration
    }

    // MARK: - Scrolling

    @objc func handleScrollPan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            interpolatedLocation.beginInteraction(at: CACurrentMediaTime())
            lastPanTranslation = recognizer.translation(in: self)
            isScrollDragging = true
            updateDisplayLink()
            if presentationState == .presented && !isZoomingIntoGrid {
                interpolatedLocation.setDecelerationFactor(UX.scrollDeceleration)
            }
        case .changed:
            let translation = recognizer.translation(in: self)
            let location = interpolatedLocation.location.offset
            var offset = offsetRemovingRubberBand(location)
            switch presentedTabLayout {
            case .row:
                offset.x += translation.x - lastPanTranslation.x
            case .grid:
                offset.y += translation.y - lastPanTranslation.y
            }
            let rubberBandedOffset = rubberBandedOffset(offset)
            interpolatedLocation.move(
                by: CGPoint(
                    x: rubberBandedOffset.x - location.x, y: rubberBandedOffset.y - location.y),
                at: CACurrentMediaTime()
            )
            lastPanTranslation = translation
            updateDisplayLink()
            setNeedsLayout()
        case .ended, .cancelled:
            shouldBounceToConstrainedLocation = true
            let location = interpolatedLocation.location
            let constrained = constrainedLocation(location)
            let isOverscrolled =
                presentedTabLayout == .grid
                ? location.offset.y != constrained.offset.y
                : location.offset.x != constrained.offset.x
            if isOverscrolled {
                interpolatedLocation.setDecelerationFactor(UX.itemDeceleration)
            } else if presentationState == .presented && !isZoomingIntoGrid {
                interpolatedLocation.setDecelerationFactor(UX.scrollDeceleration)
            } else if presentationState == .presenting || isZoomingIntoGrid {
                interpolatedLocation.setScrollAxisDecelerationFactor(
                    UX.scrollDeceleration, isHorizontal: presentedTabLayout == .row)
            }
            interpolatedLocation.endInteraction()
            isScrollDragging = false
            updateDisplayLink()
        default:
            break
        }
    }

    @discardableResult
    func scrollToTop() -> Bool {
        guard presentationState != .dismissing, interpolatedLocation.targetLocation != .zero else {
            return false
        }

        interpolatedLocation.targetLocation = .zero
        interpolatedLocation.setDecelerationFactor(UX.cameraDeceleration)
        updateDisplayLink()
        return true
    }

    // MARK: - Selection

    @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: self)
        if headerView.frame.contains(point) {
            if toolbarPosition == .top {
                scrollToTop()
            }
            return
        }

        guard !isShowingContextMenu else {
            return
        }

        if let item = item(at: point) {
            dismiss(with: item)
        } else if !lastDecelerationWasInterrupted, toolbarPosition == .bottom,
            hitPointIsInEmptySpace(point), let item = currentItem
        {
            dismiss(with: item)
        }
    }

    func item(at point: CGPoint) -> TabOverviewItem? {
        guard !headerView.frame.contains(point) else {
            return nil
        }

        return items.reversed().first { item in
            guard let itemView = item.itemView else {
                return false
            }

            return itemView.bounds.contains(convert(point, to: itemView))
        }
    }

    private func hitPointIsInEmptySpace(_ point: CGPoint) -> Bool {
        guard !items.isEmpty else {
            return false
        }

        let containerPoint = convert(point, to: scrollingContainerView)
        let count = items.count
        let lastRect = rect(
            for: targetLocation(forItemAt: count - 1, itemCount: count, insertionStyle: .none))
        if containerPoint.y > lastRect.maxY {
            return true
        }

        let itemsInLastRow = count % tabsPerRow
        guard itemsInLastRow != 0 else {
            return false
        }

        let rowAboveRect = rect(
            for: targetLocation(
                forItemAt: count - 1 - itemsInLastRow, itemCount: count, insertionStyle: .none))
        return containerPoint.y > rowAboveRect.maxY && containerPoint.x > lastRect.maxX
    }

    // MARK: - Closing

    func canClose(_ item: TabOverviewItem) -> Bool {
        return presentedTabLayout != .row && item !== interactivelyLiftingItem
            && !item.isPlaceholder
    }

    private var closingLastItemOpensNewTab: Bool {
        return items.count == 1 && mode == .regularTabs
    }

    func startClosing(_ item: TabOverviewItem) {
        guard !item.isClosing else {
            return
        }

        item.isClosing = true
        if let location = item.interpolatedLocation {
            item.closeLastLayoutLocation = location.location
        }
        item.closeStartLocation = targetLocation(for: item, in: items)
        item.isCloseSynchronized = synchronizesClosingItems
        if !synchronizesClosingItems {
            item.interpolatedLocation?.setDecelerationFactor(UX.closingDeceleration)
        }
    }

    @objc func handleClosePan(_ recognizer: UIPanGestureRecognizer) {
        let isLeftToRight = effectiveUserInterfaceLayoutDirection == .leftToRight
        let now = CACurrentMediaTime()
        switch recognizer.state {
        case .began:
            swipeClosingItem = item(at: recognizer.location(in: self))
            guard let item = swipeClosingItem else {
                return
            }

            item.interpolatedLocation?.beginInteraction(at: now)
            startClosing(item)
            swipeCloseTranslation = 0
        case .changed:
            guard let item = swipeClosingItem, let location = item.interpolatedLocation else {
                return
            }

            let translation = recognizer.translation(in: self).x
            let range = bounds.width / (thumbnailScale(itemCount: items.count) * 2)
            var distance: CGFloat
            if !canClose(item), translation < 0 {
                distance = -TabOverviewMath.rubberBand(-translation, bound: 0, range: range)
            } else {
                let allowed = isLeftToRight ? min(translation, 0) : max(translation, 0)
                distance = TabOverviewMath.rubberBand(translation, bound: allowed, range: range)
            }
            let current = location.location
            distance *= exp(current.logScale) * (current.zOffset * UX.zScaleFactor + 1)
            location.move(by: CGPoint(x: swipeCloseTranslation - distance, y: 0), at: now)
            swipeCloseTranslation = distance
        case .ended, .cancelled:
            guard let item = swipeClosingItem, let location = item.interpolatedLocation else {
                return
            }

            location.endInteraction()
            item.isClosing = false
            swipeClosingItem = nil
            let projection = location.location.offset.x - location.targetLocation.offset.x
            let projectedDistance = isLeftToRight ? -projection : projection
            let translation = recognizer.translation(in: self).x
            let distance = isLeftToRight ? -translation : translation
            let passesThreshold =
                projectedDistance > UX.swipeCloseVelocityThreshold
                || distance > UX.swipeCloseDistanceThreshold
            let closesItem = canClose(item) && recognizer.state == .ended && passesThreshold
            if closesItem, closingLastItemOpensNewTab {
                closeTab(for: item)
            } else if closesItem {
                item.isClosing = true
                deferredClosingItems.append(item)
                hideInteractivelyClosedItem(item)
            }

            if !item.isClosing {
                location.setDecelerationFactor(UX.itemDeceleration)
            }
        default:
            break
        }

        setNeedsLayout()
    }

    func closeItem(withCloseButton closeButton: UIButton) {
        guard presentationState != .dismissing,
            let item = items.first(where: { $0.itemView?.closeButton === closeButton })
        else {
            return
        }

        if items.count == 1, !closingLastItemOpensNewTab {
            startClosing(item)
            swipeCloseTranslation = 0
            item.interpolatedLocation?.setDecelerationFactor(UX.itemDeceleration)
            deferredClosingItems.append(item)
            hideInteractivelyClosedItem(item)
        } else {
            closeTab(for: item)
        }

        setNeedsLayout()
        updateDisplayedItems()
        crossDissolveToSteadyStateIfNeeded(completion: nil)
    }

    private func hideInteractivelyClosedItem(_ item: TabOverviewItem) {
        hiddenTabIDs.insert(item.tabID)
        syncItems()
    }

    func flushDeferredClosingItems() {
        guard !deferredClosingItems.isEmpty else {
            return
        }

        let closingItems = deferredClosingItems
        deferredClosingItems.removeAll()
        for item in closingItems {
            closeTab(for: item)
            hiddenTabIDs.remove(item.tabID)
        }
    }
}

// MARK: - _UIScrollToTopView

extension TabOverview: _UIScrollToTopView {
    func isScrollEnabled() -> Bool {
        return true
    }

    func _scrollToTopFromTouch(atScreenLocation location: CGPoint, resultHandler: ((Bool) -> Void)?)
    {
        resultHandler?(scrollToTop())
    }
}
