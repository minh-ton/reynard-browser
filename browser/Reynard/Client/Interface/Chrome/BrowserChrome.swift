//
//  BrowserChrome.swift
//  Reynard
//
//  Created by Minh Ton on 10/6/26.
//

import GeckoView
import UIKit

final class BrowserChrome: UIView, UIGestureRecognizerDelegate {
    private enum UX {
        static let overlayTopSpacing: CGFloat = 12
        static let actionBarSpacing: CGFloat = 0
        static let actionBarFlyOutDuration: TimeInterval = 0.18
        static var actionBarFadeDuration: TimeInterval {
            if #available(iOS 26.0, *) { return 0.05 }
            return 0.12
        }
        static let minimizedToolbarContentHeight: CGFloat = 24
        static let minimizedTextFontSize: CGFloat = 13
        static let minimizedToolbarTouchMargin: CGFloat = 5
    }
    
    enum PresentationState {
        case browsing
        case tabOverview
        case fullscreenMedia
    }
    
    enum SearchState {
        case inactive
        case focused
        case scrollingEmbeddedSuggestions
        case scrollingDetachedSuggestions
        
        var showsAddressBarDismissButton: Bool {
            switch self {
            case .inactive:
                return false
            case .focused, .scrollingEmbeddedSuggestions, .scrollingDetachedSuggestions:
                return true
            }
        }
    }
    
    struct MinimizationAppearance {
        let buttonAlpha: CGFloat
        let backgroundAlpha: CGFloat
        let textMinimizationProgress: CGFloat
    }
    
    struct State {
        let position: BrowserChromePosition
        let mode: BrowserChromeMode
        let presentation: PresentationState
        let search: SearchState
        let topInset: CGFloat
        let interfaceIdiom: UIUserInterfaceIdiom
        let orientation: BrowserLayout.ViewportOrientation
        let isSidebarOverlayLayout: Bool
        let sidebarButtonVisible: Bool
        let animatesChromeStateChanges: Bool
    }
    
    var onSidebar: (() -> Void)?
    var onBack: (() -> Void)?
    var onForward: (() -> Void)?
    var onShare: (() -> Void)?
    var onLibrary: (() -> Void)?
    var onHistory: (() -> Void)?
    var onBookmarks: (() -> Void)?
    var onAddBookmark: (() -> Void)?
    var onDownloads: (() -> Void)?
    var onSettings: (() -> Void)?
    var onNewTab: (() -> Void)?
    var onTabOverview: (() -> Void)?
    var onShowReader: (() -> Void)?
    var onShowFindInPage: (() -> Void)?
    var onShowPageZoom: (() -> Void)?
    var onHideToolbar: (() -> Void)?
    var onOverlayDismiss: (() -> Void)?
    var onPageZoomOut: (() -> Void)?
    var onPageZoomIn: (() -> Void)?
    var onPageZoomReset: (() -> Void)?
    var onFindInPage: ((_ query: String?, _ backwards: Bool) async -> (current: Int, total: Int)?)?
    var onClearFindInPage: (() -> Void)?
    var onFindInPageVisibilityChanged: ((Bool) -> Void)?
    var onKeyboardDismissal: (() -> Void)?
    var onToolbarExpansionRequested: (() -> Void)?
    var onDragExclusionAreaChange: (() -> Void)?
    
    let addressBar: AddressBar = {
        let view = AddressBar()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    let tabBar = TabBar()
    let tabBarDropExpansionView = TabBarDropExpansionView()
    private lazy var tabBarHoverPreview = TabBarHoverPreview(tabBar: tabBar)
    private let topToolbar: TopToolbar
    private let bottomToolbar: BottomToolbar
    
    private let toolbarTextLabel: UILabel = {
        let label = UILabel()
        label.textAlignment = .left
        label.textColor = .label
        label.lineBreakMode = .byTruncatingTail
        label.isHidden = true
        label.isAccessibilityElement = false
        return label
    }()
    
    private let overlayDismissView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .clear
        view.isHidden = true
        return view
    }()
    
