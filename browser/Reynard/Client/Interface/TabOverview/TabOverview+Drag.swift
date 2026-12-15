//
//  TabOverview+Drag.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

extension TabOverview: UIDragInteractionDelegate, UIDropInteractionDelegate {
    // MARK: - Drag
    
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard pendingDragSession == nil, dropAnimationCount == 0, !lastDecelerationWasInterrupted else {
            return []
        }
        
        pendingDragSession = session
        return dragItems(at: session.location(in: self), excluding: [])
    }
    
    func dragInteraction(_ interaction: UIDragInteraction, itemsForAddingTo session: UIDragSession, withTouchAt point: CGPoint) -> [UIDragItem] {
        return dragItems(at: point, excluding: draggedItems(in: session))
    }
    
    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: UIDragSession) -> UITargetedDragPreview? {
        return liftedItem(for: item).flatMap(liftingPreview(for:))
    }
    
    func liftingPreview(for item: TabOverviewItem) -> UITargetedDragPreview? {
        guard presentationState != .hidden, let itemView = view(for: item) else {
            return nil
        }
        
        let parameters = UIDragPreviewParameters()
        parameters.backgroundColor = .clear
        return UITargetedDragPreview(view: itemView.previewView, parameters: parameters)
    }
    
    func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: UIDragSession) {
        pendingDragSession = nil
        transitionDragState(to: .lifted, from: nil, in: session)
    }
    
    func dragInteraction(_ interaction: UIDragInteraction, session: UIDragSession, willAdd items: [UIDragItem], for addingInteraction: UIDragInteraction) {
        transitionDragState(to: .lifted, from: nil, in: session)
        
        guard placeholderItem != nil else {
            return
        }
        
        for item in items {
            if let item = liftedItem(for: item) {
                hiddenTabIDs.insert(item.tabID)
            }
        }
        
        syncItems()
    }
    
    func dragInteraction(_ interaction: UIDragInteraction, session: UIDragSession, willEndWith operation: UIDropOperation) {
        transitionDragState(to: .none, from: .lifted, in: session)
    }
    
    func dragInteraction(_ interaction: UIDragInteraction, session: UIDragSession, didEndWith operation: UIDropOperation) {
        releaseLiftedItems(in: session)
    }
    
    @objc(_dragInteractionDidCancelLiftWithoutDragging:)
    func dragInteractionDidCancelLiftWithoutDragging(_ interaction: UIDragInteraction) {
        if let pendingDragSession {
            releaseLiftedItems(in: pendingDragSession)
        }
        pendingDragSession = nil
    }
    
    private func dragItems(at point: CGPoint, excluding excludedItems: [TabOverviewItem]) -> [UIDragItem] {
        guard let item = item(at: point), item.dragState == .none, !item.isPlaceholder else {
            return []
        }
        
        let isExcluded = excludedItems.contains { $0 === item }
        guard !isExcluded, presentationState == .presented else {
            return []
        }
        
        guard let tab = tab(for: item) else {
            return []
        }
        
        liftedItems[tab.id] = item
        return [UIDragItem(tab: tab)]
    }
    
    private func releaseLiftedItems(in session: UIDragSession) {
        for item in session.items {
            if let tabID = item.draggedTab?.id {
                liftedItems[tabID] = nil
            }
        }
    }
    
    private func transitionDragState(to state: TabOverviewItem.DragState, from previousState: TabOverviewItem.DragState?, in session: UIDragSession) {
        for item in draggedItems(in: session) {
            if previousState == nil || item.dragState == previousState {
                item.dragState = state
            }
        }
        
        setNeedsLayout()
    }
    
    // MARK: - Drop
    
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        return session.localDragSession.map { !draggedTabs(in: $0).isEmpty } ?? false
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
        reorderingAutoscroller.beginInteraction()
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        guard presentationState == .presented, let dragSession = session.localDragSession else {
            return UIDropProposal(operation: .cancel)
        }
        
        let point = session.location(in: self)
        reorderingAutoscroller.updateInteraction(at: point)
        insertPlaceholderIfNeeded(at: point, for: dragSession)
        movePlaceholderIfNeeded(to: point)
        return UIDropProposal(operation: .move)
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
        cleanUpPlaceholder(for: session)
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard let dragSession = session.localDragSession, let placeholderIndex else {
            return
        }
        
        let droppedItems = draggedItems(in: dragSession)
        for item in droppedItems {
            item.dragState = .dropped
        }
        
        if droppedItems.isEmpty {
            moveTabs(fromOtherWindow: draggedTabs(in: dragSession), toPlaceholderAt: placeholderIndex)
        } else {
            moveTabs(of: droppedItems, toPlaceholderAt: placeholderIndex)
        }
        placeholderItem = nil
        self.placeholderIndex = nil
        for item in droppedItems {
            hiddenTabIDs.remove(item.tabID)
        }
        
        syncItems()
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, previewForDropping item: UIDragItem, withDefault defaultPreview: UITargetedDragPreview) -> UITargetedDragPreview? {
        guard let item = liftedItem(for: item) else {
            return nil
        }
        
        let itemView = makeItemView()
        configureItemView(itemView, for: item)
        item.dropPreviewItemView = itemView
        let frame = rect(for: targetLocation(for: item, in: items))
        itemView.frame = frame
        itemView.snapshotView.alpha = 1
        itemView.cornerRadius = UX.gridCornerRadius
        itemView.windowSize = window?.bounds.size ?? bounds.size
        itemView.topBackdropHeight = itemHeaderHeight
        itemView.transitionProgress = 1
        itemView.usesRowLayout = presentedTabLayout == .row
        itemView.layoutIfNeeded()
        
        let parameters = UIDragPreviewParameters()
        parameters.backgroundColor = .clear
        let previewView = itemView.previewView
        previewView.layer.zPosition = UX.dropPreviewZPosition
        let previewFrame = previewView.convert(previewView.bounds, to: itemView).offsetBy(dx: frame.minX, dy: frame.minY)
        let previewTarget = UIDragPreviewTarget(container: scrollingContainerView, center: CGPoint(x: previewFrame.midX, y: previewFrame.midY))
        return UITargetedDragPreview(view: previewView, parameters: parameters, target: previewTarget)
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, item: UIDragItem, willAnimateDropWith animator: UIDragAnimating) {
        guard let item = liftedItem(for: item) else {
            return
        }
        
        animator.addCompletion { _ in
            item.dragState = .none
        }
        
        if let itemView = view(for: item) {
            UIView.performWithoutAnimation {
                itemView.alpha = 0
            }
            animator.addAnimations {
                itemView.alpha = 1
            }
        }
        
        dropAnimationCount += 1
        animator.addCompletion { [weak self] _ in
            guard let self else {
                return
            }
            
            self.dropAnimationCount -= 1
            item.dropPreviewItemView = nil
            self.layOutDisplayedItem(item, forceVisible: false)
        }
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
        cleanUpPlaceholder(for: session)
    }
    
    // MARK: - Placeholder
    
    private func insertPlaceholderIfNeeded(at point: CGPoint, for dragSession: UIDragSession) {
        guard placeholderItem == nil, let dataSource else {
            return
        }
        
        let target = targetItem(forDropAt: point)
        for item in draggedItems(in: dragSession) {
            hiddenTabIDs.insert(item.tabID)
        }
        
        let tabs = mode == .privateTabs ? dataSource.privateTabs : dataSource.regularTabs
        let targetIndex = target.flatMap { target in tabs.firstIndex { $0.id == target.tabID } }
        let insertionIndex = targetIndex.map { $0 + 1 } ?? 0
        placeholderItem = TabOverviewItem(tabID: UUID(), isPlaceholder: true)
        placeholderIndex = tabs[..<insertionIndex].filter { !hiddenTabIDs.contains($0.id) }.count
        syncItems()
    }
    
    private func movePlaceholderIfNeeded(to point: CGPoint) {
        guard let placeholderItem, let target = targetItem(forDropAt: point) else {
            return
        }
        
        let targetIndex = items.firstIndex { $0 === target }
        guard let targetIndex, shouldMove(placeholderItem, over: target, dropLocation: point) else {
            return
        }
        
        placeholderIndex = targetIndex
        syncItems()
    }
    
    private func cleanUpPlaceholder(for session: UIDropSession) {
        reorderingAutoscroller.endInteraction()
        
        guard placeholderItem != nil else {
            return
        }
        
        placeholderItem = nil
        placeholderIndex = nil
        if let dragSession = session.localDragSession {
            for item in draggedItems(in: dragSession) {
                hiddenTabIDs.remove(item.tabID)
            }
        }
        
        syncItems()
    }
    
    private func moveTabs(of droppedItems: [TabOverviewItem], toPlaceholderAt placeholderIndex: Int) {
        guard let dataSource else {
            return
        }
        
        var order = (mode == .privateTabs ? dataSource.privateTabs : dataSource.regularTabs).map(\.id)
        let droppedIDs = droppedItems.map(\.tabID)
        let remainingIDs = order.filter { !droppedIDs.contains($0) }
        let shownIDs = remainingIDs.filter { !hiddenTabIDs.contains($0) }
        let nextShownID = shownIDs.indices.contains(placeholderIndex) ? shownIDs[placeholderIndex] : nil
        let insertionIndex = nextShownID.flatMap { remainingIDs.firstIndex(of: $0) } ?? remainingIDs.count
        var finalOrder = remainingIDs
        finalOrder.insert(contentsOf: droppedIDs, at: insertionIndex)
        
        for (destinationIndex, tabID) in finalOrder.enumerated() {
            guard let sourceIndex = order.firstIndex(of: tabID), sourceIndex != destinationIndex else {
                continue
            }
            
            dataSource.moveTab(from: sourceIndex, to: destinationIndex, mode: mode.tabMode)
            order.insert(order.remove(at: sourceIndex), at: destinationIndex)
        }
    }
    
    private func moveTabs(fromOtherWindow tabs: [Tab], toPlaceholderAt placeholderIndex: Int) {
        guard let dataSource else {
            return
        }
        
        let tabIDs = (mode == .privateTabs ? dataSource.privateTabs : dataSource.regularTabs).map(\.id)
        let shownIDs = tabIDs.filter { !hiddenTabIDs.contains($0) }
        let nextShownID = shownIDs.indices.contains(placeholderIndex) ? shownIDs[placeholderIndex] : nil
        let insertionIndex = nextShownID.flatMap { tabIDs.firstIndex(of: $0) } ?? tabIDs.count
        for (offset, tab) in tabs.enumerated() {
            dataSource.moveTab(withID: tab.id, to: insertionIndex + offset)
        }
    }
    
    // MARK: - Targets
    
    private func draggedItems(in session: UIDragSession) -> [TabOverviewItem] {
        return session.items.compactMap(liftedItem(for:))
    }
    
    private func draggedTabs(in session: UIDragSession) -> [Tab] {
        return session.items.compactMap(\.draggedTab).filter { $0.isPrivate == (mode == .privateTabs) }
    }
    
    private func liftedItem(for dragItem: UIDragItem) -> TabOverviewItem? {
        return dragItem.draggedTab.flatMap { liftedItems[$0.id] }
    }
    
    func view(for item: TabOverviewItem) -> TabOverviewItemView? {
        layOutDisplayedItem(item, forceVisible: true)
        return item.itemView
    }
    
    func targetItem(forDropAt point: CGPoint) -> TabOverviewItem? {
        let camera = interpolatedLocation.location
        let scale = exp(camera.logScale)
        return closestItem { item in
            guard let target = item.interpolatedLocation?.targetLocation else {
                return .greatestFiniteMagnitude
            }
            
            var rect = self.rect(for: target)
            rect.origin = CGPoint(x: rect.minX * scale + camera.offset.x, y: rect.minY * scale + camera.offset.y)
            let dx = point.x - rect.midX
            let dy = point.y - rect.midY
            return dx * dx + dy * dy
        }
    }
    
    private func shouldMove(_ placeholder: TabOverviewItem, over target: TabOverviewItem, dropLocation: CGPoint) -> Bool {
        guard target !== placeholder, presentationState == .presented else {
            return false
        }
        
        let placeholderFrame = frame(of: placeholder)
        let targetFrame = frame(of: target)
        let dy = targetFrame.midY - placeholderFrame.midY
        let dx = targetFrame.midX - placeholderFrame.midX
        
        if dy == 0, dropLocation.y < targetFrame.minY || dropLocation.y > targetFrame.maxY {
            return true
        }
        if dy > 0, dropLocation.y > targetFrame.maxY - targetFrame.height / 3 {
            return true
        }
        if dy < 0, dropLocation.y < targetFrame.minY + targetFrame.height / 3 {
            return true
        }
        if dx == 0, dropLocation.x < targetFrame.minX || dropLocation.y > targetFrame.maxX {
            return true
        }
        if dx > 0, dropLocation.x > min(targetFrame.maxX, bounds.maxX - 100) - targetFrame.width / 3 {
            return true
        }
        return dx < 0 && dropLocation.x < max(targetFrame.minX, bounds.minX + 100) + targetFrame.width / 3
    }
    
    private func frame(of item: TabOverviewItem) -> CGRect {
        guard let location = item.interpolatedLocation?.location else {
            return .zero
        }
        
        return convert(rect(for: location), from: scrollingContainerView)
    }
    
    // MARK: - Autoscroll
    
    func handleAutoscroll(by delta: CGPoint) {
        let location = interpolatedLocation.location
        let shifted = constrainedLocation(TabOverviewLocation(
            offset: CGPoint(x: location.offset.x - delta.x, y: location.offset.y - delta.y),
            zOffset: location.zOffset,
            logScale: location.logScale
        ))
        interpolatedLocation.move(
            by: CGPoint(x: shifted.offset.x - location.offset.x, y: shifted.offset.y - location.offset.y),
            at: CACurrentMediaTime()
        )
        setNeedsLayout()
    }
}

