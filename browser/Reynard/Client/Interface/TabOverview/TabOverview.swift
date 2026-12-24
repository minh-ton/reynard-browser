//
//  TabOverview.swift
//  Reynard
//
//  Created by Minh Ton on 5/3/26.
//

import UIKit

protocol TabOverviewDataSource: TabContextMenuDataSource {
    var isSelectedTabActive: Bool { get }

    func selectTab(at index: Int, mode: TabMode)
    func moveTab(from sourceIndex: Int, to destinationIndex: Int, mode: TabMode)
    func moveTab(withID tabID: UUID, to destinationIndex: Int)
    func captureThumbnail(forTabAt index: Int, mode: TabMode)
}

protocol TabOverviewDelegate: AnyObject {
    func tabOverviewDidRequestClearTabs(_ tabOverview: TabOverview)
    func tabOverviewDidRequestClearTabsOlderThan(
        _ tabOverview: TabOverview, age: TabOverviewClearTabsMenu.Age)
    func tabOverviewDidRequestNewTab(_ tabOverview: TabOverview)
    func tabOverviewDidRequestDone(_ tabOverview: TabOverview)
    func tabOverviewDidRequestDismiss(_ tabOverview: TabOverview, animated: Bool)
}

protocol TabOverviewPresentationContext: AnyObject {
    var containerView: UIView { get }
    var contentView: ContentView { get }
    var browserChrome: BrowserChrome { get }
    var tabBar: TabBar { get }
    var browserLayout: BrowserLayout { get }

    func setSearchFocused(_ focused: Bool, animated: Bool)
    func endEditing()
    func updateLayout(animated: Bool, duration: TimeInterval)
    func prepareTabOverviewPresentation()
    func tabOverviewDidFinishPresentation()
    func tabOverviewDidFinishDismissal()
}

final class TabOverview: UIView {
    enum UX {
        static let bottomToolbarContainerHeight: CGFloat = 144
        static let topToolbarContainerHeight: CGFloat = 76
        static let layoutAnimationDuration: TimeInterval = 0.22
        static let titlePadding = UIEdgeInsets(top: 4, left: 0, bottom: 10, right: 0)
        static let minimumThumbnailScale: CGFloat = 1.5
        static let insertionScale: CGFloat = 30
        static let insertionZOffset: CGFloat = -750
        static let interactiveInsertionZOffset: CGFloat = -150
        static let classicInteractiveInsertionZOffset: CGFloat = -500
        static let swipeSelectionTravel: CGFloat = 1.2
        static let gridCornerRadius: CGFloat = 10
        static let cameraDeceleration: CGFloat = 0.985
        static let releaseDeceleration: CGFloat = 0.99
        static let releaseHeightDeceleration: CGFloat = 0.98
        static let scrollDeceleration: CGFloat = 0.9985
        static let itemDeceleration: CGFloat = 0.988
        static let alternateItemDeceleration: CGFloat = 0.994
        static let presentationItemDeceleration: CGFloat = 0.985
        static let closingDeceleration: CGFloat = 0.991
        static let snapshotAlphaDeceleration: CGFloat = 0.962
        static let topBackdropHeightDeceleration: CGFloat = 0.95
        static let rowAddTabDeceleration: CGFloat = 0.97
        static let liftingAddTabDeceleration: CGFloat = 0.98
        static let gridAddTabDeceleration: CGFloat = 0.97
        static let minimumTranslationSpeed: CGFloat = 10
        static let zScaleFactor: CGFloat = -0.000908711
        static let bounceFactor: CGFloat = 0.99
        static let closeOvershoot: CGFloat = 1.2
        static let closeTravel: CGFloat = 1.3
        static let closeLiftedZOffset: CGFloat = -500
        static let liftedOtherItemZOffset: CGFloat = -150
        static let closingZOffset: CGFloat = 100
        static let alternateZOffset: CGFloat = -1200
        static let dimmingDistance: CGFloat = 200
        static let liftedFadeDistance: CGFloat = 100
        static let fadeDistance: CGFloat = 500
        static let accessibilityFadeDistance: CGFloat = 850
        static let liftingFadeDistance: CGFloat = 150
        static let maximumItemScale: CGFloat = 30
        static let liftedItemZPosition: CGFloat = 999
        static let dropPreviewZPosition: CGFloat = 998
        static let swipeCloseVelocityThreshold: CGFloat = 100
        static let swipeCloseDistanceThreshold: CGFloat = 120
        static let swipeCloseHysteresis: CGFloat = 25
        static let browserToolbarSpringDuration: TimeInterval = 0.25
        static let browserToolbarSpringMass: CGFloat = 3
        static let browserToolbarSpringStiffness: CGFloat = 4000
        static let browserToolbarSpringDamping: CGFloat = 500
        static let toolbarShowSpringResponse: CGFloat = 0.4
        static let toolbarHideSpringResponse: CGFloat = 1
        static let toolbarSpringDampingRatio: CGFloat = 1
        static let toolbarAppearanceAnimationKey = "toolbarAppearance"
        static let steadyStateEpsilon: CGFloat = 0.000001
        static let maximumFrameInterval: CFTimeInterval = 1.0 / 30
        static let closeButtonHitDistance: CGFloat = 22
        static let reduceMotionCrossDissolveDuration: TimeInterval = 0.25
        static let dimmingPulseDuration: TimeInterval = 0.5
        static let privateModeIntroIconSideLength: CGFloat = 80
        static let privateModeIntroMaximumWidth: CGFloat = 360
        static let privateModeIntroHorizontalInset: CGFloat = 48
        static let privateModeIntroItemSpacing: CGFloat = 10
    }

