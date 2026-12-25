//
//  ToolbarController.swift
//  Reynard
//
//  Created by Minh Ton on 4/8/26.
//

import GeckoView
import UIKit

final class ToolbarController: NSObject, UIGestureRecognizerDelegate {
    enum LockReason: Hashable {
        case addressBarTransition
        case addressBarEditing
        case navigationGesture
        case homepageOverlay
        case searchOverlay
        case tabOverview
        case viewPresentation
        case addonPopover
    }
    
    private enum UX {
        static let transitionDuration: CGFloat = 0.33
        static let buttonFadeDuration: CGFloat = 0.33
        static let expandingButtonFadeStart: CGFloat = 0.67
        static let contentMinimizationFraction: CGFloat = 0.3
        static let toggleInsetResponse: CGFloat = 0.28
        static let snapBackInsetResponse: CGFloat = 0.34
        static let insetTargetTolerance: CGFloat = 0.1
        static let unlimitedMinimumTopBarHeight: CGFloat = -9999
        static let scrollDecelerationRate: CGFloat = 0.998
        static let snappingScrollDecelerationRate: CGFloat = 0.99
        static let decelerationVelocityOffset: CGFloat = 0.01
        static let scrollVelocityScale: CGFloat = 0.001
        static let releaseVelocityWeight: CGFloat = 0.25
        static let minimumReleaseSpeed: CGFloat = 0.25
        static let restoreBottomToolbarDuration: TimeInterval = 0.2
        static let squishedProgressTolerance: CGFloat = 0.01
    }
    
    private struct MinimizationPresentation {
        let offset: CGFloat
        let appearance: BrowserChrome.MinimizationAppearance
    }
    
    private struct MinimizationTransition {
        enum Timing {
            case keyframes(isMinimizing: Bool)
            case defaultSpring
        }
        
        let timing: Timing
        let startTime: CFTimeInterval
        let from: MinimizationPresentation
        let to: MinimizationPresentation
        var animatesAlpha = true
    }
    
    private struct InsetSpring {
        let startTime: CFTimeInterval
        let target: CGFloat
        let displacement: CGFloat
        let velocity: CGFloat
        let response: CGFloat
    }
    
    private unowned let browserChrome: BrowserChrome
    private unowned let tabBar: TabBar
    private unowned let contentView: ContentView
    private unowned let rootView: UIView
    
    private var chromeMode: BrowserChromeMode = .phone
    private var usesCompactFloatingToolbar = false
    private var maxToolbarOffset: CGFloat = 0
    private var maxTopToolbarOffset: CGFloat = 0
    private var geckoContentTopInset: CGFloat = 0
    private var geckoContentBottomInset: CGFloat = 0
    private var dynamicToolbarMaxHeight: CGFloat = 0
    private var webContentBottomOffset: CGFloat = 0
    private var expandedBottomChromeHeight: CGFloat = 0
    private var expandedTopChromeHeight: CGFloat = 0
    private var barOffset: CGFloat = 0
    private var isBottomToolbarCollapsed = false
    private var isCollapsedUntilReset = false {
        didSet {
            if isCollapsedUntilReset != oldValue {
                applyToolbarLimits(anchor: usesMinimizer ? .topWhenAtTop : .none)
            }
        }
    }
    private var lockReasons = Set<LockReason>()
    var isPerformingSizeTransition = false
    private var isKeyboardVisible = false
    private var expandsOnKeyboardHide = false
    private var isExpandingAnchoredToBottom = false
    
    private var scrollMetrics = WebContentView.ScrollMetrics(
        position: 0,
        contentHeight: 0,
        viewportHeight: 0,
        velocity: 0,
        hasSnapPositions: false,
        isSmoothScrolling: false
    )
    private var dragVelocity = CGPoint.zero
    private var previousDragVelocity = CGPoint.zero
    private var isDraggingInnerScroller = false
    
    private let minimizer = ToolbarMinimizer()
    private var isMinimized = false
    private var trackedDistance: CGFloat = 0
    // Each transition adds its remaining offset on top of the model, so a new transition or
    // tracking never interrupts the ones still running. Only the newest one animates alphas.
    private var minimizationTransitions: [MinimizationTransition] = []
    private var insetOffset: CGFloat = 0
    private var insetSpring: InsetSpring?
    private var displayLink: CADisplayLink?
    
    private let animator = ToolbarAnimator()
    private var animatorState: ToolbarAnimator.State = .expanded
    private var animatorStateBeforeNavigationGesture: ToolbarAnimator.State = .expanded
    