final class TabOverviewReorderingAutoscroller {
    private enum UX {
        static let maximumSpeed: CGFloat = 1.5
        static let edgeInset: CGFloat = 150
    }
    
    var scrollableRect = CGRect.zero
    var onScroll: ((CGPoint) -> Void)?
    
    private var velocity = CGPoint.zero
    private var offsetError = CGPoint.zero
    private var displayLink: CADisplayLink?
    
    func beginInteraction() {
        offsetError = .zero
    }
    
    func updateInteraction(at point: CGPoint) {
        var velocity = CGPoint.zero
        let verticalSpeed = UX.maximumSpeed * scrollableRect.height
        let topDistance = point.y - scrollableRect.minY
        let bottomDistance = scrollableRect.maxY - point.y
        if topDistance < UX.edgeInset {
            velocity.y = -verticalSpeed * (UX.edgeInset - topDistance) / UX.edgeInset
        } else if bottomDistance < UX.edgeInset {
            velocity.y = verticalSpeed * (UX.edgeInset - bottomDistance) / UX.edgeInset
        }
        
        setVelocity(velocity)
    }
    
    func endInteraction() {
        setVelocity(.zero)
    }
    
    private func setVelocity(_ velocity: CGPoint) {
        guard abs(velocity.x) >= 0.01 || abs(velocity.y) >= 0.01 else {
            displayLink?.invalidate()
            displayLink = nil
            self.velocity = .zero
            return
        }
        
        if displayLink == nil {
            let displayLink = CADisplayLink(target: self, selector: #selector(step(_:)))
            if #available(iOS 15.0, *) {
                displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            }
            displayLink.add(to: .main, forMode: .common)
            self.displayLink = displayLink
        }
        
        self.velocity = velocity
    }
    
    @objc private func step(_ displayLink: CADisplayLink) {
        let scale = UIScreen.main.scale
        let x = displayLink.duration * velocity.x + offsetError.x
        let y = displayLink.duration * velocity.y + offsetError.y
        let wholeX = (x * scale).rounded(.towardZero)
        let wholeY = (y * scale).rounded(.towardZero)
        offsetError = CGPoint(x: x - wholeX / scale, y: y - wholeY / scale)
        onScroll?(CGPoint(x: wholeX / scale, y: wholeY / scale))
    }
}
