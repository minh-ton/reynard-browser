//
//  BottomToolbar.swift
//  Reynard
//
//  Created by Minh Ton on 10/6/26.
//

import GeckoView
import UIKit

final class BottomToolbar: UIView {
    private enum UX {
        static let bottomToolbarStandardContentHeight: CGFloat = 94
        static let bottomToolbarCompactContentHeight: CGFloat = 44
        static let bottomToolbarFloatingCompactContentHeight: CGFloat = 56
        static let bottomToolbarButtonStackHeight: CGFloat = 30
        static let bottomToolbarButtonStackBottomInset: CGFloat = 5
        static let addressBarHorizontalInset: CGFloat = 12
        static let addressBarTopInset: CGFloat = 8
        static let bottomToolbarButtonStackHorizontalInset: CGFloat = 24
        static let bottomToolbarButtonStackTopSpacing: CGFloat = 7
        static let bottomToolbarButtonSpacing: CGFloat = 8
        static let backgroundViewHorizontalExtension: CGFloat = 16
        static let addressBarDockedVerticalAdjustment: CGFloat = 36
        static let floatingAddressBarDockedVerticalAdjustment: CGFloat = 4
        static let floatingPillSize: CGFloat = 44
        static let floatingHorizontalInset: CGFloat = 14
        static let floatingItemSpacing: CGFloat = 8
        static let floatingPillTopInset: CGFloat = 4
        static let floatingMoreSymbolPointSize: CGFloat = 19
        static let floatingMoreBadgeSize: CGFloat = 7
        static let floatingSwipeFadeDuration: TimeInterval = 0.16
        static let floatingFallbackShadowOpacity: Float = 0.16
        static let floatingFallbackShadowRadius: CGFloat = 10
        static let floatingFallbackShadowOffset = CGSize(width: 0, height: 2)
        static let keyboardDockedBlurTopExtension: CGFloat = 24
        static let borderWidth: CGFloat = 0.5
        static let menuRestoreDelay: TimeInterval = 1
        static let menuSwapDuration: TimeInterval = 0.3
    }
    
    enum LayoutState: Equatable {
        case hidden
        case collapsed // visually hidden but still takes up space
        case standard
        case compact
        case floatingCompact(isSearchFocused: Bool)
    }
    
    var onItem: ((ToolbarItem) -> Void)?
    