    enum Mode: Int {
        case privateTabs = 0
        case regularTabs = 1

        init(tabMode: TabMode) {
            self = tabMode == .private ? .privateTabs : .regularTabs
        }

        var tabMode: TabMode {
            return self == .privateTabs ? .private : .regular
        }
    }

    enum ToolbarAppearance {
        case hidden
        case pending
        case presented

        var alpha: CGFloat {
            switch self {
            case .hidden:
                return 0.011
            case .pending:
                return 0.8
            case .presented:
                return 1
            }
        }
    }

    enum ToolbarPosition {
        case top
        case bottom
    }

    enum AlternateItemPosition {
        case behind
        case beside
    }

    weak var dataSource: TabOverviewDataSource?
    weak var delegate: TabOverviewDelegate?
    weak var presentationContext: TabOverviewPresentationContext?

    private(set) var toolbarPosition: ToolbarPosition = .bottom
    private(set) var mode: Mode = .regularTabs
    var cameraOffsets: [Mode: CGPoint] = [:]

    var isPresented: Bool {
        return presentationState == .presenting || presentationState == .presented
    }

    var coversBrowserChrome: Bool {
        return isPresented && !isSwipePresenting
    }

    var isTransitionRunning: Bool {
        return presentationState == .presenting || presentationState == .dismissing
            || isPresentingInteractively
    }

    let topToolbar = TabOverviewTopToolbar()
    let bottomToolbar = TabOverviewBottomToolbar()
    let scrollingContainerView = UIView()
    let activeItemContainerView = UIView()
    let backdropView = UIView()
    private let statusBarBlurView: VariableBlurView = {
        let view = VariableBlurView()
        view.direction = .down
        view.dimmingTintColor = nil
        return view
    }()
    lazy var privateModeIntroView = makePrivateModeIntroView()
    let privateModeIntroDepth = TabOverviewInterpolatedValue(
        value: UX.alternateZOffset, decelerationFactor: UX.alternateItemDeceleration)