    private let overlayContentView = ChromeOverlayContentView()
    private let actionBar = ActionBar()
    private lazy var pageZoomDismissView: UIControl = {
        let view = UIControl()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        view.addTarget(self, action: #selector(pageZoomOutsideTapped), for: .touchUpInside)
        return view
    }()
    
    private var overlayWidthConstraint: NSLayoutConstraint!
    private var overlayHeightConstraint: NSLayoutConstraint!
    private var overlayTopConstraint: NSLayoutConstraint?
    private var overlayCenterXConstraint: NSLayoutConstraint?
    private var actionBarTopConstraint: NSLayoutConstraint?
    private var actionBarBottomConstraint: NSLayoutConstraint?
    private var actionBarKeyboardBottomConstraint: NSLayoutConstraint?
    private var actionBarDockOffset: CGFloat = 0
    private var modernActionBarDismissalID: UUID?
    
    private var state: State?
    private var toolbarCollapseProgress: CGFloat = 0
    private var isToolbarMinimized = false
    private var toolbarTextMinimizationProgress: CGFloat = 0
    private var toolbarSquishFactor: CGFloat = 1
    
    // MARK: - Lifecycle
    
    init() {
        topToolbar = TopToolbar()
        bottomToolbar = BottomToolbar()
        super.init(frame: .zero)
        configureAppearance()
        configureHierarchy()
        configureConstraints()
        configureToolbarActions()
        configureOverlayDismissGesture()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !pageZoomDismissView.isHidden {
            return super.hitTest(point, with: event)
        }
        if let minimizedToolbar = minimizedToolbar(near: point, with: event) {
            return minimizedToolbar
        }
        if let hitView = bottomToolbar.hitTestAddressBar(
            at: bottomToolbar.convert(point, from: self),
            with: event
        ) {
            return hitView
        }
        let hitView = super.hitTest(point, with: event)
        return hitView === self ? nil : hitView
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        updateOverlayWidth()
        onDragExclusionAreaChange?()
    }
    
    // MARK: - Anchors And Frames
    
    var topToolbarBottomAnchor: NSLayoutYAxisAnchor {
        return topToolbar.bottomAnchor
    }
    
    var tabBarBottomAnchor: NSLayoutYAxisAnchor {
        return tabBar.bottomAnchor
    }
    
    var bottomToolbarTopAnchor: NSLayoutYAxisAnchor {
        return bottomToolbar.topAnchor
    }
    
    var addressBarBottomAnchor: NSLayoutYAxisAnchor {
        return addressBar.bottomAnchor
    }
    
    func minimizedToolbarHeight(for mode: BrowserChromeMode) -> CGFloat {
        let inset = mode == .phone ? safeAreaInsets.bottom : (state?.topInset ?? safeAreaInsets.top)
        return inset + UX.minimizedToolbarContentHeight
    }
    
    var minimizedToolbarContentHeight: CGFloat {
        return UX.minimizedToolbarContentHeight
    }
    
    var squishesTopToolbar: Bool {
        return state?.mode == .pad && traitCollection.verticalSizeClass != .compact
    }
    
    func addressBarFrame(in view: UIView) -> CGRect {
        return addressBar.convert(addressBar.bounds, to: view)
    }
    
    func multitaskingDragExclusionRects(in view: UIView) -> [CGRect] {
        guard toolbarCollapseProgress < 1 else {
            return []
        }
        
        var rects: [CGRect] = []
        var tabBarMinY: CGFloat = 0
        if tabBar.visibility == .visible {
            let tabBarFrame = tabBar.convert(tabBar.bounds, to: view)
            tabBarMinY = tabBarFrame.minY
            rects.append(tabBarFrame)
        }
        
        for var frame in [addressBarFrame(in: view)] + topToolbar.dragExclusionButtonFrames(in: view) {
            if frame.maxY < tabBarMinY {
                frame.size.height = tabBarMinY - frame.minY
            }
            rects.append(frame)
        }
        return rects
    }
    
    func sharePopoverSourceView() -> UIView {
        guard let state else { return bottomToolbar.sharePopoverSourceView() }
        return state.mode == .phone
        ? bottomToolbar.sharePopoverSourceView()
        : topToolbar.sharePopoverSourceView()
    }
    
    // MARK: - Layout
    
    func apply(state: State) {
        let changesMode = self.state?.mode != state.mode
        if changesMode {
            toolbarCollapseProgress = 0
            toolbarTextMinimizationProgress = 0
            toolbarSquishFactor = 1
        }
        
        self.state = state
        addressBar.updateLayout(position: state.position, chromeMode: state.mode)
        if changesMode {
            attachAddressBar(for: state.mode)
            attachActionBar(for: state.mode)
        }
        configureOverlayPositioningIfNeeded()
        overlayContentView.setLayoutMode(overlayLayoutMode(for: state))
        updateOverlayWidth()
        updateOverlayHeight()
        let canUseActionBar = state.presentation == .browsing && state.search == .inactive
        actionBar.isUserInteractionEnabled = canUseActionBar
        
        if !canUseActionBar {
            dismissActionBar(animated: false)
        }
        
        let topState: TopToolbar.LayoutState
        let bottomState: BottomToolbar.LayoutState
        if state.presentation != .browsing {
            topState = .hidden
            bottomState = state.mode == .compact ? .collapsed : .hidden
        } else {
            topState = resolvedTopState(for: state)
            bottomState = resolvedBottomState(for: state)
        }
        
        topToolbar.apply(
            state: topState,
            topInset: state.topInset,
            interfaceIdiom: state.interfaceIdiom,
            sidebarButtonVisible: state.sidebarButtonVisible
        )
        bottomToolbar.apply(
            state: bottomState,
            hidesButtons: state.search == .scrollingEmbeddedSuggestions
        )
        addressBar.setDismissButtonVisible(
            state.search.showsAddressBarDismissButton && state.presentation == .browsing,
            animated: state.animatesChromeStateChanges
        )
    }
    
    func dockAddressBar(offset: CGFloat) {
        bottomToolbar.setAddressBarDockOffset(offset)
    }
    
    func dockActionBar(offset: CGFloat) {
        actionBarDockOffset = offset
        actionBar.isKeyboardDocked = offset != 0
        if offset == 0 {
            actionBarKeyboardBottomConstraint?.isActive = false
            actionBarKeyboardBottomConstraint = nil
            actionBarBottomConstraint?.constant = -UX.actionBarSpacing
            actionBarBottomConstraint?.isActive = true
            actionBar.transform = CGAffineTransform(translationX: 0, y: bottomToolbar.transform.ty)
            return
        }
        
        actionBarBottomConstraint?.isActive = false
        if actionBarKeyboardBottomConstraint == nil {
            actionBarKeyboardBottomConstraint = actionBar.bottomAnchor.constraint(
                equalTo: bottomAnchor,
                constant: offset
            )
        }
        actionBarKeyboardBottomConstraint?.constant = offset
        actionBarKeyboardBottomConstraint?.isActive = true
        actionBar.transform = .identity
    }
    
    var isShowingFindInPage: Bool {
        return actionBar.isShowingFindInPage
    }
    
    // MARK: - Action Bar
    
    var isShowingKeyboardDismissal: Bool {
        return actionBar.isShowingKeyboardDismissal
    }
    
    func showActionBar(_ item: ActionBar.Item, animated: Bool) {
        guard state?.presentation == .browsing,
              state?.search == .inactive else {
            return
        }
        
        modernActionBarDismissalID = nil
        let wasShowingFindInPage = actionBar.isShowingFindInPage
        actionBar.setItem(item)
        if #available(iOS 26.0, *) {
            pageZoomDismissView.isHidden = item != .pageZoom
        }
        if wasShowingFindInPage != actionBar.isShowingFindInPage {
            onFindInPageVisibilityChanged?(actionBar.isShowingFindInPage)
        }
        showActionBar(animated: animated)
    }
    