    private let contentView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .clear
        return view
    }()
    
    private let backgroundView: UIVisualEffectView = {
        let effect: UIVisualEffect
        if #available(iOS 26.0, *) {
            effect = UIGlassEffect.nonAdaptive(style: .regular)
        } else {
            effect = UIBlurEffect(style: .systemChromeMaterial)
        }
        let view = UIVisualEffectView(effect: effect)
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    private let backgroundTopBorderView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = UIColor.separator.withAlphaComponent(0.2)
        if #available(iOS 26.0, *) {
            view.isHidden = true
        }
        return view
    }()
    
    private let keyboardDockedBlurView: UIView = {
        let view = VariableBlurView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.direction = .up
        view.isHidden = true
        return view
    }()
    
    private var itemButtons: [ToolbarItem: ToolbarButton] = [:]
    private var arrangedItems: [ToolbarItem] = []
    private var downloadSummary: DownloadStoreSummary?
    private var pendingMenuRestore: DispatchWorkItem?
    private let buttonMenus = ToolbarButtonMenus()
    
    private lazy var buttons: UIStackView = {
        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.alignment = .center
        stack.spacing = UX.bottomToolbarButtonSpacing
        return stack
    }()
    
    private var topConstraint: NSLayoutConstraint!
    private var contentHeightConstraint: NSLayoutConstraint!
    private var standardButtonsBottomConstraint: NSLayoutConstraint!
    private var compactButtonsTopConstraint: NSLayoutConstraint!
    private var addressBarConstraints: [NSLayoutConstraint] = []
    private var addressBarTopConstraint: NSLayoutConstraint?
    private weak var addressBar: AddressBar?
    
    private var layoutState: LayoutState = .standard
    private var hidesButtons = false
    private var addressBarDockOffset: CGFloat = 0
    private var floatingCanGoForward = false
    private var floatingCanShare = false
    private var floatingCanUsePageTools = false
    private var floatingCanShowReader = false
    private var floatingIsPageBookmarked = false
    private var floatingHasUpdate = false
    private var floatingSideTransitionAlpha: CGFloat = 1
    private var floatingSideHiddenForSwipe = false
    private var floatingAddressBarUsesFullWidth = false
    
    private var isFloatingCompact: Bool {
        if case .floatingCompact = layoutState {
            return true
        }
        return false
    }
    
    private var isFloatingSearchFocused: Bool {
        if case .floatingCompact(let isFocused) = layoutState {
            return isFocused
        }
        return false
    }
    
    var expandedContentHeight: CGFloat {
        return isFloatingCompact
        ? UX.bottomToolbarFloatingCompactContentHeight
        : UX.bottomToolbarStandardContentHeight
    }
    
    private let floatingGlassContainer: UIView = {
        let view: UIView
        if #available(iOS 26.0, *) {
            let effect = UIGlassContainerEffect()
            effect.spacing = UX.floatingItemSpacing
            view = UIVisualEffectView(effect: effect)
        } else {
            view = UIView()
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        view.clipsToBounds = false
        view.isHidden = true
        return view
    }()
    
    private var floatingHostView: UIView {
        return (floatingGlassContainer as? UIVisualEffectView)?.contentView ?? floatingGlassContainer
    }
    
    private lazy var floatingBackPillPair = Self.makeFloatingCircularPill()
    private lazy var floatingMorePillPair = Self.makeFloatingCircularPill()
    private var floatingBackPill: UIView { floatingBackPillPair.container }
    private var floatingMorePill: UIView { floatingMorePillPair.container }
    
    private lazy var floatingBackButton = ToolbarButton(
        buttonType: .item(.back),
        target: self,
        action: #selector(itemTapped(_:))
    )
    
    private lazy var floatingMoreButton: UIButton = {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.tintColor = .label
        button.setImage(UIImage(named: "reynard.ellipsis"), for: .normal)
        button.setPreferredSymbolConfiguration(
            UIImage.SymbolConfiguration(pointSize: UX.floatingMoreSymbolPointSize, weight: .regular),
            forImageIn: .normal
        )
        button.accessibilityLabel = ToolbarItem.library.title
        if #available(iOS 13.4, *) {
            button.isPointerInteractionEnabled = true
        }
        if #available(iOS 14.0, *) {
            button.showsMenuAsPrimaryAction = true
        } else {
            button.addTarget(self, action: #selector(floatingMoreFallbackTapped), for: .touchUpInside)
        }
        return button
    }()
    
    private let floatingMoreUpdateBadge: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .systemRed
        view.layer.cornerRadius = UX.floatingMoreBadgeSize / 2
        view.isUserInteractionEnabled = false
        view.isHidden = true
        return view
    }()
    
    private static func makeFloatingCircularPill() -> (container: UIView, effectView: UIVisualEffectView) {
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.backgroundColor = .clear
        container.clipsToBounds = false
        
        let effectView: UIVisualEffectView
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect(style: .regular)
            effect.isInteractive = true
            effectView = UIVisualEffectView(effect: effect)
            effectView.cornerConfiguration = .capsule()
            effectView.contentView.backgroundColor = .clear
        } else {
            effectView = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
            effectView.contentView.backgroundColor = UIColor { traitCollection in
                let backgroundColor: UIColor = traitCollection.userInterfaceStyle == .dark
                ? UIColor.secondarySystemBackground.withAlphaComponent(0.22)
                : UIColor.systemBackground.withAlphaComponent(0.32)
                return backgroundColor.resolvedColor(with: traitCollection)
            }
            effectView.layer.cornerCurve = .continuous
            effectView.layer.cornerRadius = UX.floatingPillSize / 2
            effectView.layer.borderWidth = UX.borderWidth
            effectView.layer.borderColor = Self.floatingPillBorderColor(for: effectView.traitCollection)
            effectView.clipsToBounds = true
            container.layer.shadowColor = UIColor.black.cgColor
            container.layer.shadowOpacity = UX.floatingFallbackShadowOpacity
            container.layer.shadowRadius = UX.floatingFallbackShadowRadius
            container.layer.shadowOffset = UX.floatingFallbackShadowOffset
        }
        effectView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(effectView)
        NSLayoutConstraint.activate([
            effectView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            effectView.topAnchor.constraint(equalTo: container.topAnchor),
            effectView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return (container, effectView)
    }
    
    private func addressBarTopConstant(for dockOffset: CGFloat) -> CGFloat {
        if isFloatingCompact {
            let dockedAdjustment = dockOffset == 0 ? 0 : UX.floatingAddressBarDockedVerticalAdjustment
            return UX.floatingPillTopInset + dockOffset + dockedAdjustment
        }
        let dockedAdjustment = dockOffset == 0 ? 0 : UX.addressBarDockedVerticalAdjustment
        return UX.addressBarTopInset + dockOffset + dockedAdjustment
    }
    
    // MARK: - Lifecycle
    
    init() {
        super.init(frame: .zero)
        configureAppearance()
        configureHierarchy()
        configureConstraints()
        configureObservers()
        configureInitialState()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Layout
    
    private static func floatingPillBorderColor(for traitCollection: UITraitCollection) -> CGColor {
        let color = UIColor { traits in
            traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.14)
            : UIColor.black.withAlphaComponent(0.08)
        }
        return color.resolvedColor(with: traitCollection).cgColor
    }
    
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else {
            return
        }
        if #unavailable(iOS 26.0) {
            let borderColor = Self.floatingPillBorderColor(for: traitCollection)
            floatingBackPillPair.effectView.layer.borderColor = borderColor
            floatingMorePillPair.effectView.layer.borderColor = borderColor
        }
    }
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hitView = super.hitTest(point, with: event)
        guard isFloatingCompact else {
            return hitView
        }
        if hitView === self || hitView === contentView || hitView === floatingGlassContainer || hitView === floatingHostView {
            return nil
        }
        return hitView
    }
    
    func configureTopAnchor(to safeAreaBottomAnchor: NSLayoutYAxisAnchor) {
        topConstraint = topAnchor.constraint(equalTo: safeAreaBottomAnchor, constant: -UX.bottomToolbarStandardContentHeight)
        topConstraint.isActive = true
    }
    
    func attachAddressBar(_ addressBar: AddressBar) {
        self.addressBar = addressBar
        updateAddressBarAttachmentAndConstraints()
    }
    
    func detachAddressBar() {
        NSLayoutConstraint.deactivate(addressBarConstraints)
        addressBarConstraints.removeAll()
        addressBarTopConstraint = nil
        addressBar = nil
    }
    
    private func updateAddressBarAttachmentAndConstraints() {
        guard let addressBar else {
            return
        }
        let targetHost = isFloatingCompact ? floatingHostView : contentView
        let usesFullWidth = !isFloatingCompact || isFloatingSearchFocused || addressBarDockOffset != 0
        let hostChanged = addressBar.superview !== targetHost
        let layoutChanged = hostChanged || usesFullWidth != floatingAddressBarUsesFullWidth || addressBarConstraints.isEmpty
        
        if hostChanged {
            NSLayoutConstraint.deactivate(addressBarConstraints)
            addressBarConstraints.removeAll()
            addressBarTopConstraint = nil
            addressBar.removeFromSuperview()
            targetHost.addSubview(addressBar)
        }
        
        if layoutChanged {
            NSLayoutConstraint.deactivate(addressBarConstraints)
            let topConstraint = addressBar.topAnchor.constraint(
                equalTo: targetHost.topAnchor,
                constant: addressBarTopConstant(for: addressBarDockOffset)
            )
            addressBarTopConstraint = topConstraint
            if !isFloatingCompact {
                addressBarConstraints = [
                    addressBar.leadingAnchor.constraint(equalTo: targetHost.leadingAnchor, constant: UX.addressBarHorizontalInset),
                    addressBar.trailingAnchor.constraint(equalTo: targetHost.trailingAnchor, constant: -UX.addressBarHorizontalInset),
                    topConstraint,
                ]
            } else if usesFullWidth {
                addressBarConstraints = [
                    addressBar.leadingAnchor.constraint(equalTo: targetHost.leadingAnchor, constant: UX.addressBarHorizontalInset),
                    addressBar.trailingAnchor.constraint(equalTo: targetHost.trailingAnchor, constant: -UX.addressBarHorizontalInset),
                    topConstraint,
                ]
            } else {
                addressBarConstraints = [
                    addressBar.leadingAnchor.constraint(equalTo: floatingBackPill.trailingAnchor, constant: UX.floatingItemSpacing),
                    addressBar.trailingAnchor.constraint(equalTo: floatingMorePill.leadingAnchor, constant: -UX.floatingItemSpacing),
                    topConstraint,
                ]
            }
            floatingAddressBarUsesFullWidth = usesFullWidth
            NSLayoutConstraint.activate(addressBarConstraints)
        } else {
            addressBarTopConstraint?.constant = addressBarTopConstant(for: addressBarDockOffset)
        }
    }
    
    func hitTestAddressBar(at point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden,
              isUserInteractionEnabled,
              alpha > 0.01,
              let addressBar,
              let addressBarHost = addressBar.superview,
              !addressBarHost.isHidden,
              addressBarHost.isUserInteractionEnabled,
              addressBarHost.alpha > 0.01 else {
            return nil
        }
        return addressBar.hitTest(addressBar.convert(point, from: self), with: event)
    }
    
    func sharePopoverSourceView() -> UIView {
        return isFloatingCompact ? floatingMoreButton : button(for: .share)
    }
    
    func apply(state: LayoutState, hidesButtons: Bool) {
        layoutState = state
        self.hidesButtons = hidesButtons
        let contentHeight: CGFloat
        switch state {
        case .hidden, .standard:
            contentHeight = UX.bottomToolbarStandardContentHeight
        case .collapsed, .compact:
            contentHeight = UX.bottomToolbarCompactContentHeight
        case .floatingCompact:
            contentHeight = UX.bottomToolbarFloatingCompactContentHeight
        }
        
        UIView.performWithoutAnimation {
            topConstraint.constant = -contentHeight
            contentHeightConstraint.constant = contentHeight
            isHidden = state == .hidden || state == .collapsed
            
            let isFloating = isFloatingCompact
            let isCompact = state == .compact || state == .collapsed
            backgroundView.isHidden = isFloating
            if #available(iOS 26.0, *) {
                backgroundTopBorderView.isHidden = true
            } else {
                backgroundTopBorderView.isHidden = isFloating
            }
            buttons.isHidden = isFloating
            floatingGlassContainer.isHidden = !isFloating
            contentView.isHidden = isFloating
            
            standardButtonsBottomConstraint?.isActive = !isCompact
            compactButtonsTopConstraint.isActive = isCompact
            buttons.alpha = hidesButtons ? 0 : 1
            buttons.isUserInteractionEnabled = !hidesButtons
            updateAddressBarAttachmentAndConstraints()
            updateFloatingSideButtonsVisibility()
            layoutIfNeeded()
        }
    }
    
    // MARK: - Updates
    
    func updateNavigation(canGoBack: Bool, canGoForward: Bool, canShare: Bool) {
        button(for: .back).isEnabled = canGoBack
        floatingBackButton.isEnabled = canGoBack
        button(for: .forward).isEnabled = canGoForward
        button(for: .share).isEnabled = canShare
        floatingCanGoForward = canGoForward
        floatingCanShare = canShare
        rebuildFloatingMoreMenu()
    }
    
    func updatePageActions(canUsePageTools: Bool, canShowReader: Bool) {
        button(for: .findInPage).isEnabled = canUsePageTools
        button(for: .pageZoom).isEnabled = canUsePageTools
        button(for: .reader).isEnabled = canShowReader
        button(for: .addBookmark).isEnabled = canUsePageTools
        floatingCanUsePageTools = canUsePageTools
        floatingCanShowReader = canShowReader
        rebuildFloatingMoreMenu()
    }
    
    func setPageBookmarked(_ isBookmarked: Bool) {
        button(for: .addBookmark).setImage(
            isBookmarked ? UIImage(named: "reynard.bookmark.fill") : UIImage(named: "reynard.bookmark"),
            for: .normal
        )
        floatingIsPageBookmarked = isBookmarked
        rebuildFloatingMoreMenu()
    }
    
    func updateDownload(_ summary: DownloadStoreSummary) {
        downloadSummary = summary
        button(for: .downloads).applyDownloadSummary(summary)
        arrangeButtons()
    }
    
    func setMenuButtonIndicatesUpdate(_ hasUpdate: Bool) {
        button(for: .library).setImage(
            hasUpdate ? UIImage(named: "reynard.ellipsis.circle.badge") : UIImage(named: "reynard.ellipsis.circle"),
            for: .normal
        )
        floatingHasUpdate = hasUpdate
        floatingMoreUpdateBadge.isHidden = !hasUpdate
    }
    
    func setAddressBarDockOffset(_ offset: CGFloat) {
        addressBarDockOffset = offset
        updateAddressBarAttachmentAndConstraints()
        updateFloatingSideButtonsVisibility()
        keyboardDockedBlurView.transform = CGAffineTransform(translationX: 0, y: offset)
        keyboardDockedBlurView.isHidden = offset == 0 || isFloatingCompact
    }
    
    func setContentAlpha(_ alpha: CGFloat) {
        contentView.alpha = alpha
        floatingGlassContainer.alpha = alpha
    }
    
    func setFloatingSideButtonsTransition(alpha: CGFloat, scale: CGFloat, translationY: CGFloat) {
        floatingSideTransitionAlpha = alpha
        let transform = CGAffineTransform(translationX: 0, y: translationY).scaledBy(x: scale, y: scale)
        floatingBackPill.transform = transform
        floatingMorePill.transform = transform
        updateFloatingSideButtonsVisibility()
    }
    
    func setFloatingSideButtonsHiddenForSwipe(_ hidden: Bool, animated: Bool) {
        floatingSideHiddenForSwipe = hidden
        let apply = {
            self.updateFloatingSideButtonsVisibility()
        }
        guard animated else {
            apply()
            return
        }
        UIView.animate(
            withDuration: UX.floatingSwipeFadeDuration,
            delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction],
            animations: apply
        )
    }
    
    private func updateFloatingSideButtonsVisibility() {
        let shouldHide = !isFloatingCompact || isFloatingSearchFocused || addressBarDockOffset != 0 || hidesButtons
        let effectiveAlpha = (shouldHide || floatingSideHiddenForSwipe) ? 0 : floatingSideTransitionAlpha
        floatingBackPill.isHidden = shouldHide
        floatingMorePill.isHidden = shouldHide
        floatingBackPill.alpha = effectiveAlpha
        floatingMorePill.alpha = effectiveAlpha
        let interactive = !shouldHide && !floatingSideHiddenForSwipe && effectiveAlpha > 0.05
        floatingBackPill.isUserInteractionEnabled = interactive
        floatingMorePill.isUserInteractionEnabled = interactive
    }
    
    func setBackgroundOffset(_ offset: CGFloat) {
        let transform = CGAffineTransform(translationX: 0, y: offset)
        backgroundView.transform = transform
        backgroundTopBorderView.transform = transform
    }
    
    func configureNavigationMenus(
        itemsProvider: @escaping (ToolbarButtonMenus.NavigationDirection) -> [GeckoSessionHistoryItem],
        onSelect: @escaping (ToolbarButtonMenus.NavigationDirection, Int) -> Void
    ) {
        buttonMenus.installNavigationMenus(
            on: button(for: .back),
            forwardButton: button(for: .forward),
            itemsProvider: itemsProvider,
            onSelect: onSelect
        )
        buttonMenus.installNavigationMenu(
            on: floatingBackButton,
            direction: .back,
            isReversed: true,
            itemsProvider: itemsProvider,
            onSelect: onSelect
        )
    }
    
    func configureRecentlyClosedTabsMenu(
        isAvailable: @escaping () -> Bool,
        itemsProvider: @escaping () -> [TabManagementStore.RecentlyClosedTabSnapshot],
        onSelect: @escaping (UUID) -> Void
    ) {
        buttonMenus.installRecentlyClosedTabsMenu(
            on: button(for: .newTab),
            isAvailable: isAvailable,
            itemsProvider: itemsProvider,
            onSelect: onSelect
        )
    }
    
    func configureLibraryMenus(onSelect: @escaping (LibrarySection) -> Void) {
        buttonMenus.installLibraryMenus(on: [button(for: .library)], onSelect: onSelect)
    }
    
    func configureTabOverviewMenus(
        tabCountProvider: @escaping () -> Int,
        onCloseAllTabs: @escaping () -> Void,
        onCloseTab: @escaping () -> Void,
        onNewPrivateTab: @escaping () -> Void,
        onNewTab: @escaping () -> Void
    ) {
        buttonMenus.installTabOverviewMenus(
            on: [button(for: .tabOverview)],
            tabCountProvider: tabCountProvider,
            onCloseAllTabs: onCloseAllTabs,
            onCloseTab: onCloseTab,
            onNewPrivateTab: onNewPrivateTab,
            onNewTab: onNewTab
        )
    }
    
    // MARK: - Action Wiring
    
    @objc private func itemTapped(_ sender: ToolbarButton) {
        guard case .item(let item) = sender.toolbarButtonType else {
            return
        }
        
        onItem?(item)
    }
    
    @objc private func floatingMoreFallbackTapped() {
        onItem?(.library)
    }
    
    private func rebuildFloatingMoreMenu() {
        guard #available(iOS 14.0, *) else {
            return
        }
        let navigationActions: [UIMenuElement] = [
            UIAction(
                title: ToolbarItem.forward.title,
                image: UIImage(named: ToolbarItem.forward.symbolName),
                attributes: floatingCanGoForward ? [] : .disabled
            ) { [weak self] _ in
                self?.onItem?(.forward)
            },
            UIAction(
                title: ToolbarItem.share.title,
                image: UIImage(named: ToolbarItem.share.symbolName),
                attributes: floatingCanShare ? [] : .disabled
            ) { [weak self] _ in
                self?.onItem?(.share)
            },
        ]
        
        let tabActions: [UIMenuElement] = [
            UIAction(
                title: ToolbarItem.newTab.title,
                image: UIImage(named: ToolbarItem.newTab.symbolName)
            ) { [weak self] _ in
                self?.onItem?(.newTab)
            },
            UIAction(
                title: ToolbarItem.tabOverview.title,
                image: UIImage(named: ToolbarItem.tabOverview.symbolName)
            ) { [weak self] _ in
                self?.onItem?(.tabOverview)
            },
        ]
        
        var pageActions: [UIMenuElement] = [
            UIAction(
                title: ToolbarItem.addBookmark.title,
                image: UIImage(named: floatingIsPageBookmarked ? "reynard.bookmark.fill" : "reynard.bookmark"),
                attributes: floatingCanUsePageTools ? [] : .disabled
            ) { [weak self] _ in
                self?.onItem?(.addBookmark)
            },
        ]
        if floatingCanShowReader {
            pageActions.append(
                UIAction(
                    title: ToolbarItem.reader.title,
                    image: UIImage(named: ToolbarItem.reader.symbolName)
                ) { [weak self] _ in
                    self?.onItem?(.reader)
                }
            )
        }
        pageActions.append(contentsOf: [
            UIAction(
                title: ToolbarItem.findInPage.title,
                image: UIImage(named: ToolbarItem.findInPage.symbolName),
                attributes: floatingCanUsePageTools ? [] : .disabled
            ) { [weak self] _ in
                self?.onItem?(.findInPage)
            },
            UIAction(
                title: ToolbarItem.pageZoom.title,
                image: UIImage(named: ToolbarItem.pageZoom.symbolName),
                attributes: floatingCanUsePageTools ? [] : .disabled
            ) { [weak self] _ in
                self?.onItem?(.pageZoom)
            },
            UIAction(
                title: ToolbarItem.hideToolbar.title,
                image: UIImage(named: ToolbarItem.hideToolbar.symbolName),
                attributes: floatingCanUsePageTools ? [] : .disabled
            ) { [weak self] _ in
                self?.onItem?(.hideToolbar)
            },
        ])
        
        let libraryActions: [UIMenuElement] = [
            UIAction(
                title: ToolbarItem.bookmarks.title,
                image: UIImage(named: ToolbarItem.bookmarks.symbolName)
            ) { [weak self] _ in
                self?.onItem?(.bookmarks)
            },
            UIAction(
                title: ToolbarItem.history.title,
                image: UIImage(named: ToolbarItem.history.symbolName)
            ) { [weak self] _ in
                self?.onItem?(.history)
            },
            UIAction(
                title: ToolbarItem.downloads.title,
                image: UIImage(named: ToolbarItem.downloads.symbolName)
            ) { [weak self] _ in
                self?.onItem?(.downloads)
            },
            UIAction(
                title: ToolbarItem.settings.title,
                image: UIImage(named: ToolbarItem.settings.symbolName)
            ) { [weak self] _ in
                self?.onItem?(.settings)
            },
        ]
        
        floatingMoreButton.menu = UIMenu(title: "", children: [
            UIMenu(title: "", options: .displayInline, children: navigationActions),
            UIMenu(title: "", options: .displayInline, children: tabActions),
            UIMenu(title: "", options: .displayInline, children: pageActions),
            UIMenu(title: "", options: .displayInline, children: libraryActions),
        ])
    }
    
    @objc private func toolbarItemsDidChange() {
        arrangeButtons()
    }
    
    // MARK: - Buttons
    
    private func button(for item: ToolbarItem) -> ToolbarButton {
        if let button = itemButtons[item] {
            return button
        }
        
        let button = ToolbarButton(buttonType: .item(item), target: self, action: #selector(itemTapped(_:)))
        itemButtons[item] = button
        return button
    }
    
    private var displayedItems: [ToolbarItem] {
        var items = ToolbarPlacement.bottomToolbar.items
        if !items.contains(.downloads),
           let downloadSummary,
           let menuIndex = items.firstIndex(of: .library) {
            if items.count < ToolbarPlacement.bottomToolbar.maximumItemCount {
                if downloadSummary.showsToolbarButton {
                    items.insert(.downloads, at: menuIndex)
                }
            } else if downloadSummary.activeCount > 0 {
                items[menuIndex] = .downloads
            }
        }
        
        return items
    }
    
    private func arrangeButtons() {
        let items = displayedItems
        guard items != arrangedItems else {
            pendingMenuRestore?.cancel()
            pendingMenuRestore = nil
            return
        }
        
        let isRestoringMenu = !arrangedItems.isEmpty
        && !arrangedItems.contains(.library)
        && items.contains(.library)
        guard isRestoringMenu else {
            pendingMenuRestore?.cancel()
            pendingMenuRestore = nil
            applyArrangement(items)
            return
        }
        
        guard pendingMenuRestore == nil else {
            return
        }
        
        let menuRestore = DispatchWorkItem { [weak self] in
            guard let self else {
                return
            }
            
            self.pendingMenuRestore = nil
            self.applyArrangement(self.displayedItems)
        }
        pendingMenuRestore = menuRestore
        DispatchQueue.main.asyncAfter(deadline: .now() + UX.menuRestoreDelay, execute: menuRestore)
    }
    
    private func applyArrangement(_ items: [ToolbarItem]) {
        let isSwappingMenu = !arrangedItems.isEmpty
        && arrangedItems.contains(.library) != items.contains(.library)
        arrangedItems = items
        
        let rearrange = {
            self.buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
            items.forEach { self.buttons.addArrangedSubview(self.button(for: $0)) }
            self.buttons.layoutIfNeeded()
        }
        guard isSwappingMenu else {
            rearrange()
            return
        }
        
        UIView.transition(
            with: buttons,
            duration: UX.menuSwapDuration,
            options: [.transitionCrossDissolve, .allowUserInteraction]
        ) {
            UIView.performWithoutAnimation(rearrange)
        }
    }
    
    // MARK: - View Setup
    
    private func configureAppearance() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
    }
    
    private func configureHierarchy() {
        addSubview(keyboardDockedBlurView)
        addSubview(backgroundView)
        addSubview(backgroundTopBorderView)
        addSubview(contentView)
        contentView.addSubview(buttons)
        addSubview(floatingGlassContainer)
        floatingHostView.addSubview(floatingBackPill)
        floatingHostView.addSubview(floatingMorePill)
        floatingBackPillPair.effectView.contentView.addSubview(floatingBackButton)
        floatingMorePillPair.effectView.contentView.addSubview(floatingMoreButton)
        floatingMorePill.addSubview(floatingMoreUpdateBadge)
    }
    
    private func configureConstraints() {
        contentHeightConstraint = contentView.heightAnchor.constraint(equalToConstant: UX.bottomToolbarStandardContentHeight)
        standardButtonsBottomConstraint = buttons.bottomAnchor.constraint(
            equalTo: contentView.bottomAnchor,
            constant: -UX.bottomToolbarButtonStackBottomInset
        )
        compactButtonsTopConstraint = buttons.topAnchor.constraint(equalTo: contentView.topAnchor, constant: UX.bottomToolbarButtonStackTopSpacing)
        
        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -UX.backgroundViewHorizontalExtension),
            backgroundView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: UX.backgroundViewHorizontalExtension),
            backgroundView.topAnchor.constraint(equalTo: contentView.topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),
            
            backgroundTopBorderView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            backgroundTopBorderView.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
            backgroundTopBorderView.topAnchor.constraint(equalTo: backgroundView.topAnchor),
            backgroundTopBorderView.heightAnchor.constraint(equalToConstant: UX.borderWidth),
            
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentView.topAnchor.constraint(equalTo: topAnchor),
            contentHeightConstraint,
            
            buttons.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: UX.bottomToolbarButtonStackHorizontalInset),
            buttons.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -UX.bottomToolbarButtonStackHorizontalInset),
            buttons.heightAnchor.constraint(equalToConstant: UX.bottomToolbarButtonStackHeight),
            
            floatingGlassContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            floatingGlassContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            floatingGlassContainer.topAnchor.constraint(equalTo: topAnchor),
            floatingGlassContainer.bottomAnchor.constraint(equalTo: bottomAnchor),
            
            floatingBackPill.leadingAnchor.constraint(equalTo: floatingHostView.leadingAnchor, constant: UX.floatingHorizontalInset),
            floatingBackPill.topAnchor.constraint(equalTo: floatingHostView.topAnchor, constant: UX.floatingPillTopInset),
            floatingBackPill.widthAnchor.constraint(equalToConstant: UX.floatingPillSize),
            floatingBackPill.heightAnchor.constraint(equalToConstant: UX.floatingPillSize),
            
            floatingMorePill.trailingAnchor.constraint(equalTo: floatingHostView.trailingAnchor, constant: -UX.floatingHorizontalInset),
            floatingMorePill.topAnchor.constraint(equalTo: floatingHostView.topAnchor, constant: UX.floatingPillTopInset),
            floatingMorePill.widthAnchor.constraint(equalToConstant: UX.floatingPillSize),
            floatingMorePill.heightAnchor.constraint(equalToConstant: UX.floatingPillSize),
            
            floatingBackButton.leadingAnchor.constraint(equalTo: floatingBackPillPair.effectView.contentView.leadingAnchor),
            floatingBackButton.trailingAnchor.constraint(equalTo: floatingBackPillPair.effectView.contentView.trailingAnchor),
            floatingBackButton.topAnchor.constraint(equalTo: floatingBackPillPair.effectView.contentView.topAnchor),
            floatingBackButton.bottomAnchor.constraint(equalTo: floatingBackPillPair.effectView.contentView.bottomAnchor),
            
            floatingMoreButton.leadingAnchor.constraint(equalTo: floatingMorePillPair.effectView.contentView.leadingAnchor),
            floatingMoreButton.trailingAnchor.constraint(equalTo: floatingMorePillPair.effectView.contentView.trailingAnchor),
            floatingMoreButton.topAnchor.constraint(equalTo: floatingMorePillPair.effectView.contentView.topAnchor),
            floatingMoreButton.bottomAnchor.constraint(equalTo: floatingMorePillPair.effectView.contentView.bottomAnchor),
            
            floatingMoreUpdateBadge.topAnchor.constraint(equalTo: floatingMorePill.topAnchor, constant: 8),
            floatingMoreUpdateBadge.trailingAnchor.constraint(equalTo: floatingMorePill.trailingAnchor, constant: -8),
            floatingMoreUpdateBadge.widthAnchor.constraint(equalToConstant: UX.floatingMoreBadgeSize),
            floatingMoreUpdateBadge.heightAnchor.constraint(equalToConstant: UX.floatingMoreBadgeSize),
        ])
        
        NSLayoutConstraint.activate([
            keyboardDockedBlurView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -UX.backgroundViewHorizontalExtension),
            keyboardDockedBlurView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: UX.backgroundViewHorizontalExtension),
            keyboardDockedBlurView.topAnchor.constraint(
                equalTo: contentView.topAnchor,
                constant: UX.addressBarDockedVerticalAdjustment - UX.keyboardDockedBlurTopExtension
            ),
            keyboardDockedBlurView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    
    private func configureObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(toolbarItemsDidChange),
            name: .toolbarItemsDidChange,
            object: nil
        )
    }
    
    private func configureInitialState() {
        button(for: .share).isEnabled = false
        floatingBackButton.isEnabled = false
        arrangeButtons()
        rebuildFloatingMoreMenu()
    }
    
}