    private lazy var panGestureRecognizer: UIPanGestureRecognizer = {
        let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        recognizer.delegate = self
        recognizer.cancelsTouchesInView = false
        if #available(iOS 13.4, *) {
            recognizer.allowedScrollTypesMask = .all
        }
        return recognizer
    }()
    
    private lazy var bottomAreaTapGestureRecognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(
            target: self, action: #selector(handleBottomAreaTap(_:)))
        recognizer.delegate = self
        return recognizer
    }()
    
    private lazy var topBarPanGestureRecognizer: UIPanGestureRecognizer = {
        let recognizer = UIPanGestureRecognizer(
            target: self, action: #selector(handleTopBarPan(_:)))
        recognizer.delegate = self
        typealias SetCanPanHorizontally = @convention(c) (AnyObject, Selector, Bool) -> Void
        let selector = NSSelectorFromString("_setCanPanHorizontally:")
        if recognizer.responds(to: selector) {
            unsafeBitCast(recognizer.method(for: selector), to: SetCanPanHorizontally.self)(
                recognizer, selector, false)
        }
        return recognizer
    }()
    
    // MARK: - Lifecycle
    
    init(
        browserChrome: BrowserChrome,
        tabBar: TabBar,
        contentView: ContentView,
        rootView: UIView
    ) {
        self.browserChrome = browserChrome
        self.tabBar = tabBar
        self.contentView = contentView
        self.rootView = rootView
        super.init()
        minimizer.delegate = self
        animator.delegate = self
        contentView.addWebViewGestureRecognizer(panGestureRecognizer)
        contentView.addWebViewGestureRecognizer(bottomAreaTapGestureRecognizer)
        rootView.addGestureRecognizer(topBarPanGestureRecognizer)
        
        browserChrome.onToolbarExpansionRequested = { [weak self] in
            self?.handleToolbarExpansionRequest()
        }
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillShow(_:)),
            name: UIResponder.keyboardWillShowNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
        
        let navigationGestureHandler = contentView.onNavigationGestureBegan
        contentView.onNavigationGestureBegan = { [weak self] in
            self?.lock(for: .navigationGesture)
            navigationGestureHandler?()
        }
        
        contentView.onNavigationGestureWillEnd = {
            [weak self] cancelled, destinationRequiresToolbar in
            self?.handleNavigationGestureWillEnd(
                cancelled: cancelled, destinationRequiresToolbar: destinationRequiresToolbar)
        }
        
        contentView.onNavigationGestureEnded = { [weak self] in
            self?.unlock(for: .navigationGesture)
        }
        
        contentView.onScrollMetricsChange = { [weak self] metrics in
            self?.handleScrollMetricsChange(metrics)
        }
        
        contentView.onScrollEnd = { [weak self] in
            self?.handleScrollEnd()
        }
        
        contentView.shouldScrollToTop = { [weak self] in
            return self?.handleScrollToTopRequest() ?? true
        }
    }
    
    deinit {
        displayLink?.invalidate()
    }
    
    // MARK: - Layout
    
    func updateLayout(
        chromeMode: BrowserChromeMode,
        isToolbarEnabled: Bool,
        extendsContentBehindToolbar: Bool
    ) {
        let offsetLimits = toolbarOffsetLimits(for: chromeMode)
        let usesCompactFloating = chromeMode == .phone && Prefs.AppearanceSettings.compactFloatingToolbarEnabled
        let canHideToolbar =
        isToolbarEnabled
        && Prefs.AppearanceSettings.scrollToHideToolbarEnabled
        let minimizedHeight = browserChrome.minimizedToolbarHeight(for: chromeMode)
        let retainedTopHeight = chromeMode == .phone ? 0 : minimizedHeight
        let maxToolbarOffset = canHideToolbar ? max(0, offsetLimits.total - minimizedHeight) : 0
        let maxTopToolbarOffset = canHideToolbar ? max(0, offsetLimits.top - retainedTopHeight) : 0
        
        let webContentBottomOffset =
        isToolbarEnabled && !canHideToolbar && !extendsContentBehindToolbar && !usesCompactFloating
        ? offsetLimits.top - offsetLimits.total
        : 0
        
        let topChromeChanged = abs(offsetLimits.top - expandedTopChromeHeight) > 0.5
        let topChromeAnchor: GeckoDynamicToolbarAnchor = topChromeChanged ? .top : .none
        let geometryChanged =
        self.chromeMode != chromeMode
        || self.usesCompactFloatingToolbar != usesCompactFloating
        || abs(maxToolbarOffset - self.maxToolbarOffset) > 0.5
        || abs(maxTopToolbarOffset - self.maxTopToolbarOffset) > 0.5
        if geometryChanged {
            minimizationTransitions.removeAll()
            insetSpring = nil
            trackedDistance = 0
            isExpandingAnchoredToBottom = false
            updateDisplayLink()
            self.chromeMode = chromeMode
            self.usesCompactFloatingToolbar = usesCompactFloating
            self.maxToolbarOffset = maxToolbarOffset
            self.maxTopToolbarOffset = maxTopToolbarOffset
            animator.pixelScale = rootView.traitCollection.displayScale
            updateAnimatorGeometry()
        }
        
        expandedBottomChromeHeight = offsetLimits.total - offsetLimits.top
        expandedTopChromeHeight = offsetLimits.top
        dynamicToolbarMaxHeight = canHideToolbar ? offsetLimits.total : 0
        self.webContentBottomOffset = webContentBottomOffset
        applyToolbarLimits(anchor: usesMinimizer ? .topWhenAtTop : topChromeAnchor)
        
        if geometryChanged {
            applyCurrentState()
        }
    }
    
    private func applyCurrentState() {
        guard usesMinimizer else {
            barOffset = expandedTopBarHeight - animator.topBarHeight
            insetOffset = barOffset
            applyToolbarOffsets(refresh: true)
            return
        }
        applyMinimizationModel(refresh: true)
    }
    
    private func applyToolbarLimits(anchor: GeckoDynamicToolbarAnchor) {
        let expandedTopInset = dynamicToolbarMaxHeight > 0 ? expandedTopChromeHeight : 0
        if chromeMode == .pad && isDraggingTopToolbar {
            geckoContentTopInset = expandedTopInset - barOffset
        } else {
            geckoContentTopInset =
            isCollapsedUntilReset ? expandedTopInset - maxTopToolbarOffset : expandedTopInset
        }
        geckoContentBottomInset = scrollBottomInset
        contentView.setToolbarLimits(
            maxHeight: dynamicToolbarMaxHeight,
            minHeight: dynamicToolbarMaxHeight > 0 ? dynamicToolbarMaxHeight - maxToolbarOffset : 0,
            contentTopInset: expandedTopInset,
            scrollTopInset: geckoContentTopInset,
            contentBottomInset: geckoContentBottomInset,
            webContentBottomOffset: webContentBottomOffset,
            anchor: anchor
        )
    }
    
    private var scrollBottomInset: CGFloat {
        guard dynamicToolbarMaxHeight > 0 else {
            return usesCompactFloatingToolbar ? expandedBottomChromeHeight : 0
        }
        let maxBottomToolbarOffset = maxToolbarOffset - maxTopToolbarOffset
        let bottomToolbarOffset =
        isCollapsedUntilReset
        ? maxBottomToolbarOffset
        : maxBottomToolbarOffset * max(0, insetOffset) / max(maxToolbarOffset, 1)
        return expandedBottomChromeHeight - bottomToolbarOffset
    }
    
    private func toolbarOffsetLimits(
        for chromeMode: BrowserChromeMode
    ) -> (total: CGFloat, top: CGFloat) {
        let topToolbarHeight = browserChrome.topToolbarTransitionFrame(in: rootView).height
        let bottomToolbarHeight = browserChrome.bottomToolbarTransitionFrame(in: rootView).height
        switch chromeMode {
        case .phone:
            return (bottomToolbarHeight, 0)
        case .compact:
            return (topToolbarHeight + bottomToolbarHeight, topToolbarHeight)
        case .pad:
            let topChromeHeight =
            topToolbarHeight + (tabBar.visibility != .hidden ? tabBar.bounds.height : 0)
            return (topChromeHeight, topChromeHeight)
        }
    }
    
    private var usesMinimizer: Bool {
        return chromeMode != .pad
    }
    
    private func applyToolbarOffsets(
        appearance: BrowserChrome.MinimizationAppearance? = nil,
        refresh: Bool = false,
        isAnimating: Bool = false
    ) {
        let progress = maxToolbarOffset > 0 ? barOffset / maxToolbarOffset : 0
        let tabBarHeight =
        chromeMode == .pad && tabBar.visibility != .hidden ? tabBar.bounds.height : 0
        let topProgress = max(0, barOffset - tabBarHeight) / max(maxToolbarOffset - tabBarHeight, 1)
        let tabBarCollapseOffset = min(barOffset, tabBarHeight)
        let topToolbarOffset = max(0, maxTopToolbarOffset - tabBarHeight) * topProgress
        let hidesBottomToolbar = isBottomToolbarCollapsed && chromeMode != .pad
        var bottomToolbarOffset = (maxToolbarOffset - maxTopToolbarOffset) * topProgress
        if hidesBottomToolbar {
            bottomToolbarOffset = browserChrome.bottomToolbarTransitionFrame(in: rootView).height
        }
        
        let insetTabBarOffset = min(insetOffset, tabBarHeight)
        let insetTopProgress =
        max(0, insetOffset - tabBarHeight) / max(maxToolbarOffset - tabBarHeight, 1)
        let insetTopOffset =
        max(0, maxTopToolbarOffset - tabBarHeight) * insetTopProgress + insetTabBarOffset
        var insetBottomOffset = (maxToolbarOffset - maxTopToolbarOffset) * insetTopProgress
        if hidesBottomToolbar {
            insetBottomOffset = bottomToolbarOffset
        }
        
        let hidesPhoneToolbar = isBottomToolbarCollapsed && chromeMode == .phone
        let toolbarCollapseProgress = browserChrome.squishesTopToolbar ? progress : topProgress
        let isFullySquished = 1 - toolbarCollapseProgress <= UX.squishedProgressTolerance
        let isChromeMinimized = usesMinimizer ? isMinimized : isFullySquished
        let appearance =
        appearance
        ?? minimizationPresentation(
            offset: topProgress * maxToolbarOffset, isMinimized: isMinimized
        ).appearance
        browserChrome.setToolbarTransition(
            topOffset: -topToolbarOffset,
            bottomOffset: bottomToolbarOffset,
            topBackdropOffset: -(insetTopOffset - insetTabBarOffset),
            bottomBackdropOffset: insetBottomOffset,
            tabBarCollapseOffset: tabBarCollapseOffset,
            collapseProgress: hidesPhoneToolbar ? 0 : toolbarCollapseProgress,
            appearance: appearance,
            isMinimized: !hidesPhoneToolbar && isChromeMinimized,
            isBottomToolbarCollapsed: isBottomToolbarCollapsed
        )
        
        geckoContentBottomInset = scrollBottomInset
        contentView.applyToolbarOffsets(
            top: insetTopOffset,
            bottom: insetBottomOffset,
            scrollBottomInset: geckoContentBottomInset,
            anchor: isExpandingAnchoredToBottom ? .bottom : .topWhenAtTop,
            refresh: refresh,
            isAnimating: isAnimating
        )
    }
    
    // MARK: - Locking
    
    func lock(for reason: LockReason) {
        guard lockReasons.insert(reason).inserted else {
            return
        }
        
        switch reason {
        case .navigationGesture:
            animatorStateBeforeNavigationGesture = animator.state
        case .tabOverview:
            updateAnimatorGeometry()
        case .viewPresentation, .addonPopover:
            break
        default:
            reset()
        }
    }
    
    func unlock(for reason: LockReason) {
        lockReasons.remove(reason)
        if reason == .tabOverview {
            updateAnimatorGeometry()
        }
    }
    
    func isLocked(for reason: LockReason) -> Bool {
        return lockReasons.contains(reason)
    }
    
    private var allowsScrollMinimization: Bool {
        return allowsScrollMinimizationBehindTabOverview && !isLocked(for: .tabOverview)
    }
    
    private var allowsScrollMinimizationBehindTabOverview: Bool {
        return Prefs.AppearanceSettings.scrollToHideToolbarEnabled
        && maxToolbarOffset > 0
        && !isBottomToolbarCollapsed
        && lockReasons.subtracting([.tabOverview]).isEmpty
    }
    
    // MARK: - Browser Events
    
    var canCollapse: Bool {
        return animator.canTransition(to: .minimized)
    }
    
    var isToolbarMinimized: Bool {
        return usesMinimizer && isMinimized
    }
    
    func collapseForSizeTransition() {
        guard !usesMinimizer else {
            return
        }
        animator.minimumTopBarHeight = -.greatestFiniteMagnitude
        animator.attemptTransition(to: .minimized, animated: false)
    }
    
    func tabOverviewDidFinishPresentation() {
        guard usesMinimizer else {
            return
        }
        transition(toMinimized: false, animated: false)
    }
    
    private func handleNavigationGestureWillEnd(cancelled: Bool, destinationRequiresToolbar: Bool) {
        guard usesMinimizer else {
            if cancelled {
                animator.attemptTransition(to: animatorStateBeforeNavigationGesture, animated: true)
            } else if destinationRequiresToolbar {
                animator.attemptTransition(to: .expanded, animated: true)
            }
            return
        }
        transition(toMinimized: false, animated: true)
    }
    
    @objc private func keyboardWillShow(_ notification: Notification) {
        isKeyboardVisible = true
        let minimizesForPageKeyboard =
        contentView.isPageFirstResponder && usesMinimizer && !toolbarMinimizerUsesTopLayout
        guard !expandsOnKeyboardHide, minimizesForPageKeyboard else {
            return
        }
        expandsOnKeyboardHide = !isMinimized && !browserChrome.isShowingFindInPage
        if !isMinimized {
            setMinimized(true, animated: true)
        }
    }
    
    @objc private func keyboardWillHide(_ notification: Notification) {
        isKeyboardVisible = false
        guard expandsOnKeyboardHide else {
            return
        }
        expandsOnKeyboardHide = false
        if usesMinimizer && isMinimized {
            setMinimized(false, animated: true)
        }
    }
    
    // MARK: - Scroll Input
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch)
    -> Bool
    {
        let locationY = touch.location(in: rootView).y
        if gestureRecognizer === topBarPanGestureRecognizer {
            return locationY < expandedTopChromeHeight - barOffset
        }
        if gestureRecognizer === bottomAreaTapGestureRecognizer {
            let isInBottomArea = rootView.bounds.height - locationY < expandedBottomChromeHeight
            return usesMinimizer && isMinimized && !isCollapsedUntilReset && isInBottomArea
        }
        return true
    }
    
    @available(iOS 13.4, *)
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive event: UIEvent)
    -> Bool
    {
        guard gestureRecognizer === panGestureRecognizer, usesMinimizer else {
            return true
        }
        return event.buttonMask.isEmpty
    }
    
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer !== bottomAreaTapGestureRecognizer else {
            return true
        }
        
        guard allowsScrollMinimization else {
            return false
        }
        
        guard gestureRecognizer !== topBarPanGestureRecognizer else {
            let isUpward = topBarPanGestureRecognizer.translation(in: rootView).y <= 0
            return isUpward && browserChrome.squishesTopToolbar
        }
        
        guard usesMinimizer else {
            return true
        }
        let canMinimizePage = isPageTallerThanMinimizedViewport && !isCollapsedUntilReset
        return !isKeyboardBlockingMinimization && !contentView.isTouchHeldByPage && canMinimizePage
    }
    
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === panGestureRecognizer else {
            return false
        }
        
        guard usesMinimizer else {
            return true
        }
        return otherGestureRecognizer is UIPanGestureRecognizer
        || otherGestureRecognizer is UIPinchGestureRecognizer
    }
    
    private var isKeyboardBlockingMinimization: Bool {
        return isKeyboardVisible && !toolbarMinimizerUsesTopLayout
    }
    
    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard usesMinimizer else {
            handleAnimatorPan(recognizer)
            return
        }
        
        let isTracking = recognizer.state == .began || recognizer.state == .changed
        guard !(isTracking && contentView.isTouchHeldByPage) else {
            minimizer.cancelTracking()
            return
        }
        minimizer.handlePan(recognizer)
    }
    
    private func handleAnimatorPan(_ recognizer: UIPanGestureRecognizer) {
        let panVelocity = recognizer.velocity(in: nil)
        let velocity = CGPoint(
            x: -panVelocity.x * UX.scrollVelocityScale, y: -panVelocity.y * UX.scrollVelocityScale)
        let isInnerScrollerTouch = contentView.touchHandling == .content
        switch recognizer.state {
        case .began:
            isDraggingInnerScroller = isInnerScrollerTouch
            guard !isDraggingInnerScroller else {
                return
            }
            previousDragVelocity = .zero
            dragVelocity = velocity
            updateAnimatorGeometry()
            animator.beginDragging(offset: scrollMetrics.position)
        case .changed:
            guard !isDraggingInnerScroller else {
                return
            }
            guard !isInnerScrollerTouch else {
                isDraggingInnerScroller = true
                animator.endScrolling()
                return
            }
            previousDragVelocity = dragVelocity
            dragVelocity = velocity
        case .ended, .cancelled:
            guard !isDraggingInnerScroller else {
                return
            }
            let releaseVelocity = self.releaseVelocity
            animator.endDragging(
                targetOffset: projectedScrollOffset(velocity: releaseVelocity),
                velocity: releaseVelocity * 1000
            )
        default:
            break
        }
    }
    
    @objc private func handleTopBarPan(_ recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: rootView).y
        switch recognizer.state {
        case .began:
            animator.beginDragging(offset: -translation)
        case .changed:
            updateAnimatorGeometry()
            animator.updateDragging(offset: -translation)
        case .ended, .cancelled, .failed:
            let velocity = recognizer.velocity(in: rootView).y
            animator.endDragging(
                targetOffset: velocity / log(UX.scrollDecelerationRate) - translation,
                velocity: velocity * -1000
            )
            if animator.targetState == .minimized {
                isCollapsedUntilReset = true
            }
        default:
            break
        }
    }
    
    private var releaseVelocity: CGFloat {
        let weight = UX.releaseVelocityWeight
        let velocity = CGPoint(
            x: weight * dragVelocity.x + (1 - weight) * previousDragVelocity.x,
            y: weight * dragVelocity.y + (1 - weight) * previousDragVelocity.y
        )
        guard hypot(velocity.x, velocity.y) >= UX.minimumReleaseSpeed else {
            return 0
        }
        return velocity.y
    }
    
    private var isDraggingTopToolbar: Bool {
        let state = topBarPanGestureRecognizer.state
        return state != .possible && state != .failed
    }
    
    private func projectedScrollOffset(velocity: CGFloat) -> CGFloat {
        let pixelScale = rootView.traitCollection.displayScale
        let offset =
        ((scrollMetrics.position + decelerationDistance(velocity: velocity)) * pixelScale)
            .rounded() / pixelScale
        return min(max(offset, 0), maximumScrollPosition)
    }
    
    private func decelerationDistance(velocity: CGFloat) -> CGFloat {
        guard velocity != 0 else {
            return 0
        }
        
        let velocityOffset =
        velocity < 0 ? -UX.decelerationVelocityOffset : UX.decelerationVelocityOffset
        return -(velocity - velocityOffset) / log(scrollDecelerationRate)
    }
    
    private var scrollDecelerationRate: CGFloat {
        return scrollMetrics.hasSnapPositions
        ? UX.snappingScrollDecelerationRate : UX.scrollDecelerationRate
    }
    
    private var maximumScrollPosition: CGFloat {
        guard scrollMetrics.contentHeight > scrollMetrics.viewportHeight else {
            return 0
        }
        let scrollableHeight =
        scrollMetrics.contentHeight + geckoContentTopInset + geckoContentBottomInset
        return scrollableHeight - scrollMetrics.viewportHeight
    }
    
    private var visibleViewportHeight: CGFloat {
        return scrollMetrics.viewportHeight - geckoContentTopInset - geckoContentBottomInset
    }
    
    private var viewportBottom: CGFloat {
        return scrollMetrics.position - geckoContentTopInset + scrollMetrics.viewportHeight
    }
    
    var isPageTallerThanViewport: Bool {
        return scrollMetrics.contentHeight > visibleViewportHeight
    }
    
    private var isPageTallerThanMinimizedViewport: Bool {
        let insetChange = isMinimized ? 0 : maxToolbarOffset
        return (scrollMetrics.contentHeight - insetChange).rounded()
        > visibleViewportHeight.rounded()
    }
    
    private func handleScrollMetricsChange(_ metrics: WebContentView.ScrollMetrics) {
        scrollMetrics = metrics
        guard usesMinimizer else {
            updateAnimatorGeometry()
            if !isDraggingTopToolbar {
                animator.updateDragging(offset: metrics.position)
            }
            return
        }
        expandAtTopIfNeeded()
    }
    
    private func handleScrollEnd() {
        scrollMetrics = WebContentView.ScrollMetrics(
            position: scrollMetrics.position,
            contentHeight: scrollMetrics.contentHeight,
            viewportHeight: scrollMetrics.viewportHeight,
            velocity: 0,
            hasSnapPositions: scrollMetrics.hasSnapPositions,
            isSmoothScrolling: false
        )
        guard !usesMinimizer else {
            return
        }
        animator.endScrolling()
    }
    
    private func handleScrollToTopRequest() -> Bool {
        guard usesMinimizer else {
            guard animator.state == .minimized else {
                return true
            }
            handleToolbarExpansionRequest()
            return false
        }
        
        guard isMinimized else {
            return true
        }
        transition(toMinimized: false, animated: true)
        return !toolbarMinimizerUsesTopLayout
    }
    
    private func expandAtTopIfNeeded() {
        let isPanIdle =
        panGestureRecognizer.state == .possible || panGestureRecognizer.state == .failed
        guard isMinimized,
              isPanIdle,
              !contentView.isTouchingPage,
              !isKeyboardBlockingMinimization,
              !isCollapsedUntilReset,
              toolbarMinimizerDistanceToTop(includingDeceleration: true) <= 0
                else {
            return
        }
        transition(toMinimized: false, animated: scrollMetrics.isSmoothScrolling)
    }
    
    // MARK: - Minimization
    
    private var modelOffset: CGFloat {
        let travel = max(toolbarMinimizerTravel, 1)
        let trackedOffset = trackedDistance / travel * maxToolbarOffset
        return isMinimized ? maxToolbarOffset - trackedOffset : trackedOffset
    }
    
    private var modelPresentation: MinimizationPresentation {
        return minimizationPresentation(
            offset: modelOffset, isMinimized: isMinimized && !isExpandingMinimizedTopToolbar)
    }
    
    private var isExpandingMinimizedTopToolbar: Bool {
        let isPanning =
        panGestureRecognizer.state == .began || panGestureRecognizer.state == .changed
        let isMinimizedForGesture = isMinimized && minimizer.isTrackingMinimizedToolbar
        return toolbarMinimizerUsesTopLayout && isMinimizedForGesture && isPanning
        && trackedDistance > 0
    }
    
    private func minimizationPresentation(offset: CGFloat, isMinimized: Bool)
    -> MinimizationPresentation
    {
        let progress = maxToolbarOffset > 0 ? offset / maxToolbarOffset : 0
        let movesTextWithProgress = toolbarMinimizerUsesTopLayout || !usesMinimizer
        return MinimizationPresentation(
            offset: offset,
            appearance: BrowserChrome.MinimizationAppearance(
                buttonAlpha: 1 - min(progress / UX.contentMinimizationFraction, 1),
                backgroundAlpha: min(max((0.5 - progress) * 2, 0), 1),
                textMinimizationProgress: movesTextWithProgress ? progress : (isMinimized ? 1 : 0)
            )
        )
    }
    
    private func transition(toMinimized minimized: Bool, animated: Bool) {
        guard minimized != isMinimized else {
            return
        }
        
        guard minimized || !isKeyboardVisible else {
            expandsOnKeyboardHide = true
            return
        }
        setMinimized(minimized, animated: animated)
    }
    
    private func setMinimized(_ minimized: Bool, animated: Bool) {
        let expandsOverPageKeyboard =
        !minimized && isMinimized && isKeyboardVisible && contentView.isPageFirstResponder
        if expandsOverPageKeyboard {
            contentView.resignPageFirstResponder()
        }
        
        let from = modelPresentation
        isMinimized = minimized
        trackedDistance = 0
        if !minimized {
            isCollapsedUntilReset = false
        }
        
        guard animated else {
            applyMinimizationModel(refresh: true)
            return
        }
        startMinimizationTransition(
            timing: .keyframes(isMinimizing: minimized), from: from,
            insetResponse: UX.toggleInsetResponse)
    }
    
    private func startMinimizationTransition(
        timing: MinimizationTransition.Timing,
        from: MinimizationPresentation,
        insetResponse: CGFloat
    ) {
        let now = CACurrentMediaTime()
        for index in minimizationTransitions.indices {
            minimizationTransitions[index].animatesAlpha = false
        }
        minimizationTransitions.append(
            MinimizationTransition(
                timing: timing, startTime: now, from: from, to: modelPresentation))
        let insetTarget = modelOffset
        let insetVelocity = insetSpring.map { springState(of: $0, at: now).velocity } ?? 0
        insetSpring = InsetSpring(
            startTime: now,
            target: insetTarget,
            displacement: insetOffset - insetTarget,
            velocity: insetVelocity,
            response: insetResponse
        )
        updateDisplayLink()
        updateMinimizationPresentation(at: now)
    }
    
    private func applyMinimizationModel(refresh: Bool = false) {
        if let insetSpring, abs(insetSpring.target - modelOffset) > UX.insetTargetTolerance {
            self.insetSpring = nil
        }
        guard minimizationTransitions.isEmpty, insetSpring == nil else {
            updateMinimizationPresentation(at: CACurrentMediaTime())
            return
        }
        updateDisplayLink()
        barOffset = modelOffset
        insetOffset = barOffset
        applyToolbarOffsets(appearance: modelPresentation.appearance, refresh: refresh)
    }
    
    private func updateMinimizationPresentation(at time: CFTimeInterval) {
        let runningTransitions = minimizationTransitions.compactMap { transition in
            progress(of: transition, at: time).map { (transition, $0) }
        }
        minimizationTransitions = runningTransitions.map(\.0)
        
        let model = modelPresentation
        var offset = model.offset
        var textMinimizationProgress = model.appearance.textMinimizationProgress
        var buttonAlpha = model.appearance.buttonAlpha
        var backgroundAlpha = model.appearance.backgroundAlpha
        for (transition, progress) in runningTransitions {
            let from = transition.from
            let to = transition.to
            offset += (from.offset - to.offset) * (1 - progress.motion)
            textMinimizationProgress +=
            (from.appearance.textMinimizationProgress - to.appearance.textMinimizationProgress)
            * (1 - progress.motion)
            if transition.animatesAlpha {
                buttonAlpha = from.appearance.buttonAlpha
                + (to.appearance.buttonAlpha - from.appearance.buttonAlpha) * progress.buttons
                backgroundAlpha = from.appearance.backgroundAlpha
                + (to.appearance.backgroundAlpha - from.appearance.backgroundAlpha)
                * progress.motion
            }
        }
        
        if let spring = insetSpring {
            let state = springState(of: spring, at: time)
            let pixelScale = rootView.traitCollection.displayScale
            let isSettled =
            abs(state.displacement) * pixelScale < 0.5 && abs(state.velocity) * pixelScale < 0.5
            insetSpring = isSettled ? nil : spring
            insetOffset = isSettled ? modelOffset : spring.target + state.displacement
        } else {
            insetOffset = modelOffset
        }
        barOffset = offset
        let hasSettled = minimizationTransitions.isEmpty && insetSpring == nil
        let appearance = BrowserChrome.MinimizationAppearance(
            buttonAlpha: buttonAlpha,
            backgroundAlpha: backgroundAlpha,
            textMinimizationProgress: textMinimizationProgress
        )
        applyToolbarOffsets(appearance: appearance, refresh: hasSettled, isAnimating: !hasSettled)
        if hasSettled {
            isExpandingAnchoredToBottom = false
        }
        updateDisplayLink()
    }
    
    private func progress(of transition: MinimizationTransition, at time: CFTimeInterval)
    -> (motion: CGFloat, buttons: CGFloat)?
    {
        let elapsed = CGFloat(time - transition.startTime)
        switch transition.timing {
        case .keyframes(let isMinimizing):
            guard elapsed < UX.transitionDuration else {
                return nil
            }
            let progress = ToolbarMotion.defaultCurveProgress(at: elapsed / UX.transitionDuration)
            let buttonFadeStart = isMinimizing ? 0 : UX.expandingButtonFadeStart
            let buttonProgress = min(
                max((progress - buttonFadeStart) / UX.buttonFadeDuration, 0), 1)
            return (progress, buttonProgress)
        case .defaultSpring:
            let remainder = ToolbarMotion.defaultSpringRemainder(at: elapsed)
            let pixelScale = rootView.traitCollection.displayScale
            guard abs(transition.from.offset - transition.to.offset) * remainder * pixelScale >= 0.5
                    else {
                return nil
            }
            return (1 - remainder, 1 - remainder)
        }
    }
    
    private func springState(of spring: InsetSpring, at time: CFTimeInterval) -> (
        displacement: CGFloat, velocity: CGFloat
    ) {
        return ToolbarMotion.criticallyDampedSpring(
            displacement: spring.displacement,
            velocity: spring.velocity,
            response: spring.response,
            time: CGFloat(time - spring.startTime)
        )
    }
    
    private func updateDisplayLink() {
        let isAnimating = !minimizationTransitions.isEmpty || insetSpring != nil
        guard isAnimating != (displayLink != nil) else {
            return
        }
        
        guard isAnimating else {
            displayLink?.invalidate()
            displayLink = nil
            return
        }
        let displayLink = CADisplayLink(target: self, selector: #selector(displayLinkFired(_:)))
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
    }
    
    @objc private func displayLinkFired(_ displayLink: CADisplayLink) {
        updateMinimizationPresentation(at: CACurrentMediaTime())
    }
    
    // MARK: - Toolbar Animator
    
    private var expandedTopBarHeight: CGFloat {
        return browserChrome.minimizedToolbarContentHeight + maxToolbarOffset
    }
    
    private func updateAnimatorGeometry() {
        animator.performBatchUpdates {
            animator.setTopBarHeight(expandedTopBarHeight, for: .expanded)
            animator.setTopBarHeight(browserChrome.minimizedToolbarContentHeight, for: .minimized)
            animator.setBottomBarOffset(1 / rootView.traitCollection.displayScale, for: .minimized)
            animator.setBottomBarOffset(0, for: .expanded)
            animator.minimumTopBarHeight = minimumTopBarHeight(forOffset: animatorOffset)
        }
    }
    
    private var animatorOffset: CGFloat {
        guard topBarPanGestureRecognizer.state == .changed else {
            return scrollMetrics.position
        }
        return -topBarPanGestureRecognizer.translation(in: rootView).y
    }
    
    private func minimumTopBarHeight(forOffset offset: CGFloat) -> CGFloat {
        let isTabOverviewHoldingToolbar =
        isLocked(for: .tabOverview)
        && rootView.traitCollection.userInterfaceIdiom == .phone
        let allowsMinimization = allowsScrollMinimizationBehindTabOverview || isCollapsedUntilReset
        guard !isTabOverviewHoldingToolbar, allowsMinimization else {
            return expandedTopBarHeight
        }
        guard !isCollapsedUntilReset else {
            return UX.unlimitedMinimumTopBarHeight
        }
        guard isDraggingTopToolbar else {
            return expandedTopBarHeight - offset
        }
        return expandedTopBarHeight - (rootView.safeAreaInsets.top + animator.topBarHeight) - offset
    }
    
    // MARK: - Reset
    
    func collapseBottomToolbar() {
        isBottomToolbarCollapsed = true
        applyToolbarOffsets(refresh: true)
    }
    
    func restoreBottomToolbar() {
        guard isBottomToolbarCollapsed else { return }
        guard usesMinimizer else {
            reset()
            return
        }
        minimizationTransitions.removeAll()
        insetSpring = nil
        updateDisplayLink()
        isBottomToolbarCollapsed = false
        isCollapsedUntilReset = false
        isMinimized = false
        trackedDistance = 0
        UIView.animate(
            withDuration: UIAccessibility.isReduceMotionEnabled
            ? 0 : UX.restoreBottomToolbarDuration,
            delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]
        ) {
            self.applyMinimizationModel(refresh: true)
        }
    }
    
    func collapse(animated: Bool = true) {
        isBottomToolbarCollapsed = false
        guard usesMinimizer else {
            updateAnimatorGeometry()
            animator.attemptTransition(to: .minimized, animated: animated)
            return
        }
        guard !isMinimized else {
            return
        }
        setMinimized(true, animated: animated)
    }
    
    func expand() {
        guard usesMinimizer else {
            animator.attemptTransition(to: .expanded, animated: true)
            return
        }
        transition(toMinimized: false, animated: true)
    }
    
    func expandMinimizedToolbar() {
        guard usesMinimizer else {
            return
        }
        transition(toMinimized: false, animated: true)
    }
    
    func collapseUntilReset() {
        isCollapsedUntilReset = true
        collapse()
    }
    
    func reset(animated: Bool = true, preserveManualCollapse: Bool = false) {
        guard !preserveManualCollapse || !isCollapsedUntilReset else { return }
        isBottomToolbarCollapsed = false
        isCollapsedUntilReset = false
        guard usesMinimizer else {
            updateAnimatorGeometry()
            animator.attemptTransition(to: .expanded, animated: animated)
            return
        }
        guard isMinimized else {
            if trackedDistance != 0 || !animated {
                setMinimized(false, animated: animated)
            }
            return
        }
        transition(toMinimized: false, animated: animated)
    }
    
    @objc private func handleBottomAreaTap(_ recognizer: UITapGestureRecognizer) {
        guard isMinimized else {
            return
        }
        isExpandingAnchoredToBottom = true
        setMinimized(false, animated: true)
    }
    
    private func handleToolbarExpansionRequest() {
        isBottomToolbarCollapsed = false
        guard usesMinimizer else {
            animator.attemptTransition(to: .expanded, animated: true)
            return
        }
        guard isMinimized else {
            reset()
            return
        }
        setMinimized(false, animated: true)
    }
}