    func dismissActionBar(animated: Bool) {
        pageZoomDismissView.isHidden = true
        guard !actionBar.isHidden else { return }
        if #available(iOS 26.0, *), animated,
           actionBar.item == .pageZoom || actionBar.isShowingFindInPage {
            guard modernActionBarDismissalID == nil else { return }
            
            let dismissalID = UUID()
            modernActionBarDismissalID = dismissalID
            let wasShowingFindInPage = actionBar.isShowingFindInPage
            let shouldRestoreToolbarAtStart = wasShowingFindInPage && !actionBar.isKeyboardDocked
            let shouldSlide = (actionBar.item == .pageZoom || actionBarDockOffset == 0)
            && !UIAccessibility.isReduceMotionEnabled
            
            if shouldRestoreToolbarAtStart {
                onFindInPageVisibilityChanged?(false)
            }
            
            let screenBottom = window.map { convert($0.bounds, from: $0).maxY } ?? bounds.maxY
            let translationY = shouldSlide
            ? max(0, screenBottom - actionBar.frame.minY)
            : 0
            let animationOptions: UIView.AnimationOptions = shouldRestoreToolbarAtStart
            ? [.beginFromCurrentState, .curveEaseOut]
            : [.beginFromCurrentState, .curveEaseIn]
            
            UIView.animate(
                withDuration: shouldSlide ? UX.actionBarFlyOutDuration : UX.actionBarFadeDuration,
                delay: 0,
                options: animationOptions
            ) {
                self.actionBar.dismissModernContent(
                    translationY: translationY,
                    fadeDuration: shouldSlide ? nil : UX.actionBarFadeDuration
                )
            } completion: { _ in
                guard self.modernActionBarDismissalID == dismissalID else { return }
                self.modernActionBarDismissalID = nil
                self.actionBar.alpha = 0
                self.actionBar.setItem(nil)
                self.dockActionBar(offset: 0)
                
                if wasShowingFindInPage && !shouldRestoreToolbarAtStart {
                    self.onFindInPageVisibilityChanged?(false)
                }
            }
            return
        }
        modernActionBarDismissalID = nil
        
        dockActionBar(offset: 0)
        actionBar.prepareForDismissal()
        let wasShowingFindInPage = actionBar.isShowingFindInPage
        
        let finish = {
            guard self.actionBar.alpha == 0 else { return }
            self.actionBar.setItem(nil)
            if wasShowingFindInPage {
                self.onFindInPageVisibilityChanged?(false)
            }
        }
        
        guard animated else {
            actionBar.alpha = 0
            finish()
            return
        }
        
        UIView.animate(withDuration: UX.actionBarFadeDuration, animations: {
            self.actionBar.alpha = 0
        }) { _ in
            finish()
        }
    }
    
    func setPageZoomLevel(_ level: Int) {
        actionBar.setPageZoomLevel(level)
    }
    
    func updatePageZoomLevel(_ level: Int) {
        guard !actionBar.isHidden,
              actionBar.item == .pageZoom else {
            return
        }
        
        actionBar.setPageZoomLevel(level)
    }
    
    func nextPageZoomLevel() -> Int {
        return actionBar.nextPageZoomLevel()
    }
    
    func previousPageZoomLevel() -> Int {
        return actionBar.previousPageZoomLevel()
    }
    
    // MARK: - Overlay Content
    