    let interpolatedLocation = TabOverviewInterpolatedLocation(
        location: .zero, decelerationFactor: UX.cameraDeceleration)
    var presentationState = PresentationState.hidden
    var presentedTabLayout = TabLayout.grid
    var lastUsedTabLayout = TabLayout.grid
    var items: [TabOverviewItem] = []
    var alternateItems: [TabOverviewItem] = []
    var alternateItemPosition = AlternateItemPosition.behind
    var displayedItems: [TabOverviewItem] = []
    var displayedItemsNeedUpdate = false
    var updatingAlternateItemPosition = false
    var activeItem: TabOverviewItem?
    var cachedCurrentItem: TabOverviewItem??
    var itemToActivate: TabOverviewItem?
    var defersItemActivation = false
    var itemActivationTimer: Timer?
    var interactivelyLiftingItem: TabOverviewItem?
    var swipeClosingItem: TabOverviewItem?
    var swipeCloseTranslation: CGFloat = 0
    var deferredClosingItems: [TabOverviewItem] = []
    var synchronizesClosingItems = false
    var reusableItemViews: [TabOverviewItemView] = []
    var suppressesItemAnimation = false
    var shouldBounceToConstrainedLocation = false
    var isScrollDragging = false
    var isPresentingInteractively = false
    var isSwipePresenting = false
    var keepsBrowserChromeUntilDismissal = false
    var isPreparingPresentation = false
    var toolbarAppearance = ToolbarAppearance.hidden
    var isDismissingWithAddTabAnimation = false
    var lastDecelerationWasInterrupted = false
    var isShowingContextMenu = false
    var lastPanTranslation = CGPoint.zero
    var lastLayoutBounds = CGRect.zero
    var lastScrollBounds = CGRect.zero
    var lastContentSize = CGSize.zero
    var displayLink: CADisplayLink?
    var lastUpdateTime: CFTimeInterval = 0
    var interactivePresentationStartingItem: TabOverviewItem?
    var interactivePresentationLastOffset = CGPoint.zero
    var interactivePresentationLastLogScale: CGFloat = 0
    var interactivePresentationZoomLockStartTime: CFTimeInterval = -.greatestFiniteMagnitude
    var interactivePresentationZoomLockOffset = CGPoint.zero
    var hiddenTabIDs = Set<UUID>()
    var placeholderItem: TabOverviewItem?
    var placeholderIndex: Int?
    var dropAnimationCount = 0
    var pendingDragSession: UIDragSession?
    var liftedItems: [UUID: TabOverviewItem] = [:]
    let reorderingAutoscroller = TabOverviewReorderingAutoscroller()