// MARK: - ToolbarMinimizerDelegate

extension ToolbarController: ToolbarMinimizerDelegate {
    var toolbarMinimizerIsMinimized: Bool {
        return isMinimized
    }
    
    var toolbarMinimizerUsesTopLayout: Bool {
        return chromeMode == .compact
    }
    
    var toolbarMinimizerTravel: CGFloat {
        return toolbarMinimizerUsesTopLayout ? maxTopToolbarOffset : maxToolbarOffset
    }
    
    var toolbarMinimizerIsAtTop: Bool {
        return scrollMetrics.position <= 0
    }
    
    var toolbarMinimizerIsAtBottom: Bool {
        return viewportBottom >= scrollMetrics.contentHeight - geckoContentBottomInset
    }
    
    func toolbarMinimizerDistanceToTop(includingDeceleration: Bool) -> CGFloat {
        let minimizedTopTravel =
        toolbarMinimizerUsesTopLayout && isMinimized ? maxTopToolbarOffset : 0
        let projection =
        includingDeceleration ? decelerationDistance(velocity: scrollMetrics.velocity) : 0
        return scrollMetrics.position + projection - minimizedTopTravel
    }
    
    func toolbarMinimizer(_ minimizer: ToolbarMinimizer, didTrackDistance distance: CGFloat) {
        trackedDistance = distance
        applyMinimizationModel()
    }
    