    func setOverlayPresentation(
        _ presentation: ChromeOverlayContentView.PresentationState,
        animated: Bool,
        completion: (() -> Void)? = nil
    ) {
        setOverlayDismissViewVisible(presentation != .hidden)
        overlayContentView.setPresentation(presentation, animated: animated) { [weak self] in
            self?.setOverlayDismissViewVisible(presentation != .hidden)
            completion?()
        }
    }
    
    func setOverlayHeightMode(_ heightMode: ChromeOverlayContentView.HeightMode) {
        overlayContentView.setHeightMode(heightMode)
        updateOverlayHeight()
    }
    
    func setOverlayContentHeight(_ contentHeight: CGFloat) {
        overlayContentView.setContentHeight(contentHeight)
        updateOverlayHeight()
    }
    
    func setOverlayAvailableContentHeight(_ availableContentHeight: CGFloat) {
        overlayContentView.setAvailableContentHeight(availableContentHeight)
        updateOverlayHeight()
    }
    
    func setOverlayController(
        _ viewController: UIViewController,
        for page: ChromeOverlayContentView.Page,
        in parentViewController: UIViewController
    ) {
        overlayContentView.setController(viewController, for: page, in: parentViewController)
    }
    
    func removeOverlayController(for page: ChromeOverlayContentView.Page) {
        overlayContentView.removeController(for: page)
    }
    
    private func updateOverlayHeight() {
        overlayHeightConstraint.constant = overlayContentView.resolvedHeight
    }
    
    private func updateOverlayWidth() {
        overlayWidthConstraint.constant = overlayContentView.layoutMode.resolvedWidth(addressBarWidth: addressBar.bounds.width)
    }
    
    private func overlayLayoutMode(for state: State) -> ChromeOverlayContentView.LayoutMode {
        switch (state.interfaceIdiom, state.orientation) {
        case (.pad, .portrait):
            return .padPortrait
        case (.pad, .landscape) where state.isSidebarOverlayLayout:
            return .padConstrained
        case (.pad, .landscape):
            return .padLandscape
        default:
            return .phoneLandscape
        }
    }
    
    private func configureOverlayPositioningIfNeeded() {
        guard overlayTopConstraint?.isActive != true,
              overlayCenterXConstraint?.isActive != true else {
            return
        }
        
        NSLayoutConstraint.deactivate([overlayTopConstraint, overlayCenterXConstraint].compactMap { $0 })
        let topConstraint = overlayContentView.topAnchor.constraint(
            equalTo: addressBar.bottomAnchor,
            constant: UX.overlayTopSpacing
        )
        let centerXConstraint = overlayContentView.centerXAnchor.constraint(equalTo: addressBar.centerXAnchor)
        NSLayoutConstraint.activate([topConstraint, centerXConstraint])
        overlayTopConstraint = topConstraint
        overlayCenterXConstraint = centerXConstraint
    }
    
    // MARK: - Address Bar
    
    func setAddressBarText(
        _ text: String?,
        locationText: String?,
        locationTitle: String?,
        showsBarMenu: Bool,
        isErrorPage: Bool
    ) {
        addressBar.setText(
            text,
            locationText: locationText,
            locationTitle: locationTitle,
            showsBarMenu: showsBarMenu,
            isErrorPage: isErrorPage
        )
        updateToolbarText()
    }
    
    func resetAddressBarEditing() {
        _ = addressBar.resignFirstResponder()
        addressBar.clearAutocomplete()
        addressBar.setPreservesAutocompleteAfterResign(false)
        addressBar.setEditingState(.inactive)
    }
    
    // MARK: - Toolbar Updates
    
    func updateNavigation(canGoBack: Bool, canGoForward: Bool, canShare: Bool) {
        topToolbar.updateNavigation(canGoBack: canGoBack, canGoForward: canGoForward, canShare: canShare)
        bottomToolbar.updateNavigation(canGoBack: canGoBack, canGoForward: canGoForward, canShare: canShare)
    }
    
    func updatePageActions(canUsePageTools: Bool, canShowReader: Bool, isBookmarked: Bool) {
        topToolbar.updatePageActions(
            canUsePageTools: canUsePageTools,
            canShowReader: canShowReader,
            isBookmarked: isBookmarked
        )
        bottomToolbar.updatePageActions(
            canUsePageTools: canUsePageTools,
            canShowReader: canShowReader,
            isBookmarked: isBookmarked
        )
    }
    
    func configureNavigationMenus(
        itemsProvider: @escaping (ToolbarButtonMenus.NavigationDirection) -> [GeckoSessionHistoryItem],
        onSelect: @escaping (ToolbarButtonMenus.NavigationDirection, Int) -> Void
    ) {
        topToolbar.configureNavigationMenus(itemsProvider: itemsProvider, onSelect: onSelect)
        bottomToolbar.configureNavigationMenus(itemsProvider: itemsProvider, onSelect: onSelect)
    }
    