    lazy var scrollPanGestureRecognizer = UIPanGestureRecognizer(
        target: self, action: #selector(handleScrollPan(_:)))
    lazy var closePanGestureRecognizer = UIPanGestureRecognizer(
        target: self, action: #selector(handleClosePan(_:)))
    lazy var tapGestureRecognizer = UITapGestureRecognizer(
        target: self, action: #selector(handleTap(_:)))

    private var appliesNextTabChangesWithoutAnimation = false
    private var topToolbarConstraints: [NSLayoutConstraint] = []
    private var bottomToolbarConstraints: [NSLayoutConstraint] = []
    private var holdsTabChanges = false

    // MARK: - Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)
        interpolatedLocation.minimumTranslationSpeed = UX.minimumTranslationSpeed
        configureAppearance()
        configureHierarchy()
        configureConstraints()
        configureActions()
        configureGestures()
        applyLayout(toolbarPosition: .bottom, animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        window?._unregisterScroll(toTopView: self)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        window?._registerScroll(toTopView: self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        statusBarBlurView.frame = CGRect(
            origin: .zero, size: CGSize(width: bounds.width, height: safeAreaInsets.top))
        scrollingContainerView.frame = bounds
        reorderingAutoscroller.scrollableRect = bounds
        layOutPrivateModeIntro()

        guard !isPreparingPresentation else {
            return
        }

        UIView.performWithoutAnimation {
            withCachedCurrentItem(layOutItems)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        lastDecelerationWasInterrupted = isDecelerating
        if !isCameraSteady && isZoomingIntoGrid {
            let gridLogScale = interpolatedLocation.targetLocation.logScale
            interpolatedLocation.reset(to: interpolatedLocation.location)
            interpolatedLocation.targetLocation = constrainedLocation(
                rescaleLocation(interpolatedLocation.location, centeringAt: gridLogScale))
        } else if lastDecelerationWasInterrupted {
            interpolatedLocation.reset(to: interpolatedLocation.location)
        }
        super.touchesBegan(touches, with: event)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if headerView.frame.contains(point) {
            return super.hitTest(point, with: event)
        }

        if isDecelerating {
            return self
        }

        for item in items {
            guard let itemView = item.itemView, itemView.alpha != 0 else {
                continue
            }

            let closeButton = itemView.closeButton
            let center = closeButton.convert(
                CGPoint(x: closeButton.bounds.midX, y: closeButton.bounds.midY), to: self)
            if abs(center.x - point.x) <= UX.closeButtonHitDistance,
                abs(center.y - point.y) <= UX.closeButtonHitDistance
            {
                return closeButton
            }
        }

        return super.hitTest(point, with: event)
    }

    // MARK: - Configuration

    func configure(
        dataSource: TabOverviewDataSource,
        delegate: TabOverviewDelegate,
        presentationContext: TabOverviewPresentationContext
    ) {
        self.dataSource = dataSource
        self.delegate = delegate
        self.presentationContext = presentationContext
    }

    // MARK: - Updates

    func applyLayout(toolbarPosition: ToolbarPosition, animated: Bool) {
        self.toolbarPosition = toolbarPosition
        let usesBottomToolbar = toolbarPosition == .bottom
        let activeToolbar: UIView = usesBottomToolbar ? bottomToolbar : topToolbar
        let inactiveToolbar: UIView = usesBottomToolbar ? topToolbar : bottomToolbar
        inactiveToolbar.removeFromSuperview()
        if activeToolbar.superview == nil {
            addSubview(activeToolbar)
            NSLayoutConstraint.activate(
                usesBottomToolbar ? bottomToolbarConstraints : topToolbarConstraints)
        }
        updateToolbarState()

        let changes = {
            self.layoutIfNeeded()
        }
        animated
            ? UIView.animate(withDuration: UX.layoutAnimationDuration, animations: changes)
            : changes()
    }

    func setPresented(_ presented: Bool, animated: Bool) {
        guard presented else {
            dismiss(animated: animated)
            return
        }

        syncItems()
        present(animated: animated)
    }

    func setBrowserToolbarsHidden(_ hidden: Bool) {
        guard let context = presentationContext else {
            return
        }

        let alpha: CGFloat = hidden ? 0 : 1
        UIView._animateUsingSpring(
            withDuration: UX.browserToolbarSpringDuration,
            delay: 0,
            options: .allowUserInteraction,
            mass: UX.browserToolbarSpringMass,
            stiffness: UX.browserToolbarSpringStiffness,
            damping: UX.browserToolbarSpringDamping,
            initialVelocity: 0,
            animations: {
                context.browserChrome.setChromeTransition(topAlpha: alpha, bottomAlpha: alpha)
                context.tabBar.setPresentationAlpha(alpha)
            },
            completion: nil
        )
    }

    func setToolbarAppearance(_ appearance: ToolbarAppearance, animated: Bool = true) {
        guard appearance != toolbarAppearance || !animated else {
            return
        }

        toolbarAppearance = appearance
        let response =
            appearance == .presented ? UX.toolbarShowSpringResponse : UX.toolbarHideSpringResponse
        for toolbar in [topToolbar, bottomToolbar] as [UIView] {
            let fromOpacity = toolbar.layer.presentation()?.opacity ?? toolbar.layer.opacity
            toolbar.layer.removeAnimation(forKey: UX.toolbarAppearanceAnimationKey)
            toolbar.alpha = appearance.alpha
            guard animated else {
                continue
            }

            let animation = CASpringAnimation(keyPath: "opacity")
            animation.mass = 1
            animation.stiffness = pow(2 * .pi / response, 2)
            animation.damping = 4 * .pi * UX.toolbarSpringDampingRatio / response
            animation.fromValue = fromOpacity
            animation.toValue = Float(appearance.alpha)
            animation.duration = animation.settlingDuration
            toolbar.layer.add(animation, forKey: UX.toolbarAppearanceAnimationKey)
        }
    }

    func setMode(_ mode: Mode, animated: Bool) {
        let previousMode = self.mode
        self.mode = mode
        topToolbar.setMode(mode)
        bottomToolbar.setMode(mode)
        syncItems()

        let movesCamera = mode != previousMode && isPresented && !isPresentingInteractively
        if movesCamera {
            moveCamera(from: previousMode)
        }

        if !animated {
            resetToSteadyState()
        }
        updateToolbarState()
    }

    private func moveCamera(from previousMode: Mode) {
        let target = interpolatedLocation.targetLocation
        cameraOffsets[previousMode] = target.offset

        let offset = cameraOffsets[mode] ?? .zero
        let delta = CGPoint(x: offset.x - target.offset.x, y: offset.y - target.offset.y)
        interpolatedLocation.shiftTargetLocation(
            TabOverviewLocation(offset: offset, zOffset: target.zOffset, logScale: target.logScale))
        for item in displayedItems {
            guard let itemLocation = item.interpolatedLocation else {
                continue
            }

            let scale = exp(itemLocation.location.logScale - target.logScale)
            itemLocation.moveInstantaneously(by: CGPoint(x: delta.x * scale, y: delta.y * scale))
        }
    }

    func restoreMode(_ mode: Mode) {
        setMode(mode, animated: false)
    }

    func reloadTabs() {
        syncItems()
        for item in items {
            configureItemView(for: item)
        }
        updateToolbarState()
    }

    func applyPendingTabChanges() {
        guard !holdsTabChanges else {
            return
        }

        if appliesNextTabChangesWithoutAnimation {
            appliesNextTabChangesWithoutAnimation = false
            suppressesItemAnimation = true
            reloadTabs()
            suppressesItemAnimation = false
        } else {
            reloadTabs()
        }
    }

    func prepareNextTabChangesWithoutAnimation() {
        appliesNextTabChangesWithoutAnimation = true
    }

    func holdTabChanges() {
        holdsTabChanges = true
    }

    func releaseTabChanges() {
        holdsTabChanges = false
        reloadTabs()
    }

    func refreshTab(withID tabID: UUID) {
        guard let item = (items + alternateItems).first(where: { $0.tabID == tabID }) else {
            return
        }

        configureItemView(for: item)
    }

    func invalidateItemLayout() {
        setNeedsLayout()
    }

    func dismissWithAddTabAnimation() {
        guard presentationState != .hidden, let item = currentItem else {
            return
        }

        isDismissingWithAddTabAnimation = true
        interpolatedLocation.setDecelerationFactor(UX.itemDeceleration)

        let deceleration: CGFloat
        if presentedTabLayout != .grid {
            deceleration = UX.rowAddTabDeceleration
        } else {
            deceleration =
                targetItemLiftsFromGrid ? UX.liftingAddTabDeceleration : UX.gridAddTabDeceleration
        }

        for item in items {
            item.interpolatedLocation?.setDecelerationFactor(deceleration)
            item.topBackdropHeight.decelerationFactor = 0
            item.snapshotAlpha.decelerationFactor = 0
        }
        dismissWithItemAtCurrentDecelerationFactor(item)
    }

    // MARK: - Items

    var currentItem: TabOverviewItem? {
        if let cachedCurrentItem {
            return cachedCurrentItem
        }

        guard let dataSource, dataSource.selectedTabMode == mode.tabMode,
            let selectedTabID = dataSource.selectedTab?.id
        else {
            return nil
        }

        return items.first { $0.tabID == selectedTabID }
    }

    func withCachedCurrentItem(_ body: () -> Void) {
        guard cachedCurrentItem == nil else {
            body()
            return
        }

        cachedCurrentItem = .some(currentItem)
        body()
        cachedCurrentItem = nil
    }

    func syncItems() {
        guard let dataSource else {
            return
        }

        let tabs = (mode == .privateTabs ? dataSource.privateTabs : dataSource.regularTabs).filter {
            !hiddenTabIDs.contains($0.id)
        }
        let alternateTabs = mode == .privateTabs ? dataSource.regularTabs : dataSource.privateTabs
        let position: AlternateItemPosition = mode == .privateTabs ? .beside : .behind
        let existingItems = Dictionary(
            (items + alternateItems + displayedItems).map { ($0.tabID, $0) },
            uniquingKeysWith: { first, _ in first })
        var newItems = tabs.map { existingItems[$0.id] ?? TabOverviewItem(tabID: $0.id) }
        if let placeholderItem, let placeholderIndex {
            newItems.insert(placeholderItem, at: min(placeholderIndex, newItems.count))
        }
        let newAlternateItems = alternateTabs.map {
            existingItems[$0.id] ?? TabOverviewItem(tabID: $0.id)
        }
        setItems(newItems, alternateItems: newAlternateItems, position: position)
    }

    func setItems(
        _ newItems: [TabOverviewItem], alternateItems newAlternateItems: [TabOverviewItem],
        position: AlternateItemPosition
    ) {
        let itemsChanged = !newItems.elementsEqual(items, by: ===)
        let alternatesChanged = !newAlternateItems.elementsEqual(alternateItems, by: ===)
        guard itemsChanged || alternatesChanged || position != alternateItemPosition else {
            return
        }

        updatingAlternateItemPosition = position != alternateItemPosition
        for item in items {
            startClosing(item)
        }

        let previousItems = items
        let previousAlternateItems = alternateItems
        for item in newItems {
            item.isAlternate = false
            if swipeClosingItem !== item {
                item.isClosing = false
            }
            initializeIncomingItemIfNeeded(
                item, in: newItems, previousItems: previousItems, position: nil)
        }
        for item in newAlternateItems {
            item.isAlternate = true
            item.isClosing = false
            initializeIncomingItemIfNeeded(
                item, in: newAlternateItems, previousItems: previousAlternateItems,
                position: position)
        }

        shouldBounceToConstrainedLocation = false
        interpolatedLocation.setDecelerationFactor(UX.itemDeceleration)
        items = newItems
        alternateItems = newAlternateItems
        alternateItemPosition = position
        setNeedsLayout()

        var displayed: [TabOverviewItem] = []
        for item in displayedItems {
            let isKept =
                !item.isPlaceholder
                && (newItems.contains { $0 === item } || newAlternateItems.contains { $0 === item }
                    || item.isClosing)
            if isKept {
                if !displayed.contains(where: { $0 === item }) {
                    displayed.append(item)
                }
            } else {
                removeViews(for: item)
            }
        }
        displayedItems = displayed
        displayedItemsNeedUpdate = true
    }

    private func initializeIncomingItemIfNeeded(
        _ item: TabOverviewItem,
        in items: [TabOverviewItem],
        previousItems: [TabOverviewItem],
        position: AlternateItemPosition?
    ) {
        let deceleration = position == .behind ? UX.alternateItemDeceleration : UX.itemDeceleration
        if let location = item.interpolatedLocation {
            location.setDecelerationFactor(deceleration)
            item.resetDecelerationFactors()
        } else {
            let wasPresent = previousItems.contains { $0 === item }
            let index = (wasPresent ? previousItems : items).firstIndex { $0 === item } ?? 0
            let count = wasPresent ? previousItems.count : items.count
            let style: InsertionStyle
            if wasPresent || item.isPlaceholder {
                style = .none
            } else {
                style = item.dragState == .dropping || presentedTabLayout == .row ? .recede : .grow
            }
            item.isIncoming = !wasPresent

            let location = targetLocation(forItemAt: index, itemCount: count, insertionStyle: style)
            item.interpolatedLocation = TabOverviewInterpolatedLocation(
                location: location, decelerationFactor: deceleration)
            item.configureInitialValues(
                usesRowLayout: presentedTabLayout == .row,
                cornerRadius: cornerRadius(
                    for: location, scale: exp(interpolatedLocation.location.logScale)),
                onePixel: 1 / (window?.screen.scale ?? UIScreen.main.scale)
            )
            item.topBackdropHeight.reset(to: TabOverviewItemView.titleHeight)
        }

        if item.dragState == .dropped {
            item.interpolatedLocation?.reset(to: targetLocation(for: item, in: items))
        }
    }

    func dequeueItemView(for item: TabOverviewItem) -> TabOverviewItemView {
        let itemView = reusableItemViews.popLast() ?? makeItemView()
        itemView.isHidden = false
        configureItemView(itemView, for: item)
        return itemView
    }

    func relinquishItemView(_ itemView: TabOverviewItemView) {
        itemView.isHidden = true
        itemView.updateSnapshot(with: nil)
        reusableItemViews.append(itemView)
    }

    func removeViews(for item: TabOverviewItem) {
        item.isVisibleInTabOverview = false
        if let itemView = item.removeItemView() {
            relinquishItemView(itemView)
        }
    }

    func makeItemView() -> TabOverviewItemView {
        let itemView = TabOverviewItemView()
        itemView.closeButton.addTarget(
            self, action: #selector(closeButtonTapped(_:)), for: .touchUpInside)
        return itemView
    }

    private func configureItemView(for item: TabOverviewItem) {
        guard let itemView = item.itemView else {
            return
        }

        configureItemView(itemView, for: item)
    }

    func configureItemView(_ itemView: TabOverviewItemView, for item: TabOverviewItem) {
        guard let tab = tab(for: item) else {
            return
        }

        itemView.configure(with: tab)
    }

    func tab(for item: TabOverviewItem) -> Tab? {
        guard let dataSource else {
            return nil
        }

        return dataSource.regularTabs.first { $0.id == item.tabID }
            ?? dataSource.privateTabs.first { $0.id == item.tabID }
    }

    private func tabIndex(for item: TabOverviewItem) -> (index: Int, mode: TabMode)? {
        guard let dataSource else {
            return nil
        }

        if let index = dataSource.regularTabs.firstIndex(where: { $0.id == item.tabID }) {
            return (index, .regular)
        }
        if let index = dataSource.privateTabs.firstIndex(where: { $0.id == item.tabID }) {
            return (index, .private)
        }
        return nil
    }

    func hasValidSnapshot(for item: TabOverviewItem) -> Bool {
        return tab(for: item)?.thumbnail != nil
    }

    func selectTab(for item: TabOverviewItem) {
        guard let dataSource, let position = tabIndex(for: item) else {
            return
        }

        let isAlreadyActive = item === currentItem && dataSource.isSelectedTabActive
        guard !isAlreadyActive else {
            return
        }

        dataSource.selectTab(at: position.index, mode: position.mode)
    }

    func closeTab(for item: TabOverviewItem) {
        guard let position = tabIndex(for: item) else {
            return
        }

        dataSource?.closeTab(at: position.index, mode: position.mode)
    }

    // MARK: - Chrome Metrics

    var targetItemLiftsFromGrid: Bool {
        return toolbarPosition == .bottom
    }

    var itemHeaderHeight: CGFloat {
        guard let contentView = presentationContext?.contentView,
            let superview = contentView.superview
        else {
            return safeAreaInsets.top
        }

        let top = CGPoint(
            x: contentView.center.x, y: contentView.center.y - contentView.bounds.height / 2)
        return superview.convert(top, to: self).y
    }

    var headerView: UIView {
        return toolbarPosition == .top ? topToolbar : bottomToolbar
    }

    var headerHeight: CGFloat {
        return max(bottomToolbar.bounds.height - safeAreaInsets.bottom, 0)
    }

    var barInsets: CGFloat {
        return toolbarPosition == .top ? topToolbar.frame.maxY : 0
    }

    var isAccessibilityContentSize: Bool {
        return traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    }

    var displayCornerRadius: CGFloat {
        return window?.screen.value(forKey: "_displayCornerRadius") as? CGFloat ?? 0
    }

    func roundToPixels(_ rect: CGRect) -> CGRect {
        let scale = window?.screen.scale ?? UIScreen.main.scale
        return CGRect(
            x: (rect.minX * scale).rounded() / scale,
            y: (rect.minY * scale).rounded() / scale,
            width: (rect.width * scale).rounded() / scale,
            height: (rect.height * scale).rounded() / scale
        )
    }

    // MARK: - View Setup

    private func configureAppearance() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        backdropView.backgroundColor = .systemGray6
        backdropView.isHidden = true
        backdropView.translatesAutoresizingMaskIntoConstraints = false
        isHidden = true
        scrollingContainerView.clipsToBounds = false
        activeItemContainerView.isUserInteractionEnabled = false
    }

    private func configureHierarchy() {
        addSubview(privateModeIntroView)
        addSubview(scrollingContainerView)
        addSubview(statusBarBlurView)
    }

    private func configureConstraints() {
        topToolbarConstraints = [
            topToolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
            topToolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
            topToolbar.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            topToolbar.heightAnchor.constraint(equalToConstant: UX.topToolbarContainerHeight),
        ]
        bottomToolbarConstraints = [
            bottomToolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomToolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomToolbar.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomToolbar.heightAnchor.constraint(equalToConstant: UX.bottomToolbarContainerHeight),
        ]
    }

    private func makePrivateModeIntroView() -> UIView {
        let container = UIView()
        container.isUserInteractionEnabled = false
        container.layer.anchorPoint = .zero
        let imageView = UIImageView(
            image: UIImage(named: "private.mode.icon")?.withRenderingMode(.alwaysTemplate))
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFit
        imageView.tintColor = .secondaryLabel
        let titleLabel = UILabel()
        titleLabel.text = NSLocalizedString("Private Browsing", comment: "")
        titleLabel.textAlignment = .center
        titleLabel.textColor = .secondaryLabel
        titleLabel.font = .preferredFont(forTextStyle: .title2)
        titleLabel.adjustsFontForContentSizeCategory = true
        let subtitleLabel = UILabel()
        subtitleLabel.text = NSLocalizedString(
            "Reynard won’t remember any of your browsing history or cookies. However, downloads and new bookmarks will be saved.",
            comment: "")
        subtitleLabel.textAlignment = .center
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.numberOfLines = 0
        let stackView = UIStackView(arrangedSubviews: [imageView, titleLabel, subtitleLabel])
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.alignment = .center
        stackView.spacing = UX.privateModeIntroItemSpacing
        container.addSubview(stackView)
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: UX.privateModeIntroIconSideLength),
            imageView.heightAnchor.constraint(equalToConstant: UX.privateModeIntroIconSideLength),
            titleLabel.widthAnchor.constraint(equalTo: stackView.widthAnchor),
            subtitleLabel.widthAnchor.constraint(equalTo: stackView.widthAnchor),
            stackView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            stackView.widthAnchor.constraint(
                lessThanOrEqualTo: container.widthAnchor,
                constant: -UX.privateModeIntroHorizontalInset),
            stackView.widthAnchor.constraint(
                lessThanOrEqualToConstant: UX.privateModeIntroMaximumWidth),
        ])
        return container
    }

    private func configureActions() {
        topToolbar.onTabModeChange = { [weak self] mode in self?.handleTabModeChange(mode) }
        bottomToolbar.onTabModeChange = { [weak self] mode in self?.handleTabModeChange(mode) }
        topToolbar.onClearTabs = { [weak self] in self?.requestClearTabs() }
        bottomToolbar.onClearTabs = { [weak self] in self?.requestClearTabs() }
        topToolbar.onClearTabsOlderThan = { [weak self] age in self?.requestClearTabsOlderThan(age)
        }
        bottomToolbar.onClearTabsOlderThan = { [weak self] age in
            self?.requestClearTabsOlderThan(age)
        }
        topToolbar.onAddTab = { [weak self] in self?.requestNewTab() }
        bottomToolbar.onAddTab = { [weak self] in self?.requestNewTab() }
        topToolbar.onDone = { [weak self] in self?.requestDone() }
        bottomToolbar.onDone = { [weak self] in self?.requestDone() }
    }

    private func configureGestures() {
        if #available(iOS 13.4, *) {
            scrollPanGestureRecognizer.allowedScrollTypesMask = .all
            closePanGestureRecognizer.allowedScrollTypesMask = .all
        }
        closePanGestureRecognizer._setCanPanVertically(false)
        closePanGestureRecognizer._setHysteresis(UX.swipeCloseHysteresis)
        addGestureRecognizer(scrollPanGestureRecognizer)
        addGestureRecognizer(closePanGestureRecognizer)
        addGestureRecognizer(tapGestureRecognizer)
        addInteraction(UIDragInteraction(delegate: self))
        addInteraction(UIDropInteraction(delegate: self))
        addInteraction(UIContextMenuInteraction(delegate: self))
        reorderingAutoscroller.onScroll = { [weak self] delta in self?.handleAutoscroll(by: delta) }
        updatePanGesture()
        updateTabCloseRecognizer()
    }

    // MARK: - Actions

    @objc private func closeButtonTapped(_ sender: UIButton) {
        closeItem(withCloseButton: sender)
    }

    private func requestClearTabs() {
        delegate?.tabOverviewDidRequestClearTabs(self)
    }

    private func requestClearTabsOlderThan(_ age: TabOverviewClearTabsMenu.Age) {
        delegate?.tabOverviewDidRequestClearTabsOlderThan(self, age: age)
    }

    private func handleTabModeChange(_ mode: Mode) {
        setMode(mode, animated: true)
        TabManagementStore.shared.persistLastOverview(mode == .privateTabs ? .private : .regular)
    }

    private func requestNewTab() {
        delegate?.tabOverviewDidRequestNewTab(self)
    }

    private func requestDone() {
        delegate?.tabOverviewDidRequestDone(self)
    }

    private func updateToolbarState() {
        let regularCount = dataSource?.regularTabs.count ?? 0
        let visibleCount = mode == .privateTabs ? dataSource?.privateTabs.count ?? 0 : regularCount
        topToolbar.apply(
            tabCount: regularCount, visibleTabCount: visibleCount, hasVisibleTab: visibleCount > 0)
        bottomToolbar.apply(
            tabCount: regularCount, visibleTabCount: visibleCount, hasVisibleTab: visibleCount > 0)
    }
}