    func toolbarMinimizer(_ minimizer: ToolbarMinimizer, didToggleAnimated animated: Bool) {
        setMinimized(!isMinimized, animated: animated)
    }
    
    func toolbarMinimizerDidCancelTracking(_ minimizer: ToolbarMinimizer) {
        let from = modelPresentation
        trackedDistance = 0
        startMinimizationTransition(
            timing: .defaultSpring, from: from, insetResponse: UX.snapBackInsetResponse)
    }
}

// MARK: - ToolbarAnimatorDelegate

extension ToolbarController: ToolbarAnimatorDelegate {
    func toolbarAnimatorOutputsDidChange(_ animator: ToolbarAnimator) {
        guard !usesMinimizer else {
            return
        }
        barOffset = expandedTopBarHeight - animator.topBarHeight
        insetOffset = barOffset
        applyToolbarLimits(anchor: .none)
        if animator.state != animatorState {
            animatorState = animator.state
            if animator.state == .expanded && !isPerformingSizeTransition {
                isCollapsedUntilReset = false
            }
        }
        applyToolbarOffsets()
    }
    
    func toolbarAnimator(
        _ animator: ToolbarAnimator,
        canTransitionTo state: ToolbarAnimator.State,
        byDraggingWithOffset offset: CGFloat
    ) -> Bool {
        switch state {
        case .expanded:
            return !isCollapsedUntilReset
        case .minimized:
            guard !isDraggingTopToolbar else {
                return true
            }
            return scrollMetrics.contentHeight + geckoContentBottomInset - viewportBottom - offset
            > 0
        }
    }
    
    func toolbarAnimator(_ animator: ToolbarAnimator, minimumTopBarHeightForOffset offset: CGFloat)
    -> CGFloat
    {
        return minimumTopBarHeight(forOffset: offset)
    }
}