    func configureRecentlyClosedTabsMenu(
        isAvailable: @escaping () -> Bool,
        itemsProvider: @escaping () -> [TabManagementStore.RecentlyClosedTabSnapshot],
        onSelect: @escaping (UUID) -> Void
    ) {
        topToolbar.configureRecentlyClosedTabsMenu(
            isAvailable: isAvailable,
            itemsProvider: itemsProvider,
            onSelect: onSelect
        )
        bottomToolbar.configureRecentlyClosedTabsMenu(
            isAvailable: isAvailable,
            itemsProvider: itemsProvider,
            onSelect: onSelect
        )
    }
    
    func configureLibraryMenus(onSelect: @escaping (LibrarySection) -> Void) {
        topToolbar.configureLibraryMenus(onSelect: onSelect)
        bottomToolbar.configureLibraryMenus(onSelect: onSelect)
    }
    
    func configureTabOverviewMenus(
        tabCountProvider: @escaping () -> Int,
        onCloseAllTabs: @escaping () -> Void,
        onCloseTab: @escaping () -> Void,
        onNewPrivateTab: @escaping () -> Void,
        onNewTab: @escaping () -> Void
    ) {
        topToolbar.configureTabOverviewMenus(
            tabCountProvider: tabCountProvider,
            onCloseAllTabs: onCloseAllTabs,
            onCloseTab: onCloseTab,
            onNewPrivateTab: onNewPrivateTab,
            onNewTab: onNewTab
        )
        bottomToolbar.configureTabOverviewMenus(
            tabCountProvider: tabCountProvider,
            onCloseAllTabs: onCloseAllTabs,
            onCloseTab: onCloseTab,
            onNewPrivateTab: onNewPrivateTab,
            onNewTab: onNewTab
        )
    }
    
    func updateDownload(_ summary: DownloadStoreSummary) {
        bottomToolbar.updateDownload(summary)
        topToolbar.updateDownload(summary)
    }
    
    func setMenuButtonIndicatesUpdate(_ hasUpdate: Bool) {
        topToolbar.setMenuButtonIndicatesUpdate(hasUpdate)
        bottomToolbar.setMenuButtonIndicatesUpdate(hasUpdate)
    }
    
    func syncSidebarButton(splitViewController: UISplitViewController?) {
        topToolbar.syncSidebarButton(splitViewController: splitViewController)
    }
    
