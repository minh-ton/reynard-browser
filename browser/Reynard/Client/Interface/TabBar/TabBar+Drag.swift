//
//  TabBar+Drag.swift
//  Reynard
//
//  Created by Minh Ton on 13/12/26.
//

import UIKit

extension TabBar: UIDragInteractionDelegate, UIDropInteractionDelegate {
    // MARK: - Drag
    
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard pendingDragSession == nil, dropAnimationCount == 0 else {
            return []
        }
        
        pendingDragSession = session
        return dragItems(at: session.location(in: contentView), excluding: [])
    }
    
    func dragInteraction(_ interaction: UIDragInteraction, itemsForAddingTo session: UIDragSession, withTouchAt point: CGPoint) -> [UIDragItem] {
        return dragItems(at: convert(point, to: contentView), excluding: draggedItems(in: session))
    }
    
    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: UIDragSession) -> UITargetedDragPreview? {
        return liftedItem(for: item).flatMap(liftingPreview(for:))
    }
    
    func liftingPreview(for item: TabBarItem) -> UITargetedDragPreview? {
        guard let itemView = item.view,
              let container = itemView.superview,
              let itemIndex = items.firstIndex(where: { $0 === item }) else {
            return nil
        }
        
        let previewView = TabBarItemView()
        item.configure(previewView)
        previewView.setTitleLayout(anchorEdge: .none, width: 0, offset: 0)
        previewView.setVisibleEdge(.none)
        let previewWidth = max(itemView.frame.width, itemWidth)
        previewView.frame.size.width = previewWidth
        previewView.layoutIfNeeded()
        
        let activeIndex = items.firstIndex(where: \.isActive) ?? items.count - 1
        let centerX = itemIndex <= activeIndex
        ? itemView.frame.minX + previewWidth / 2
        : itemView.frame.maxX - previewWidth / 2
        let center = CGPoint(x: centerX, y: itemView.center.y)
        guard #available(iOS 14.0, *), let liftContainer = superview else {
            let target = UIDragPreviewTarget(container: container, center: center)
            return UITargetedDragPreview(view: previewView, parameters: previewParameters(for: previewView), target: target)
        }
        
        let liftPreview = TabBarLiftPreview(itemView: previewView)
        let parameters = UIDragPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.shadowPath = UIBezierPath()
        let target = UIDragPreviewTarget(container: liftContainer, center: container.convert(center, to: liftContainer))
        return UITargetedDragPreview(view: liftPreview, parameters: parameters, target: target)
    }
    
    func dragInteraction(_ interaction: UIDragInteraction, prefersFullSizePreviewsFor session: UIDragSession) -> Bool {
        return true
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
        
        updateItems(currentItems(), animated: true, keeping: nil)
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
    
    private func dragItems(at point: CGPoint, excluding excludedItems: [TabBarItem]) -> [UIDragItem] {
        guard let item = item(at: point), item.dragState == .none, !item.isPlaceholder else {
            return []
        }
        
        let isExcluded = excludedItems.contains { $0 === item }
        guard !isExcluded, let tab = tab(for: item) else {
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
    
    private func transitionDragState(to state: TabBarItem.DragState, from previousState: TabBarItem.DragState?, in session: UIDragSession) {
        for item in draggedItems(in: session) {
            let isInPreviousState = previousState == nil || item.dragState == previousState
            if isInPreviousState {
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
        hoverPreviewController.dismiss()
        dataSource?.beginTrackingDropSession(session)
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        guard let dragSession = session.localDragSession, !draggedTabs(in: dragSession).isEmpty else {
            return UIDropProposal(operation: .forbidden)
        }
        
        let location = session.location(in: contentView)
        let point = CGPoint(x: location.x, y: min(max(location.y, contentView.bounds.minY), contentView.bounds.maxY))
        insertPlaceholderIfNeeded(at: point, for: dragSession)
        movePlaceholderIfNeeded(to: point)
        updateDragAutoScroll(at: point)
        return UIDropProposal(operation: .move)
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
        stopDragAutoScroll()
        cleanUpPlaceholder(for: session)
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard let dragSession = session.localDragSession, let placeholderIndex else {
            return
        }
        
        stopDragAutoScroll()
        
        let droppedItems = draggedItems(in: dragSession)
        for item in droppedItems {
            item.dragState = .dropping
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
        
        let droppedTabIDs = Set(draggedTabs(in: dragSession).map(\.id))
        let newItems = currentItems()
        updateItems(newItems, animated: true, keeping: newItems.first { droppedTabIDs.contains($0.tabID) })
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, previewForDropping item: UIDragItem, withDefault defaultPreview: UITargetedDragPreview) -> UITargetedDragPreview? {
        guard let itemView = liftedItem(for: item)?.view else {
            return nil
        }
        
        let parameters = previewParameters(for: itemView)
        parameters.backgroundColor = .clear
        if #available(iOS 14.0, *) {
            parameters.shadowPath = UIBezierPath()
        }
        
        return UITargetedDragPreview(view: itemView, parameters: parameters)
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, item: UIDragItem, willAnimateDropWith animator: UIDragAnimating) {
        guard let item = liftedItem(for: item) else {
            return
        }
        
        animator.addCompletion { _ in
            item.dragState = .none
        }
        
        if let itemView = item.view {
            UIView.performWithoutAnimation {
                itemView.alpha = 0
            }
            animator.addAnimations {
                itemView.alpha = 1
            }
        }
        
        dropAnimationCount += 1
        animator.addCompletion { [weak self] _ in
            self?.dropAnimationCount -= 1
            self?.setNeedsLayout()
        }
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
        dataSource?.endTrackingDropSession(session)
        stopDragAutoScroll()
        cleanUpPlaceholder(for: session)
    }
    
    private func previewParameters(for itemView: TabBarItemView) -> UIDragPreviewParameters {
        let parameters = UIDragPreviewParameters()
        parameters.visiblePath = UIBezierPath(
            roundedRect: itemView.bounds.inset(by: TabBarItemView.contentInsets),
            cornerRadius: TabBarItemView.contentCornerRadius
        )
        return parameters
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
        
        let tabs = dataSource.activeTabs
        let targetIndex = target.flatMap { target in tabs.firstIndex { $0.id == target.tabID } }
        let insertionIndex = targetIndex.map { $0 + 1 } ?? 0
        placeholderItem = TabBarItem(tabID: UUID(), isPlaceholder: true)
        placeholderIndex = tabs[..<insertionIndex].filter { !hiddenTabIDs.contains($0.id) }.count
        updateItems(currentItems(), animated: true, keeping: items.first(where: \.isActive))
    }
    
    func movePlaceholderIfNeeded(to point: CGPoint) {
        guard let placeholderItem, let target = targetItem(forDropAt: point) else {
            return
        }
        
        let targetIndex = items.firstIndex { $0 === target }
        guard let targetIndex, shouldMove(placeholderItem, over: target, dropLocation: point) else {
            return
        }
        
        placeholderIndex = targetIndex
        updateItems(currentItems(), animated: true, keeping: placeholderItem)
    }
    
    private func cleanUpPlaceholder(for session: UIDropSession) {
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
        
        updateItems(currentItems(), animated: true, keeping: items.first(where: \.isActive))
    }
    
    private func moveTabs(of droppedItems: [TabBarItem], toPlaceholderAt placeholderIndex: Int) {
        guard let dataSource else {
            return
        }
        
        var order = dataSource.activeTabs.map(\.id)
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
            
            dataSource.moveTab(from: sourceIndex, to: destinationIndex, mode: dataSource.selectedTabMode)
            order.insert(order.remove(at: sourceIndex), at: destinationIndex)
        }
    }
    
    private func moveTabs(fromOtherWindow tabs: [Tab], toPlaceholderAt placeholderIndex: Int) {
        guard let dataSource else {
            return
        }
        
        let tabIDs = dataSource.activeTabs.map(\.id)
        let shownIDs = tabIDs.filter { !hiddenTabIDs.contains($0) }
        let nextShownID = shownIDs.indices.contains(placeholderIndex) ? shownIDs[placeholderIndex] : nil
        let insertionIndex = nextShownID.flatMap { tabIDs.firstIndex(of: $0) } ?? tabIDs.count
        for (offset, tab) in tabs.enumerated() {
            dataSource.moveTab(withID: tab.id, to: insertionIndex + offset)
        }
    }
    
    // MARK: - Targets
    
    var isReorderingTabs: Bool {
        return !liftedItems.isEmpty
    }
    
    private func draggedItems(in session: UIDragSession) -> [TabBarItem] {
        return session.items.compactMap(liftedItem(for:))
    }
    
    private func draggedTabs(in session: UIDragSession) -> [Tab] {
        return session.items.compactMap(\.draggedTab).filter { $0.mode == dataSource?.selectedTabMode }
    }
    
    private func liftedItem(for dragItem: UIDragItem) -> TabBarItem? {
        return dragItem.draggedTab.flatMap { liftedItems[$0.id] }
    }
    
    private func targetItem(forDropAt point: CGPoint) -> TabBarItem? {
        let minimumWidth = roundToPixels(itemWidth) - 1 / max(traitCollection.displayScale, 1)
        let candidates = items.filter { $0.hasView && $0.frame.width >= minimumWidth }
        return candidates.min { abs(point.x - $0.frame.midX) < abs(point.x - $1.frame.midX) }
    }
    
    private func shouldMove(_ placeholder: TabBarItem, over target: TabBarItem, dropLocation: CGPoint) -> Bool {
        guard target !== placeholder else {
            return false
        }
        
        let targetFrame = target.frame
        let bounds = contentView.bounds
        let dx = targetFrame.midX - placeholder.frame.midX
        
        let isOutsideTarget = dropLocation.x < targetFrame.minX || dropLocation.y > targetFrame.maxX
        if dx == 0, isOutsideTarget {
            return true
        }
        
        let trailingThreshold = min(targetFrame.maxX, bounds.maxX - 100) - targetFrame.width / 3
        if dx > 0, dropLocation.x > trailingThreshold {
            return true
        }
        
        let leadingThreshold = max(targetFrame.minX, bounds.minX + 100) + targetFrame.width / 3
        return dx < 0 && dropLocation.x < leadingThreshold
    }
}

final class TabBarSpringLoadingBehavior: NSObject, UISpringLoadedInteractionBehavior, UISpringLoadedInteractionEffect {
    private let behavior: UISpringLoadedInteractionBehavior = UISpringLoadedInteraction._defaultInteractionBehavior()
    private let effect: UISpringLoadedInteractionEffect = UISpringLoadedInteraction._blinkEffect()
    
    func shouldAllow(_ interaction: UISpringLoadedInteraction, with context: UISpringLoadedInteractionContext) -> Bool {
        guard let tabBar = interaction.view as? TabBar, !tabBar.isReorderingTabs else {
            return false
        }
        
        let item = tabBar.item(at: context.location(in: tabBar.contentView))
        context.targetItem = item
        let isAllowed = behavior.shouldAllow(interaction, with: context)
        let isTabItem = item.map { !$0.isPlaceholder } ?? false
        return isAllowed && isTabItem
    }
    
    func interactionDidFinish(_ interaction: UISpringLoadedInteraction) {
        behavior.interactionDidFinish?(interaction)
    }
    
    func interaction(_ interaction: UISpringLoadedInteraction, didChangeWith context: UISpringLoadedInteractionContext) {
        context.targetView = (context.targetItem as? TabBarItem)?.view
        effect.interaction(interaction, didChangeWith: context)
    }
}
