//
//  TabBar.swift
//  Reynard
//
//  Created by Minh Ton on 5/3/26.
//

import UIKit

protocol TabBarDataSource: TabContextMenuDataSource, TabBarDropSessionTracking {
    func selectTab(at index: Int, mode: TabMode)
    func closeTab(at index: Int, mode: TabMode)
    func moveTab(from sourceIndex: Int, to destinationIndex: Int, mode: TabMode)
    func moveTab(withID tabID: UUID, to destinationIndex: Int)
}

final class TabBar: UIView {
    private enum UX {
        static let tabBarHeight: CGFloat = 36
        static let tabBarBottomPadding: CGFloat = 2
        static let padMinimumTabWidth: CGFloat = 132
        static let phoneMinimumTabWidth: CGFloat = 119
        static let stackingFactor: CGFloat = 64
        static let titleStackingFactor: CGFloat = 52
        static let stackingDistance: CGFloat = 128
        static let scrollMargin: CGFloat = 128
        static let autoScrollTouchInset: CGFloat = 128
        static let compressedTabWidthRatio: CGFloat = 0.8
        static let compressedTabScrollAmount: CGFloat = 0.25
        static let activeItemRevealInset: CGFloat = 12
        static let reorderDragTopExtension: CGFloat = 44
        static let dragAutoScrollMaximumSpeed: CGFloat = 1000
        static let liftedItemAlpha: CGFloat = 0.5
    }
    
    enum Visibility: Equatable {
        case hidden
        case layoutReserved
        case visible
    }
    
    weak var dataSource: TabBarDataSource?
    weak var hoverPreview: TabBarHoverPreview?
    
    private(set) var visibility: Visibility = .hidden
    private(set) var isDraggingItem = false
    private var collapseAlpha: CGFloat = 1
    private var presentationAlpha: CGFloat = 1
    
    private(set) var items: [TabBarItem] = []
    private var cachedItems: [UUID: TabBarItem] = [:]
    private var reusableItemViews: [TabBarItemView] = []
    private var selectedTabID: UUID?
    private var selectedTabMode: TabMode?
    
    var hiddenTabIDs = Set<UUID>()
    var placeholderItem: TabBarItem?
    var placeholderIndex: Int?
    var liftedItems: [UUID: TabBarItem] = [:]
    var pendingDragSession: UIDragSession?
    var dropAnimationCount = 0
    private weak var reorderTouch: UITouch?
    private var dragAutoScrollLink: CADisplayLink?
    private var dragAutoScrollPoint: CGPoint?
    
    var standardHeight: CGFloat {
        return UX.tabBarHeight + UX.tabBarBottomPadding
    }
    
    let contentView = UIView()
    private let scrollView = UIScrollView()
    private let leadingContainer = UIView()
    private let trailingContainer = UIView()
    private let leadingContainerMask = TabBarContainerMask()
    private let trailingContainerMask = TabBarContainerMask()
    private lazy var tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
    private lazy var reorderRecognizer = UIPanGestureRecognizer(target: self, action: #selector(handleReorder(_:)))
    private lazy var hoverRecognizer = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
    lazy var hoverPreviewController = TabBarHoverPreviewController(hoverRecognizer: hoverRecognizer)
    private lazy var dragInteraction = UIDragInteraction(delegate: self)
    private lazy var presentation = TabBarPresentation(tabBar: self)
    
    private var heightConstraint: NSLayoutConstraint!
    private var contentTopConstraint: NSLayoutConstraint!
    
    // MARK: - Lifecycle
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureAppearance()
        configureHierarchy()
        configureConstraints()
        configureGestures()
        configureInteractions()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        
        // Setting even an unchanged frame clamps the scroll view's offset, which would cancel its bounce.
        if scrollView.frame != contentView.bounds {
            scrollView.frame = contentView.bounds
        }
        
        layOutItems(at: IndexSet(integersIn: items.indices), of: items)
    }
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if event?.isDragEvent == true, dragHitBounds.contains(point) {
            return scrollView
        }
        