    // MARK: - Action Wiring
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        return acceptsMinimizedToolbarTap
    }
    
    private var acceptsMinimizedToolbarTap: Bool {
        return isToolbarMinimized && state?.presentation == .browsing && state?.search == .inactive
    }
    
    private func minimizedToolbar(near point: CGPoint, with event: UIEvent?) -> UIView? {
        guard acceptsMinimizedToolbarTap, let mode = state?.mode else {
            return nil
        }
        
        let isOnActionBar = !actionBar.isHidden
        && actionBar.point(inside: actionBar.convert(point, from: self), with: event)
        guard !isOnActionBar else {
            return nil
        }
        
        let toolbar = mode == .phone ? bottomToolbar as UIView : topToolbar
        let isNearToolbar: Bool
        switch mode {
        case .phone:
            isNearToolbar = point.y >= toolbar.frame.minY - UX.minimizedToolbarTouchMargin
        case .compact:
            isNearToolbar = point.y <= toolbar.frame.maxY + UX.minimizedToolbarTouchMargin
        case .pad:
            isNearToolbar = toolbar.point(inside: toolbar.convert(point, from: self), with: event)
        }
        return isNearToolbar && !toolbar.isHidden ? toolbar : nil
    }
    
    private func configureToolbarActions() {
        for toolbar in [topToolbar as UIView, bottomToolbar] {
            let tapGesture = UITapGestureRecognizer(target: self, action: #selector(expandToolbar))
            tapGesture.delegate = self
            toolbar.addGestureRecognizer(tapGesture)
        }
        
        topToolbar.onSidebar = { [weak self] in self?.onSidebar?() }
        topToolbar.onItem = { [weak self] item in self?.performToolbarItem(item) }
        bottomToolbar.onItem = { [weak self] item in self?.performToolbarItem(item) }
        
        actionBar.onPageZoomOut = { [weak self] in self?.onPageZoomOut?() }
        actionBar.onPageZoomIn = { [weak self] in self?.onPageZoomIn?() }
        actionBar.onPageZoomReset = { [weak self] in self?.onPageZoomReset?() }
        actionBar.onFindInPage = { [weak self] query, backwards in
            return await self?.onFindInPage?(query, backwards)
        }
        actionBar.onClearFindInPage = { [weak self] in self?.onClearFindInPage?() }
        actionBar.onClose = { [weak self] in self?.dismissActionBar(animated: true) }
        actionBar.onKeyboardDismissal = { [weak self] in self?.onKeyboardDismissal?() }
    }
    
    @objc private func expandToolbar() {
        onToolbarExpansionRequested?()
    }
    
    private func performToolbarItem(_ item: ToolbarItem) {
        switch item {
        case .back: onBack?()
        case .forward: onForward?()
        case .share: onShare?()
        case .library: onLibrary?()
        case .tabOverview: onTabOverview?()
        case .newTab: onNewTab?()
        case .history: onHistory?()
        case .bookmarks: onBookmarks?()
        case .addBookmark: onAddBookmark?()
        case .downloads: onDownloads?()
        case .settings: onSettings?()
        case .reader: onShowReader?()
        case .findInPage: onShowFindInPage?()
        case .pageZoom: onShowPageZoom?()
        case .hideToolbar: onHideToolbar?()
        }
    }
    
    // MARK: - Transitions
    
    func bottomToolbarTransitionView() -> UIView? {
        return bottomToolbar.snapshotView(afterScreenUpdates: false)
    }
    
    func bottomToolbarTransitionFrame(in view: UIView) -> CGRect {
        return bottomToolbar.convert(bottomToolbar.bounds, to: view)
    }
    
    func topToolbarTransitionView() -> UIView? {
        return topToolbar.snapshotView(afterScreenUpdates: false)
    }
    
    func topToolbarTransitionFrame(in view: UIView) -> CGRect {
        return topToolbar.convert(topToolbar.bounds, to: view)
    }
    
    func setToolbarTransition(
        topOffset: CGFloat,
        bottomOffset: CGFloat,
        topBackdropOffset: CGFloat,
        bottomBackdropOffset: CGFloat,
        tabBarCollapseOffset: CGFloat,
        collapseProgress: CGFloat,
        appearance: MinimizationAppearance,
        isMinimized: Bool,
        isBottomToolbarCollapsed: Bool
    ) {
        let topTranslation = squishesTopToolbar ? 0 : topOffset
        let topBackgroundOffset = squishesTopToolbar ? -topOffset : topOffset - topBackdropOffset
        topToolbar.transform = CGAffineTransform(translationX: 0, y: topTranslation)
        topToolbar.setBackgroundCollapseOffset(tabBarCollapseOffset + topBackgroundOffset)
        bottomToolbar.setBackgroundOffset(bottomBackdropOffset - bottomOffset)
        tabBar.transform = CGAffineTransform(translationX: 0, y: state?.mode == .pad ? topTranslation : 0)
        bottomToolbar.transform = CGAffineTransform(translationX: 0, y: bottomOffset)
        actionBar.transform = actionBarKeyboardBottomConstraint == nil
        ? CGAffineTransform(translationX: 0, y: bottomOffset)
        : .identity
        let previousProgress = toolbarCollapseProgress
        toolbarCollapseProgress = collapseProgress
        isToolbarMinimized = isMinimized
        toolbarTextMinimizationProgress = appearance.textMinimizationProgress
        let didChangeCollapsedState = (previousProgress == 1) != (collapseProgress == 1)
        if didChangeCollapsedState {
            onDragExclusionAreaChange?()
        }
        
        bottomToolbar.setContentAlpha(isBottomToolbarCollapsed ? 0 : 1)
        guard squishesTopToolbar else {
            let tabBarAlpha = 1 - tabBarCollapseOffset / max(tabBar.bounds.height, 1)
            let addressBarSquishProgress = state?.mode == .compact ? appearance.textMinimizationProgress : 0
            tabBar.setCollapseOffset(tabBarCollapseOffset, alpha: tabBarAlpha)
            topToolbar.setSquish(factor: 1, anchorY: 0, buttonsAlpha: appearance.buttonAlpha)
            addressBar.setMinimizationAppearance(
                buttonAlpha: appearance.buttonAlpha,
                backgroundAlpha: appearance.backgroundAlpha
            )
            updateAddressBarSquish(progress: addressBarSquishProgress)
            updateToolbarTextTransition(textMinimizationProgress: appearance.textMinimizationProgress)
            return
        }
        
        let squishFactor = 1 - collapseProgress
        let contentAlpha = squishedContentAlpha(for: squishFactor)
        toolbarSquishFactor = squishFactor
        tabBar.setCollapseOffset(tabBarCollapseOffset, alpha: contentAlpha)
        topToolbar.setSquish(
            factor: squishFactor,
            anchorY: UX.minimizedToolbarContentHeight / 2,
            buttonsAlpha: contentAlpha
        )
        addressBar.setMinimizationAppearance(
            buttonAlpha: contentAlpha,
            backgroundAlpha: min(max(2 * (squishFactor - 0.5), 0), 1)
        )
        updateSquishedTitle(squishFactor: squishFactor)
    }
    
    func setChromeTransition(topAlpha: CGFloat, bottomAlpha: CGFloat, bottomTranslationY: CGFloat = 0) {
        topToolbar.alpha = topAlpha
        bottomToolbar.alpha = bottomAlpha
        bottomToolbar.transform = CGAffineTransform(translationX: 0, y: bottomTranslationY)
        actionBar.transform = actionBarKeyboardBottomConstraint == nil
        ? CGAffineTransform(translationX: 0, y: bottomTranslationY)
        : .identity
    }
    
    func setBottomToolbarHidden(_ hidden: Bool) {
        bottomToolbar.isHidden = hidden
    }
    
    func sidebarButtonFrame(in view: UIView) -> CGRect {
        return topToolbar.sidebarButtonFrame(in: view)
    }
    
    func setSidebarButtonTransition(alpha: CGFloat, hidden: Bool) {
        topToolbar.setSidebarButtonTransition(alpha: alpha, hidden: hidden)
    }
    
    private func updateToolbarText() {
        guard squishesTopToolbar else {
            updateToolbarTextTransition(textMinimizationProgress: toolbarTextMinimizationProgress)
            return
        }
        updateSquishedTitle(squishFactor: toolbarSquishFactor)
    }
    
    private func updateAddressBarSquish(progress: CGFloat) {
        let backgroundFrame = addressBar.backgroundFrame(in: self)
        guard progress > 0, let font = addressBar.toolbarTextPresentation(in: self)?.font else {
            addressBar.setSquish(scale: 1, centerY: backgroundFrame.midY, in: self)
            return
        }
        let center = minimizedPosition(of: CGPoint(x: backgroundFrame.midX, y: backgroundFrame.midY), progress: progress)
        let scale = 1 + (minimizedTextScale(for: font) - 1) * progress
        addressBar.setSquish(scale: scale, centerY: center.y, in: self)
    }
    
    private func updateToolbarTextTransition(textMinimizationProgress: CGFloat) {
        guard toolbarCollapseProgress > 0,
              let state,
              state.presentation == .browsing,
              state.search == .inactive,
              let presentation = addressBar.toolbarTextPresentation(in: self) else {
            toolbarTextLabel.isHidden = true
            addressBar.setDisplayTextAlpha(1)
            return
        }
        addressBar.setDisplayTextAlpha(0)
        let toolbar = state.mode == .phone ? bottomToolbar as UIView : topToolbar
        let scale = 1 + (minimizedTextScale(for: presentation.font) - 1) * textMinimizationProgress
        let center = CGPoint(x: presentation.frame.midX, y: presentation.frame.midY)
        toolbarTextLabel.font = presentation.font
        toolbarTextLabel.attributedText = presentation.text
        toolbarTextLabel.bounds = CGRect(x: 0, y: 0, width: presentation.frame.width, height: presentation.font.lineHeight)
        toolbarTextLabel.center = minimizedPosition(of: center, progress: textMinimizationProgress)
        toolbarTextLabel.transform = CGAffineTransform(scaleX: scale, y: scale)
        toolbarTextLabel.alpha = toolbar.alpha
        toolbarTextLabel.isHidden = toolbar.isHidden
    }
    
    private func minimizedTextScale(for font: UIFont) -> CGFloat {
        return UIFont.preferredFont(forTextStyle: .caption1).pointSize / font.pointSize
    }
    
    private func minimizedPosition(of center: CGPoint, progress: CGFloat) -> CGPoint {
        guard let state, toolbarCollapseProgress > 0 else {
            return center
        }
        let isBottom = state.mode == .phone
        let toolbarOffset = (isBottom ? bottomToolbar : topToolbar as UIView).transform.ty
        let minimizedOffset = toolbarOffset / toolbarCollapseProgress
        let minimizedCenter = CGPoint(
            x: bounds.midX,
            y: isBottom
            ? bounds.maxY - safeAreaInsets.bottom - UX.minimizedToolbarContentHeight / 2
            : state.topInset + UX.minimizedToolbarContentHeight / 2
        )
        return CGPoint(
            x: center.x + (minimizedCenter.x - center.x) * progress,
            y: center.y + (minimizedCenter.y - minimizedOffset - center.y + toolbarOffset) * progress
        )
    }
    
    private func updateSquishedTitle(squishFactor: CGFloat) {
        guard squishFactor < 1,
              let state,
              state.presentation == .browsing,
              state.search == .inactive,
              let presentation = addressBar.toolbarTextPresentation(in: self) else {
            toolbarTextLabel.isHidden = true
            addressBar.setDisplayTextAlpha(1)
            return
        }
        addressBar.setDisplayTextAlpha(squishedContentAlpha(for: squishFactor))
        let squishedScale = UX.minimizedTextFontSize / presentation.font.pointSize
        let scale = squishedScale * topToolbar.squishScale(factor: squishFactor) / topToolbar.squishScale(factor: 0)
        let anchorY = UX.minimizedToolbarContentHeight / 2
        toolbarTextLabel.font = presentation.font
        toolbarTextLabel.attributedText = presentation.text
        toolbarTextLabel.bounds = CGRect(x: 0, y: 0, width: presentation.frame.width, height: presentation.font.lineHeight)
        toolbarTextLabel.center = topToolbar.pointMovingWithSquish(
            CGPoint(x: bounds.midX, y: state.topInset + anchorY),
            factor: squishFactor,
            anchorY: anchorY,
            in: self
        )
        toolbarTextLabel.transform = CGAffineTransform(scaleX: scale, y: scale)
        toolbarTextLabel.alpha = min(max(1.5 - 2 * squishFactor, 0), 1)
        toolbarTextLabel.isHidden = topToolbar.isHidden
    }
    
    private func squishedContentAlpha(for squishFactor: CGFloat) -> CGFloat {
        return min(max(3 * squishFactor - 2, 0), 1)
    }
    
    // MARK: - View Setup
    
    private func configureAppearance() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
    }
    
    private func configureHierarchy() {
        addSubview(topToolbar)
        addSubview(tabBar)
        addSubview(tabBarDropExpansionView)
        addSubview(bottomToolbar)
        addSubview(toolbarTextLabel)
        addSubview(overlayDismissView)
        addSubview(overlayContentView)
        addSubview(pageZoomDismissView)
        addSubview(actionBar)
        addSubview(tabBarHoverPreview)
        tabBar.hoverPreview = tabBarHoverPreview
    }
    
    private func configureConstraints() {
        overlayWidthConstraint = overlayContentView.widthAnchor.constraint(equalToConstant: 0)
        overlayHeightConstraint = overlayContentView.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            topToolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
            topToolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
            topToolbar.topAnchor.constraint(equalTo: topAnchor),
            
            tabBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            tabBar.topAnchor.constraint(equalTo: topToolbar.bottomAnchor),
            
            tabBarDropExpansionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabBarDropExpansionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            tabBarDropExpansionView.topAnchor.constraint(equalTo: topToolbar.bottomAnchor),
            tabBarDropExpansionView.heightAnchor.constraint(equalToConstant: tabBar.standardHeight),
            
            bottomToolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomToolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomToolbar.bottomAnchor.constraint(equalTo: bottomAnchor),
            
            overlayDismissView.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            overlayDismissView.leadingAnchor.constraint(equalTo: leadingAnchor),
            overlayDismissView.trailingAnchor.constraint(equalTo: trailingAnchor),
            overlayDismissView.bottomAnchor.constraint(equalTo: bottomToolbar.topAnchor),
            
            overlayWidthConstraint,
            overlayHeightConstraint,
            
            pageZoomDismissView.topAnchor.constraint(equalTo: topAnchor),
            pageZoomDismissView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pageZoomDismissView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pageZoomDismissView.bottomAnchor.constraint(equalTo: bottomAnchor),
            
            actionBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            actionBar.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        topToolbar.extendBackground(to: tabBar.bottomAnchor)
        bottomToolbar.configureTopAnchor(to: safeAreaLayoutGuide.bottomAnchor)
    }
    
    private func configureOverlayDismissGesture() {
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(overlayDismissViewTapped))
        overlayDismissView.addGestureRecognizer(tapGesture)
    }
    
    private func setOverlayDismissViewVisible(_ visible: Bool) {
        overlayDismissView.isHidden = !visible
    }
    
    @objc private func overlayDismissViewTapped() {
        onOverlayDismiss?()
    }
    
    @objc private func pageZoomOutsideTapped() {
        dismissActionBar(animated: true)
    }
    
    // MARK: - State Resolution
    
    private func attachAddressBar(for mode: BrowserChromeMode) {
        topToolbar.detachAddressBar()
        bottomToolbar.detachAddressBar()
        switch mode {
        case .phone:
            bottomToolbar.attachAddressBar(addressBar)
        case .compact, .pad:
            topToolbar.attachAddressBar(addressBar)
        }
    }
    
    private func attachActionBar(for mode: BrowserChromeMode) {
        NSLayoutConstraint.deactivate([
            actionBarTopConstraint,
            actionBarBottomConstraint,
            actionBarKeyboardBottomConstraint,
        ].compactMap { $0 })
        actionBarKeyboardBottomConstraint = nil
        switch mode {
        case .pad:
            let constraint = actionBar.bottomAnchor.constraint(
                equalTo: bottomAnchor,
                constant: -UX.actionBarSpacing
            )
            constraint.isActive = true
            actionBarBottomConstraint = constraint
            actionBarTopConstraint = nil
        case .phone, .compact:
            let constraint = actionBar.bottomAnchor.constraint(
                equalTo: bottomToolbar.topAnchor,
                constant: -UX.actionBarSpacing
            )
            constraint.isActive = true
            actionBarBottomConstraint = constraint
            actionBarTopConstraint = nil
        }
        
        if actionBarDockOffset != 0 {
            actionBarBottomConstraint?.isActive = false
            actionBarKeyboardBottomConstraint = actionBar.bottomAnchor.constraint(
                equalTo: bottomAnchor,
                constant: actionBarDockOffset
            )
            actionBarKeyboardBottomConstraint?.isActive = true
        }
    }
    
    private func showActionBar(animated: Bool) {
        actionBar.isHidden = false
        let animations = {
            self.actionBar.alpha = 1
        }
        
        guard animated else {
            animations()
            return
        }
        
        UIView.animate(withDuration: UX.actionBarFadeDuration, animations: animations)
    }
    
    private func resolvedTopState(for state: State) -> TopToolbar.LayoutState {
        switch state.mode {
        case .phone: return .hidden
        case .compact: return .compact
        case .pad: return .standard
        }
    }
    
    private func resolvedBottomState(for state: State) -> BottomToolbar.LayoutState {
        switch state.mode {
        case .pad:
            return .hidden
        case .compact:
            return .compact
        case .phone:
            switch state.search {
            case .inactive, .focused, .scrollingEmbeddedSuggestions: return .standard
            case .scrollingDetachedSuggestions: return .hidden
            }
        }
    }
}
