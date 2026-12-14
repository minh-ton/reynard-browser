//
//  TabBarItem.swift
//  Reynard
//
//  Created by Minh Ton on 13/12/26.
//

import UIKit

final class TabBarItem {
    enum DragState {
        case none
        case lifted
        case dropping
    }
    
    let tabID: UUID
    let isPlaceholder: Bool
    var dragState = DragState.none
    weak var tabBar: TabBar?
    
    private(set) var isActive = false
    private(set) var frame = CGRect.zero
    private(set) var isVisibleInTabBar = false
    private var isRemovedFromTabBar = false
    private var isLeadingEdgeVisible = false
    private var isTrailingEdgeVisible = false
    private var isAfterActiveItem = false
    private var showsSelectedBackground = true
    private var titleLayoutWidth: CGFloat = 0
    private var titleOffset: CGFloat = 0
    private var itemView: TabBarItemView?
    private var snapshotView: UIView?
    
    var activeAnimationCount = 0 {
        didSet {
            clearViewsIfNeeded()
            
            if activeAnimationCount != 0 {
                removeSnapshotView()
            }
        }
    }
    
    var hasView: Bool {
        return itemView != nil
    }
    
    var isInactiveTab: Bool {
        return !isActive && !isPlaceholder
    }
    
    private var requiresView: Bool {
        return !isRemovedFromTabBar && (isVisibleInTabBar || activeAnimationCount != 0)
    }
    
    private var visibleEdge: TabBarItemView.Edge {
        if isAfterActiveItem {
            return isTrailingEdgeVisible ? .trailing : .none
        }
        
        return isLeadingEdgeVisible ? .leading : .none
    }
    
    private var titleAnchorEdge: TabBarItemView.Edge {
        return isAfterActiveItem ? .trailing : .leading
    }
    
    init(tabID: UUID, isPlaceholder: Bool = false) {
        self.tabID = tabID
        self.isPlaceholder = isPlaceholder
    }
    
    // MARK: - View
    
    var view: TabBarItemView? {
        if itemView == nil, requiresView, let tabBar {
            let itemView = tabBar.dequeueItemView()
            UIView.performWithoutAnimation {
                configure(itemView)
            }
            self.itemView = itemView
        }
        
        return itemView
    }
    
    func configure(_ itemView: TabBarItemView) {
        itemView.tabBar = tabBar
        itemView.configure(tab: tabBar?.tab(for: self))
        itemView.setActive(isActive)
        itemView.setShowsSelectedBackground(showsSelectedBackground)
        itemView.frame = frame
        itemView.setPlaceholder(isPlaceholder)
        itemView.setHidesTitleText(isPlaceholder)
        itemView.setTitleLayout(anchorEdge: titleAnchorEdge, width: titleLayoutWidth, offset: titleOffset)
        itemView.setVisibleEdge(visibleEdge)
        itemView.closeHandler = { [weak self] in
            guard let self else {
                return
            }
            
            self.tabBar?.itemDidPressCloseButton(self)
        }
    }
    
    func reloadContent() {
        itemView?.configure(tab: tabBar?.tab(for: self))
    }
    
    func detachView() -> TabBarItemView? {
        let detachedView = itemView
        detachedView?.closeHandler = nil
        itemView = nil
        return detachedView
    }
    
    private func clearViewsIfNeeded() {
        if !requiresView {
            clearViews()
        }
    }
    
    private func clearViews() {
        if let itemView {
            itemView.closeHandler = nil
            tabBar?.enqueueItemView(itemView)
        }
        
        itemView = nil
        removeSnapshotView()
    }
    
    private func removeSnapshotView() {
        snapshotView?.removeFromSuperview()
        snapshotView = nil
    }
    
    // MARK: - State
    
    func setActive(_ isActive: Bool) {
        guard self.isActive != isActive else {
            return
        }
        
        self.isActive = isActive
        UIView._animateUsingDefaultDampedSpring(withDelay: 0, initialSpringVelocity: 0, options: .allowUserInteraction, animations: {
            self.itemView?.setActive(isActive)
        }, completion: nil)
        
        if hasView {
            tabBar?.setNeedsLayout()
        }
    }
    
    func setVisibleInTabBar(_ isVisibleInTabBar: Bool) {
        self.isVisibleInTabBar = isVisibleInTabBar
        clearViewsIfNeeded()
    }
    
    func setRemovedFromTabBar(_ isRemovedFromTabBar: Bool) {
        self.isRemovedFromTabBar = isRemovedFromTabBar
        guard isRemovedFromTabBar else {
            return
        }
        
        clearViews()
        frame = .zero
        isVisibleInTabBar = false
        isLeadingEdgeVisible = false
        isTrailingEdgeVisible = false
        isAfterActiveItem = false
        titleLayoutWidth = 0
        titleOffset = 0
    }
    
    // MARK: - Layout
    
    func setFrame(_ frame: CGRect) {
        self.frame = frame
        itemView?.frame = frame
        snapshotView?.frame = frame
    }
    
    func setEdgesVisible(leading isLeadingEdgeVisible: Bool, trailing isTrailingEdgeVisible: Bool) {
        self.isLeadingEdgeVisible = isLeadingEdgeVisible
        self.isTrailingEdgeVisible = isTrailingEdgeVisible
        itemView?.setVisibleEdge(visibleEdge)
    }
    
    func setShowsSelectedBackground(_ showsSelectedBackground: Bool) {
        self.showsSelectedBackground = showsSelectedBackground
        itemView?.setShowsSelectedBackground(showsSelectedBackground)
    }
    
    func setAfterActiveItem(_ isAfterActiveItem: Bool) {
        guard self.isAfterActiveItem != isAfterActiveItem else {
            return
        }
        
        self.isAfterActiveItem = isAfterActiveItem
        itemView?.setVisibleEdge(visibleEdge)
        updateTitleLayout()
        
        guard activeAnimationCount != 0, let itemView else {
            return
        }
        
        removeSnapshotView()
        let snapshotView = itemView.snapshotView(afterScreenUpdates: false)
        self.snapshotView = snapshotView
        if let snapshotView {
            UIView.performWithoutAnimation {
                snapshotView.frame = itemView.frame
                itemView.superview?.insertSubview(snapshotView, belowSubview: itemView)
            }
        }
    }
    
    func setTitleLayout(width: CGFloat, offset: CGFloat) {
        titleLayoutWidth = width
        titleOffset = offset
        updateTitleLayout()
    }
    
    private func updateTitleLayout() {
        itemView?.setTitleLayout(anchorEdge: titleAnchorEdge, width: titleLayoutWidth, offset: titleOffset)
    }
}