        let hitView = super.hitTest(point, with: event)
        let isCollapsed = contentView.transform.ty < 0
        return hitView === self && isCollapsed ? nil : hitView
    }
    
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        let isReorder = gestureRecognizer === reorderRecognizer
        let isUpwardPan = reorderRecognizer.translation(in: self).y < 0
        if isReorder, isUpwardPan {
            return false
        }
        
        return item(at: gestureRecognizer.location(in: contentView)) != nil
    }
    
    // MARK: - Visibility
    
    func setVisibility(_ visibility: Visibility, animated: Bool) {
        presentation.setVisibility(visibility, animated: animated)
    }
    
    func applyVisibility(_ visibility: Visibility) {
        self.visibility = visibility
        let isHidden = visibility == .hidden
        heightConstraint.constant = isHidden ? 0 : standardHeight
        contentTopConstraint.constant = isHidden ? -UX.tabBarHeight : 0
        contentView.alpha = isHidden ? 0 : 1
    }
    
    func setCollapseOffset(_ offset: CGFloat, alpha collapseAlpha: CGFloat) {
        self.collapseAlpha = collapseAlpha
        alpha = collapseAlpha * presentationAlpha
        contentView.transform = CGAffineTransform(translationX: 0, y: -offset)
    }
    
    func setPresentationAlpha(_ alpha: CGFloat) {
        presentationAlpha = alpha
        self.alpha = collapseAlpha * presentationAlpha
    }
    
    // MARK: - Updates
    
    func reloadTabs(animated: Bool) {
        let previousSelectedTabID = selectedTabID
        let previousSelectedTabMode = selectedTabMode
        selectedTabID = dataSource?.selectedTab?.id
        selectedTabMode = dataSource?.selectedTabMode
        let newItems = currentItems()
        let activeItem = newItems.first(where: \.isActive)
        let selectionChanged = selectedTabID != previousSelectedTabID
        if selectionChanged {
            hoverPreviewController.dismiss()
        }
        
        guard selectedTabMode == previousSelectedTabMode else {
            updateItems(newItems, animated: false, keeping: activeItem)
            return
        }
        
        let insertedItem = newItems.first { item in
            return !item.isPlaceholder && !items.contains { $0 === item }
        }
        let keptItem = insertedItem ?? (selectionChanged ? activeItem : nil)
        if animated {
            fadeOutItems(removedBy: newItems)
        }
        
        updateItems(newItems, animated: animated, keeping: keptItem)
    }
    
    func reloadTab(at index: Int) {
        guard let tab = dataSource?.activeTabs[safe: index] else {
            return
        }
        
        cachedItems[tab.id]?.reloadContent()
        setNeedsLayout()
    }
    
    func updateItems(_ newItems: [TabBarItem], animated: Bool, keeping keptItem: TabBarItem?) {
        layoutIfNeeded()
        isDraggingItem = newItems.contains { $0.dragState != .none }
        setItems(newItems)
        scroll(to: keptItem, animated: animated)
    }
    
    func currentItems() -> [TabBarItem] {
        let tabs = dataSource?.activeTabs ?? []
        let tabIDs = Set(tabs.map(\.id))
        cachedItems = cachedItems.filter { tabIDs.contains($0.key) }
        
        var newItems: [TabBarItem] = []
        for tab in tabs where !hiddenTabIDs.contains(tab.id) {
            let item = cachedItems[tab.id] ?? TabBarItem(tabID: tab.id)
            cachedItems[tab.id] = item
            item.setActive(tab.id == selectedTabID)
            newItems.append(item)
        }
        
        if let placeholderItem, let placeholderIndex {
            newItems.insert(placeholderItem, at: min(placeholderIndex, newItems.count))
        }
        
        return newItems
    }
    
    private func setItems(_ newItems: [TabBarItem]) {
        let oldItems = items
        let isOldItem = { (item: TabBarItem) in
            return oldItems.contains { $0 === item }
        }
        let isUnchanged = newItems.count == oldItems.count && !zip(newItems, oldItems).contains { $0 !== $1 }
        guard !isUnchanged else {
            return
        }
        
        for item in newItems {
            item.setRemovedFromTabBar(false)
        }
        
        for item in oldItems where !newItems.contains(where: { $0 === item }) {
            item.setRemovedFromTabBar(true)
            item.tabBar = nil
        }
        
        let lastOldIndex = newItems.lastIndex(where: isOldItem) ?? Int.max
        let trailingNewIndexes = IndexSet(newItems.indices.filter { index in
            return !isOldItem(newItems[index]) && effectiveIndex(for: index, of: newItems) > lastOldIndex
        })
        layOutItems(at: trailingNewIndexes, of: newItems)
        items = newItems
        
        let remainingNewIndexes = IndexSet(newItems.indices.filter { index in
            return !isOldItem(newItems[index]) && index <= lastOldIndex
        })
        layOutItems(at: remainingNewIndexes, of: newItems)
        setNeedsLayout()
    }
    
    private func fadeOutItems(removedBy newItems: [TabBarItem]) {
        layoutIfNeeded()
        for item in items where !newItems.contains(where: { $0 === item }) {
            guard let itemView = item.detachView() else {
                continue
            }
            
            itemView.setVisibleEdge(.none)
            itemView.superview?.sendSubviewToBack(itemView)
            UIView._animateUsingDefaultDampedSpring(withDelay: 0, initialSpringVelocity: 0, options: .allowUserInteraction, animations: {
                itemView.alpha = 0
            }, completion: { _ in
                self.enqueueItemView(itemView)
            })
        }
    }
    
    // MARK: - Item Views
    
    func tab(for item: TabBarItem) -> Tab? {
        guard !item.isPlaceholder else {
            return nil
        }
        
        return dataSource?.activeTabs.first { $0.id == item.tabID }
    }
    
    func sharedPrefixLength(withTitle title: String) -> Int {
        var maximumLength = 0
        for item in items {
            guard let itemTitle = tab(for: item).map({ TabBarItemView.title(for: $0) }),
                  !(title as NSString).isEqual(to: itemTitle) else {
                continue
            }
            
            let commonPrefix = (title as NSString).commonPrefix(with: itemTitle, options: .caseInsensitive)
            maximumLength = max(maximumLength, (commonPrefix as NSString).length)
        }
        
        return maximumLength
    }
    
    func dequeueItemView() -> TabBarItemView {
        guard let itemView = reusableItemViews.popLast() else {
            return TabBarItemView()
        }
        
        itemView.isHidden = false
        return itemView
    }
    
    func enqueueItemView(_ itemView: TabBarItemView) {
        itemView.isHidden = true
        reusableItemViews.append(itemView)
    }
    
    // MARK: - Layout
    
    private var minimumTabWidth: CGFloat {
        return traitCollection.userInterfaceIdiom == .pad ? UX.padMinimumTabWidth : UX.phoneMinimumTabWidth
    }
    
    var itemWidth: CGFloat {
        let divisor = items.count >= 2 ? CGFloat(items.count) : 1
        return max(minimumTabWidth, contentView.bounds.width / divisor)
    }
    
    private var scrollableWidth: CGFloat {
        return itemWidth * CGFloat(items.count)
    }
    
    private var isScrollable: Bool {
        return scrollableWidth > contentView.bounds.width
    }
    
    private func layOutItems(at indexes: IndexSet, of layoutItems: [TabBarItem]) {
        var isBeforeActiveItem = true
        for (index, item) in layoutItems.enumerated() {
            item.tabBar = self
            
            if indexes.contains(index) {
                let effectiveIndex = effectiveIndex(for: index, of: layoutItems)
                let isFirstLayout = item.frame == .zero
                let isNewItem = isFirstLayout && item.isInactiveTab
                let itemFrame: CGRect
                if item.isActive && !isFirstLayout {
                    itemFrame = activeFrame(forItemAt: effectiveIndex)
                } else if isNewItem && effectiveIndex < items.count {
                    itemFrame = initialFrame(forItemAt: effectiveIndex)
                } else {
                    itemFrame = frame(forItemAt: effectiveIndex)
                }
                
                let stackedTitlePosition = horizontalPosition(at: effectiveIndex, stackingFactor: UX.titleStackingFactor)
                let titleStackingOffset = abs(stackedTitlePosition - horizontalPosition(at: effectiveIndex))
                let titleOffset = isScrollable && !item.isActive ? titleStackingOffset : 0
                layOutItem(
                    item,
                    at: index,
                    in: itemFrame,
                    itemCount: layoutItems.count,
                    titleOffset: titleOffset,
                    isBeforeActiveItem: isBeforeActiveItem
                )
            }
            
            isBeforeActiveItem = isBeforeActiveItem && !item.isActive
        }
        
        layOutContainers()
        scrollView.contentSize = CGSize(width: scrollableWidth, height: contentView.bounds.height)
        reorderRecognizer._setCanPanHorizontally(!isScrollable)
    }
    
    private func layOutItem(
        _ item: TabBarItem,
        at index: Int,
        in frame: CGRect,
        itemCount: Int,
        titleOffset: CGFloat,
        isBeforeActiveItem: Bool
    ) {
        let intersectsBounds = contentView.bounds.intersects(frame)
        let isLeadingSide = item.isActive || (intersectsBounds && isBeforeActiveItem)
        let isVisible = intersectsBounds || isLeadingSide
        item.setVisibleInTabBar(isVisible)
        item.setAfterActiveItem(intersectsBounds && !isLeadingSide)
        
        if let itemView = item.view {
            itemView.alpha = item.dragState == .lifted ? UX.liftedItemAlpha : 1
            if item.isActive {
                contentView.addSubview(itemView)
            } else if isVisible {
                let container = isLeadingSide ? leadingContainer : trailingContainer
                container.addSubview(itemView)
            }
        }
        
        let showsEdges = item.isInactiveTab
        item.setEdgesVisible(leading: showsEdges && index != 0, trailing: showsEdges && index != itemCount - 1)
        item.setShowsSelectedBackground(itemCount > 1)
        item.setTitleLayout(width: max(frame.width, minimumTabWidth), offset: titleOffset)
        item.setFrame(frame)
    }
    
    private func layOutContainers() {
        let bounds = contentView.bounds
        let pillFrame = items.first(where: \.isActive)?.view?.frame.inset(by: TabBarItemView.contentInsets)
        let splitX = min(max(pillFrame?.midX ?? bounds.maxX, bounds.minX), bounds.maxX)
        
        leadingContainer.frame = CGRect(x: bounds.minX, y: bounds.minY, width: splitX - bounds.minX, height: bounds.height)
        leadingContainer.bounds.origin = leadingContainer.frame.origin
        leadingContainerMask.update(containerBounds: leadingContainer.bounds, excludedPillFrame: pillFrame)
        
        trailingContainer.frame = CGRect(x: splitX, y: bounds.minY, width: bounds.maxX - splitX, height: bounds.height)
        trailingContainer.bounds.origin = trailingContainer.frame.origin
        trailingContainerMask.update(containerBounds: trailingContainer.bounds, excludedPillFrame: pillFrame)
    }
    
    private func horizontalPosition(at index: Int, stackingFactor: CGFloat = UX.stackingFactor) -> CGFloat {
        let position = itemWidth * CGFloat(index)
        guard isScrollable else {
            return roundToPixels(position)
        }
        
        let offset = scrollView.contentOffset.x
        let trailingPosition = position - stackingOffset(
            distance: scrollableWidth - position,
            offset: scrollableWidth - contentView.bounds.width - offset,
            factor: stackingFactor
        )
        let stackedPosition = trailingPosition + stackingOffset(distance: position, offset: offset, factor: stackingFactor) - offset
        return roundToPixels(stackedPosition)
    }
    
    private func stackingOffset(distance: CGFloat, offset: CGFloat, factor: CGFloat) -> CGFloat {
        guard distance > 0 else {
            return max(offset, 0)
        }
        
        let stacked = { (value: CGFloat) -> CGFloat in
            return value > 0 ? value - factor * log(value / factor + 1) : 0
        }
        return stacked(offset + UX.stackingDistance - distance) - stacked(min(offset, 0) + UX.stackingDistance - distance)
    }
    
    private func frame(forItemAt index: Int) -> CGRect {
        let minX = horizontalPosition(at: index)
        let maxX = horizontalPosition(at: index + 1)
        return CGRect(x: minX, y: 0, width: maxX - minX, height: contentView.bounds.height)
    }
    
    private func activeFrame(forItemAt index: Int) -> CGRect {
        let bounds = contentView.bounds
        let offset = isScrollable ? scrollView.contentOffset.x : 0
        let leadingInset = index > 0 ? UX.activeItemRevealInset : 0
        let trailingInset = index < items.count - 1 ? UX.activeItemRevealInset : 0
        let x = roundToPixels(itemWidth * CGFloat(index) - offset)
        let pinnedX = min(max(x, bounds.minX + leadingInset), bounds.maxX - trailingInset - itemWidth)
        return CGRect(x: roundToPixels(pinnedX), y: 0, width: roundToPixels(itemWidth), height: bounds.height)
    }
    
    private func initialFrame(forItemAt index: Int) -> CGRect {
        let remainingCount = items.count - 1
        let width = max(minimumTabWidth, contentView.bounds.width / CGFloat(max(remainingCount, 1)))
        let fitsWithoutScrolling = width * CGFloat(remainingCount) <= contentView.bounds.width
        let x = fitsWithoutScrolling
        ? roundToPixels(width * CGFloat(index))
        : horizontalPosition(at: index)
        return CGRect(x: x, y: 0, width: 0, height: contentView.bounds.height)
    }
    
    private func effectiveIndex(for index: Int, of layoutItems: [TabBarItem]) -> Int {
        for step in 0...index {
            let candidate = layoutItems[index - step]
            if let itemIndex = items.firstIndex(where: { $0 === candidate }) {
                return itemIndex + step
            }
        }
        
        return index
    }
    
    func roundToPixels(_ value: CGFloat) -> CGFloat {
        let scale = max(traitCollection.displayScale, 1)
        return (value * scale).rounded() / scale
    }
    
    // MARK: - Scrolling
    
    func scrollToActiveItem() {
        scroll(to: items.first(where: \.isActive), animated: false)
    }
    
    private func scroll(to item: TabBarItem?, animated: Bool) {
        scrollToItemIfNeeded(item)
        guard animated else {
            layoutIfNeeded()
            return
        }
        
        let animatingItems = items.filter(\.isVisibleInTabBar)
        for item in animatingItems {
            item.activeAnimationCount += 1
        }
        
        UIView._animateUsingDefaultDampedSpring(withDelay: 0, initialSpringVelocity: 0, options: .allowUserInteraction, animations: {
            self.layoutIfNeeded()
        }, completion: { _ in
            for item in animatingItems {
                item.activeAnimationCount -= 1
            }
        })
    }
    
    private func scrollToItemIfNeeded(_ item: TabBarItem?) {
        guard isScrollable, let item, let index = items.firstIndex(where: { $0 === item }) else {
            return
        }
        
        let width = contentView.bounds.width
        let position = roundToPixels(itemWidth * CGFloat(index))
        let offset = scrollView.contentOffset
        let revealingOffset = max(min(offset.x, position - UX.scrollMargin), position + itemWidth - width + UX.scrollMargin)
        let targetOffset = max(min(revealingOffset, scrollableWidth - width), 0)
        scrollView.contentOffset = CGPoint(x: targetOffset, y: offset.y)
    }
    
    private func scroll(toward item: TabBarItem, byFractionOfWidth fraction: CGFloat) {
        guard let index = items.firstIndex(where: { $0 === item }) else {
            return
        }
        
        let width = contentView.bounds.width
        let offset = scrollView.contentOffset
        let itemCenter = roundToPixels((CGFloat(index) + 0.5) * itemWidth)
        let isBeforeCenter = itemCenter <= width * 0.5 + offset.x
        let distance = isBeforeCenter ? -width * fraction : width * fraction
        let targetOffset = max(min(offset.x + distance, scrollableWidth - width), 0)
        layoutIfNeeded()
        scrollView.contentOffset = CGPoint(x: targetOffset, y: offset.y)
        
        hoverRecognizer.isEnabled = false
        UIView._animateUsingDefaultDampedSpring(withDelay: 0, initialSpringVelocity: 0, options: .allowUserInteraction, animations: {
            self.layoutIfNeeded()
        }, completion: { _ in
            self.hoverRecognizer.isEnabled = true
        })
    }
    
    // MARK: - Dragging
    
    private var dragHitBounds: CGRect {
        guard isReorderingTabs else {
            return bounds
        }
        
        var dragHitBounds = bounds
        dragHitBounds.origin.y -= UX.reorderDragTopExtension
        dragHitBounds.size.height += UX.reorderDragTopExtension
        return dragHitBounds
    }
    
    func updateDragAutoScroll(at point: CGPoint) {
        dragAutoScrollPoint = point
        guard isScrollable, dragAutoScrollSpeed(at: point) != 0 else {
            stopDragAutoScroll()
            return
        }
        
        guard dragAutoScrollLink == nil else {
            return
        }
        
        let displayLink = CADisplayLink(target: self, selector: #selector(handleDragAutoScroll(_:)))
        displayLink.add(to: .main, forMode: .common)
        dragAutoScrollLink = displayLink
    }
    
    func stopDragAutoScroll() {
        dragAutoScrollLink?.invalidate()
        dragAutoScrollLink = nil
        dragAutoScrollPoint = nil
    }
    
    private func dragAutoScrollSpeed(at point: CGPoint) -> CGFloat {
        let bounds = contentView.bounds
        let zoneWidth = UX.autoScrollTouchInset
        let leadingDepth = zoneWidth - (point.x - bounds.minX)
        let trailingDepth = zoneWidth - (bounds.maxX - point.x)
        if leadingDepth > 0 {
            return -UX.dragAutoScrollMaximumSpeed * pow(min(leadingDepth / zoneWidth, 1), 2)
        }
        
        if trailingDepth > 0 {
            return UX.dragAutoScrollMaximumSpeed * pow(min(trailingDepth / zoneWidth, 1), 2)
        }
        
        return 0
    }
    
    @objc private func handleDragAutoScroll(_ displayLink: CADisplayLink) {
        guard let point = dragAutoScrollPoint else {
            stopDragAutoScroll()
            return
        }
        
        let frameDuration = CGFloat(displayLink.targetTimestamp - displayLink.timestamp)
        let maximumOffset = max(scrollableWidth - contentView.bounds.width, 0)
        let offset = scrollView.contentOffset
        let targetOffset = min(max(offset.x + dragAutoScrollSpeed(at: point) * frameDuration, 0), maximumOffset)
        guard targetOffset != offset.x else {
            return
        }
        
        scrollView.contentOffset = CGPoint(x: targetOffset, y: offset.y)
        layoutIfNeeded()
        movePlaceholderIfNeeded(to: point)
    }
    
    // MARK: - Actions
    
    func item(at point: CGPoint) -> TabBarItem? {
        let hitItems = items.filter { item in
            return item.hasView && item.frame.minX <= point.x && point.x < item.frame.maxX
        }
        return hitItems.first(where: \.isActive) ?? hitItems.first
    }
    
    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard let item = item(at: recognizer.location(in: contentView)) else {
            return
        }
        
        if isScrollable, item.frame.width < itemWidth * UX.compressedTabWidthRatio {
            scroll(toward: item, byFractionOfWidth: UX.compressedTabScrollAmount)
        } else {
            activateItem(item)
        }
    }
    
    @objc private func handleReorder(_ recognizer: UIPanGestureRecognizer) {
        let isTracking = recognizer.state == .began || recognizer.state == .changed
        guard isTracking, recognizer.translation(in: self) != .zero else {
            return
        }
        
        if let reorderTouch {
            dragInteraction._immediatelyBeginDrag(with: reorderTouch, completion: nil)
        }
        
        recognizer.isEnabled = false
        recognizer.isEnabled = true
    }
    
    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        let isHovering = recognizer.state == .began || recognizer.state == .changed
        let hoveredItem = isHovering ? item(at: recognizer.location(in: contentView)) : nil
        hoverPreviewController.update(with: hoveredItem)
    }
    
    func activateItem(_ item: TabBarItem?) {
        guard let item, item.isInactiveTab,
              let dataSource,
              let index = dataSource.activeTabs.firstIndex(where: { $0.id == item.tabID }) else {
            return
        }
        
        dataSource.selectTab(at: index, mode: dataSource.selectedTabMode)
    }
    
    func itemDidPressCloseButton(_ item: TabBarItem) {
        hoverPreviewController.dismiss()
        
        guard let dataSource,
              let index = dataSource.activeTabs.firstIndex(where: { $0.id == item.tabID }) else {
            return
        }
        
        dataSource.closeTab(at: index, mode: dataSource.selectedTabMode)
    }
    
    // MARK: - View Setup
    
    private func configureAppearance() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        clipsToBounds = true
        isHidden = true
        isMultipleTouchEnabled = false
        isExclusiveTouch = true
    }
    
    private func configureHierarchy() {
        leadingContainer.clipsToBounds = true
        trailingContainer.clipsToBounds = true
        leadingContainer.mask = leadingContainerMask
        trailingContainer.mask = trailingContainerMask
        scrollView.delegate = self
        scrollView.isUserInteractionEnabled = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.setTracksImmediatelyWhileDecelerating(false)
        scrollView._setAutoScrollTouch(UIEdgeInsets(top: 0, left: -UX.autoScrollTouchInset, bottom: 0, right: -UX.autoScrollTouchInset))
        
        contentView.alpha = 0
        addSubview(contentView)
        contentView.addSubview(leadingContainer)
        contentView.addSubview(trailingContainer)
        contentView.addSubview(scrollView)
    }
    
    private func configureConstraints() {
        contentView.translatesAutoresizingMaskIntoConstraints = false
        heightConstraint = heightAnchor.constraint(equalToConstant: 0)
        contentTopConstraint = contentView.topAnchor.constraint(equalTo: topAnchor, constant: -UX.tabBarHeight)
        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentTopConstraint,
            contentView.heightAnchor.constraint(equalToConstant: UX.tabBarHeight),
            heightConstraint,
        ])
    }
    
    private func configureGestures() {
        scrollView.panGestureRecognizer._setCanPanVertically(false)
        addGestureRecognizer(scrollView.panGestureRecognizer)
        addGestureRecognizer(tapRecognizer)
        reorderRecognizer.delegate = self
        addGestureRecognizer(reorderRecognizer)
        addGestureRecognizer(hoverRecognizer)
        hoverPreviewController.delegate = self
    }
    
    private func configureInteractions() {
        dragInteraction.isEnabled = true
        addInteraction(dragInteraction)
        addInteraction(UIDropInteraction(delegate: self))
        addInteraction(UIContextMenuInteraction(delegate: self))
        
        let springLoadingBehavior = TabBarSpringLoadingBehavior()
        addInteraction(UISpringLoadedInteraction(
            interactionBehavior: springLoadingBehavior,
            interactionEffect: springLoadingBehavior,
            activationHandler: { [weak self] _, context in
                guard let self else {
                    return
                }
                
                self.activateItem(self.item(at: context.location(in: self.contentView)))
            }
        ))
    }
}

extension TabBar: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        setNeedsLayout()
    }
    
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        hoverRecognizer.isEnabled = false
        hoverPreviewController.cancel(withGracePeriod: false)
    }
    
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            hoverRecognizer.isEnabled = true
        }
    }
    
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        hoverRecognizer.isEnabled = true
    }
}

extension TabBar: TabBarHoverPreviewControllerDelegate {
    func hoverPreviewController(_ controller: TabBarHoverPreviewController, showPreviewFor item: TabBarItem) {
        guard let hoverPreview, let itemView = item.view, let tab = tab(for: item) else {
            return
        }
        
        hoverPreview.setSnapshotImage(item.isActive ? nil : tab.thumbnail)
        hoverPreview.setTitle(TabBarItemView.title(for: tab), secondaryTitle: tab.displayedHost)
        hoverPreview.show(for: itemView)
    }
    
    func hoverPreviewControllerDismissPreview(_ controller: TabBarHoverPreviewController) {
        hoverPreview?.dismiss()
    }
}

extension TabBar: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard item(at: touch.location(in: contentView)) != nil else {
            return false
        }
        
        reorderTouch = touch
        return true
    }
}
