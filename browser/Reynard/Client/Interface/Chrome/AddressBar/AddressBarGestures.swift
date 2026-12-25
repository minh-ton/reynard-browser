//
//  AddressBarGestures.swift
//  Reynard
//
//  Created by Minh Ton on 5/3/26.
//

import UIKit

protocol AddressBarGestureDelegate: TabListSource {
    var transitionContainerView: UIView { get }
    var transitionContentView: ContentView { get }
    var chromeMode: BrowserChromeMode { get }
    var isSearchFocused: Bool { get }
    var isToolbarMinimized: Bool { get }
    var isTabOverviewPresented: Bool { get }
    var isTabOverviewTransitionRunning: Bool { get }
    var isTabOverviewDismissing: Bool { get }
    
    func selectTabFromGesture(at index: Int, mode: TabMode)
    func createTabForSwipe() -> Tab
    func removeTabForSwipe(_ tab: Tab)
    func setSwipeInsertionProgress(_ progress: CGFloat, for tab: Tab)
    func beginTabOverviewSwipe(isHorizontal: Bool)
    func updateTabOverviewSwipe(
        selectionProgress: CGFloat,
        selectsLaterTab: Bool,
        tabOverviewProgress: CGFloat,
        barOffset: CGPoint,
        isHorizontal: Bool,
        axisChanged: Bool
    )
    func endTabOverviewSwipe(opensTabOverview: Bool)
    func addressBarTransitionWillBegin(prepareForGesture: Bool)
    func addressBarTransitionDidEnd()
}

final class AddressBarGestures: NSObject {
    private enum UX {
        static let addressBarAutomaticNewTabTransitionDuration: TimeInterval = 0.2
        static let addressBarTabSwitchTransitionDuration: TimeInterval = 0.24
        static let addressBarAutomaticNewTabTranslationRatio: CGFloat = 0.34
        static let addressBarPreviewCornerRadius: CGFloat = 22
        static let addressBarPreviewBorderWidth: CGFloat = 0.5
        static let addressBarPreviewShadowOpacity: Float = 0.18
        static let addressBarPreviewShadowRadius: CGFloat = 14
        static let addressBarPreviewShadowOffset = CGSize(width: 0, height: 2)
        static let addressBarPreviewHorizontalInset: CGFloat = 12
        static let addressBarPreviewButtonSpacing: CGFloat = 8
        static let addressBarPreviewButtonSize: CGFloat = 18
        static let addressBarPreviewFontSize: CGFloat = 17
        static let swipeMinimumTouchHeight: CGFloat = 84
        static let swipeAxisVelocityThreshold: CGFloat = 50
        static let swipeSelectionThreshold: CGFloat = 0.5
        static let swipeTrailingPullThreshold: CGFloat = 106
        static let compactFloatingSwipeBarSpacing: CGFloat = 20
        static let compactFloatingSwipeTrailingPullThreshold: CGFloat = 88
        static let compactFloatingSwipeTrailingMargin: CGFloat = 14
        static let compactFloatingSwipeFadeDistance: CGFloat = 24
        static let swipeBarAlphaDuration: TimeInterval = 0.15
        static let swipeBarMinimumFrameRate: Float = 80
        static let swipeBarMaximumFrameRate: Float = 120
        static let swipeBarUpdateReason: UInt32 = 0x190000
        static let swipePanningUpdateReason: UInt32 = 0x190001
        static let trailingBarCrossfadeDuration: TimeInterval = 0.3
        static let trailingBarCrossfadeRelativeDuration: Double = 0.67
        static let trailingBarContentFadeInStart: Double = 0.33
    }
    
    private static let supportsHighFrameRateAnimations = UIView.responds(
        to: NSSelectorFromString("_modifyAnimationsWithPreferredFrameRateRange:updateReason:animations:")
    )
    
    private static let panningUpdateRequest: UnsafeMutablePointer<_UIUpdateRequest> = {
        let request = UnsafeMutablePointer<_UIUpdateRequest>.allocate(capacity: 1)
        request.initialize(to: _UIUpdateRequest(flags: 0, minimumFrameRate: 80, maximumFrameRate: 120, preferredFrameRate: 120))
        return request
    }()
    
    private enum SwipeAxis {
        case horizontal
        case vertical
    }
    
    private unowned let addressBar: AddressBar
    private weak var delegate: AddressBarGestureDelegate?
    
    private var horizontalDirection = 0
    private var horizontalTargetContentView: UIView?
    private var horizontalSourceBarView: UIView?
    private var horizontalTargetBarView: UIView?
    private var horizontalTransitionGeneration = 0
    private var automaticTabTransitionCompletion: (() -> Void)?
    
    private var isSwiping = false
    private var canOpenTabOverview = false
    private var canSwitchTabs = false
    private var swipeAxis = SwipeAxis.horizontal
    private var reportedSwipeAxis = SwipeAxis.horizontal
    private var smoothedVelocity = CGPoint.zero
    private var barOffset = CGPoint.zero
    private var panTranslation = CGPoint.zero
    private var insertedTab: Tab?
    private var swipeBarViews: [UUID: UIView] = [:]
    private var trailingBarView: UIView?
    private var selectedBarView: UIView?
    private var swipeBarGeneration = 0
    private let feedbackGenerator = UISelectionFeedbackGenerator()
    
    init(addressBar: AddressBar, delegate: AddressBarGestureDelegate) {
        self.addressBar = addressBar
        self.delegate = delegate
    }
    
    // MARK: - Configuration
    
    func configure() {
        let phonePan = UIPanGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
        phonePan.maximumNumberOfTouches = 1
        phonePan.cancelsTouchesInView = false
        phonePan.delegate = self
        
        let gestureHost = delegate?.transitionContainerView ?? addressBar
        gestureHost.addGestureRecognizer(phonePan)
    }
    
    // MARK: - Transition Lifecycle
    
    func resetHorizontalTransition() {
        horizontalTransitionGeneration += 1
        delegate?.transitionContentView.setTransitionTransform(.identity)
        delegate?.transitionContentView.setTransitionHidden(false)
        addressBar.isHidden = false
        addressBar.transform = .identity
        
        horizontalTargetContentView?.removeFromSuperview()
        horizontalSourceBarView?.removeFromSuperview()
        horizontalTargetBarView?.removeFromSuperview()
        
        horizontalTargetContentView = nil
        horizontalSourceBarView = nil
        horizontalTargetBarView = nil
        horizontalDirection = 0
        delegate?.addressBarTransitionDidEnd()
        
        let completion = automaticTabTransitionCompletion
        automaticTabTransitionCompletion = nil
        completion?()
    }
    
    func animateAutomaticNewTabTransition(completion: @escaping () -> Void) {
        guard let delegate,
              delegate.chromeMode == .phone,
              !delegate.isTabOverviewPresented,
              !delegate.isTabOverviewTransitionRunning else {
            DispatchQueue.main.async(execute: completion)
            return
        }
        
        let width = delegate.transitionContentView.bounds.width
        guard width > 1 else {
            DispatchQueue.main.async(execute: completion)
            return
        }
        
        resetHorizontalTransition()
        delegate.addressBarTransitionWillBegin(prepareForGesture: false)
        
        let transitionGeneration = horizontalTransitionGeneration
        UIView.animate(withDuration: UX.addressBarAutomaticNewTabTransitionDuration, delay: 0, options: [.curveEaseOut]) {
            let transform = CGAffineTransform(
                translationX: -width * UX.addressBarAutomaticNewTabTranslationRatio,
                y: 0
            )
            delegate.transitionContentView.setTransitionTransform(transform)
            self.addressBar.transform = transform
        } completion: { _ in
            guard transitionGeneration == self.horizontalTransitionGeneration else {
                return
            }
            self.resetHorizontalTransition()
            completion()
        }
    }
    
    func animateAutomaticTabTransition(to tab: Tab, returning: Bool = false, completion: @escaping () -> Void) {
        guard let delegate,
              delegate.chromeMode == .phone,
              !delegate.isTabOverviewPresented,
              !delegate.isTabOverviewTransitionRunning else {
            DispatchQueue.main.async(execute: completion)
            return
        }
        
        let width = delegate.transitionContentView.bounds.width
        guard width > 1 else {
            DispatchQueue.main.async(execute: completion)
            return
        }
        
        automaticTabTransitionCompletion = nil
        resetHorizontalTransition()
        automaticTabTransitionCompletion = completion
        delegate.addressBarTransitionWillBegin(prepareForGesture: false)
        let direction = returning ? -1 : 1
        horizontalDirection = direction
        prepareHorizontalTarget(for: tab, direction: direction, pageWidth: width, delegate: delegate)
        
        let transitionGeneration = horizontalTransitionGeneration
        UIView.animate(withDuration: UX.addressBarTabSwitchTransitionDuration, delay: 0, options: [.curveEaseOut]) {
            let contentTransform = CGAffineTransform(translationX: -CGFloat(direction) * width, y: 0)
            let barTransform = CGAffineTransform(translationX: -CGFloat(direction) * self.horizontalBarTravelWidth(), y: 0)
            delegate.transitionContentView.setTransitionTransform(contentTransform)
            self.applySourceAddressBarTransform(barTransform)
            self.horizontalTargetContentView?.transform = contentTransform
            self.horizontalTargetBarView?.transform = barTransform
        } completion: { _ in
            guard transitionGeneration == self.horizontalTransitionGeneration else {
                return
            }
            self.automaticTabTransitionCompletion = nil
            completion()
            self.resetHorizontalTransition()
        }
    }
    
    // MARK: - Previews
    
    private func createAddressBarPreview(for tab: Tab) -> UIView {
        let container = createBarPreviewContainer()
        let content = createAddressBarPreviewContent(for: tab)
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        
        return container
    }
    
    private func createAddressBarPreviewContent(for tab: Tab) -> UIView {
        let container = UIView()
        container.isUserInteractionEnabled = false
        
        let leadingButton = AddressBarButton(type: .system)
        leadingButton.translatesAutoresizingMaskIntoConstraints = false
        leadingButton.tintColor = tab.url != nil ? .label : .secondaryLabel
        if #available(iOS 14.0, *) {
            leadingButton.showsMenuAsPrimaryAction = true
        }
        leadingButton.isUserInteractionEnabled = false
        leadingButton.setImage(UIImage(named: tab.url != nil ? "reynard.list.bullet.below.rectangle" : "reynard.magnifyingglass"), for: .normal)
        
        let trailingButton = AddressBarButton(type: .system)
        trailingButton.translatesAutoresizingMaskIntoConstraints = false
        trailingButton.tintColor = .label
        trailingButton.isUserInteractionEnabled = false
        trailingButton.setImage(UIImage(named: tab.state.loadingState.isLoading ? "reynard.xmark" : "reynard.arrow.clockwise"), for: .normal)
        trailingButton.isHidden = !tab.state.loadingState.isLoading && tab.url == nil
        
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: UX.addressBarPreviewFontSize, weight: .regular)
        label.textAlignment = .left
        label.textColor = .label
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.attributedText = previewText(for: tab)
        
        container.addSubview(leadingButton)
        container.addSubview(label)
        container.addSubview(trailingButton)
        
        NSLayoutConstraint.activate([
            leadingButton.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: UX.addressBarPreviewHorizontalInset),
            leadingButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            leadingButton.widthAnchor.constraint(equalToConstant: UX.addressBarPreviewButtonSize),
            leadingButton.heightAnchor.constraint(equalToConstant: UX.addressBarPreviewButtonSize),
            
            trailingButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -UX.addressBarPreviewHorizontalInset),
            trailingButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            trailingButton.widthAnchor.constraint(equalToConstant: UX.addressBarPreviewButtonSize),
            trailingButton.heightAnchor.constraint(equalToConstant: UX.addressBarPreviewButtonSize),
            
            label.leadingAnchor.constraint(equalTo: leadingButton.trailingAnchor, constant: UX.addressBarPreviewButtonSpacing),
            label.trailingAnchor.constraint(equalTo: trailingButton.leadingAnchor, constant: -UX.addressBarPreviewButtonSpacing),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        
        return container
    }
    
    private func createTrailingBarPreview() -> UIView {
        let container = createBarPreviewContainer()
        
        let imageView = UIImageView(image: UIImage(named: "reynard.plus"))
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.tintColor = .label
        container.addSubview(imageView)
        
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        
        return container
    }
    
    private func createBarPreviewContainer() -> UIView {
        let container = UIView()
        container.clipsToBounds = false
        container.isUserInteractionEnabled = false
        
        if addressBar.usesCompactFloatingStyle {
            container.backgroundColor = .clear
            let backgroundView: UIVisualEffectView
            if #available(iOS 26.0, *) {
                let effect = UIGlassEffect(style: .regular)
                effect.isInteractive = true
                backgroundView = UIVisualEffectView(effect: effect)
                backgroundView.cornerConfiguration = .capsule()
                backgroundView.contentView.backgroundColor = .clear
                container.layer.shadowOpacity = 0
            } else {
                backgroundView = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
                backgroundView.contentView.backgroundColor = UIColor { traitCollection in
                    let backgroundColor: UIColor = traitCollection.userInterfaceStyle == .dark
                    ? UIColor.secondarySystemBackground.withAlphaComponent(0.22)
                    : UIColor.systemBackground.withAlphaComponent(0.32)
                    return backgroundColor.resolvedColor(with: traitCollection)
                }
                backgroundView.layer.cornerRadius = UX.addressBarPreviewCornerRadius
                backgroundView.layer.cornerCurve = .continuous
                backgroundView.layer.borderWidth = UX.addressBarPreviewBorderWidth
                let borderColor = UIColor { traitCollection in
                    traitCollection.userInterfaceStyle == .dark
                    ? UIColor.white.withAlphaComponent(0.14)
                    : UIColor.black.withAlphaComponent(0.08)
                }
                backgroundView.layer.borderColor = borderColor.resolvedColor(with: addressBar.traitCollection).cgColor
                backgroundView.clipsToBounds = true
                container.layer.shadowColor = UIColor.black.cgColor
                container.layer.shadowOpacity = UX.addressBarPreviewShadowOpacity
                container.layer.shadowRadius = UX.addressBarPreviewShadowRadius
                container.layer.shadowOffset = UX.addressBarPreviewShadowOffset
            }
            backgroundView.frame = container.bounds
            backgroundView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            backgroundView.isUserInteractionEnabled = false
            container.addSubview(backgroundView)
            return container
        }
        
        container.backgroundColor = UIColor { traitCollection in
            traitCollection.userInterfaceStyle == .dark ? .tertiarySystemBackground : .systemBackground
        }
        container.layer.cornerRadius = UX.addressBarPreviewCornerRadius
        container.layer.cornerCurve = .continuous
        container.layer.borderWidth = UX.addressBarPreviewBorderWidth
        container.layer.borderColor = UIColor.separator.withAlphaComponent(0.2).cgColor
        container.layer.shadowColor = UIColor.black.cgColor
        container.layer.shadowOpacity = UX.addressBarPreviewShadowOpacity
        container.layer.shadowRadius = UX.addressBarPreviewShadowRadius
        container.layer.shadowOffset = UX.addressBarPreviewShadowOffset
        return container
    }
    
    private func previewText(for tab: Tab) -> NSAttributedString {
        let trimmedTitle = tab.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let urlText = tab.url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !urlText.isEmpty else {
            return placeholderPreviewText()
        }
        
        guard let host = URL(string: urlText)?.host,
              !host.isEmpty else {
            return NSAttributedString(
                string: urlText,
                attributes: [.foregroundColor: UIColor.label]
            )
        }
        
        let attributedText = NSMutableAttributedString(
            string: host,
            attributes: [.foregroundColor: UIColor.label]
        )
        attributedText.append(
            NSAttributedString(
                string: " / ",
                attributes: [.foregroundColor: UIColor.secondaryLabel]
            )
        )
        if !trimmedTitle.isEmpty {
            attributedText.append(
                NSAttributedString(
                    string: trimmedTitle,
                    attributes: [.foregroundColor: UIColor.secondaryLabel]
                )
            )
        }
        return attributedText
    }
    
    private func placeholderPreviewText() -> NSAttributedString {
        NSAttributedString(
            string: AddressBar.placeholderText,
            attributes: [.foregroundColor: UIColor.placeholderText]
        )
    }
    
    private func createContentPreview(
        image: UIImage?,
        captureGeometry: ContentView.ThumbnailCaptureGeometry
    ) -> UIView {
        let preview = UIView()
        preview.clipsToBounds = true
        
        if let image, image.size.width > 0 {
            let imageView = UIImageView(image: image)
            let width = captureGeometry.visibleRect.width
            imageView.frame = CGRect(x: 0, y: -captureGeometry.visibleRect.minY, width: width, height: width * image.size.height / image.size.width)
            imageView.contentMode = .scaleToFill
            preview.addSubview(imageView)
        }
        
        return preview
    }
    
    // MARK: - Automatic Tab Switching
    
    private func prepareHorizontalTarget(for tab: Tab, direction: Int, pageWidth: CGFloat, delegate: AddressBarGestureDelegate) {
        guard let captureGeometry = delegate.transitionContentView.thumbnailCaptureGeometry else {
            return
        }
        
        let targetPreview = createContentPreview(
            image: tab.thumbnail,
            captureGeometry: captureGeometry
        )
        targetPreview.frame = delegate.transitionContentView.frame.offsetBy(dx: CGFloat(direction) * pageWidth, dy: 0)
        delegate.transitionContainerView.insertSubview(targetPreview, belowSubview: delegate.transitionContentView)
        horizontalTargetContentView = targetPreview
        
        guard let barHost = addressBar.superview else {
            return
        }
        
        let barFrame = restingFrame(of: addressBar, in: barHost)
        
        if horizontalSourceBarView == nil,
           let sourceTab = delegate.activeTabs[safe: delegate.selectedTabIndex] {
            let sourceBar = createAddressBarPreview(for: sourceTab)
            sourceBar.frame = barFrame
            sourceBar.layoutIfNeeded()
            barHost.addSubview(sourceBar)
            barHost.bringSubviewToFront(sourceBar)
            horizontalSourceBarView = sourceBar
            addressBar.isHidden = true
        }
        
        let targetBar = createAddressBarPreview(for: tab)
        targetBar.frame = barFrame.offsetBy(
            dx: CGFloat(direction) * horizontalBarTravelWidth(in: barHost, fallbackWidth: pageWidth),
            dy: 0
        )
        targetBar.layoutIfNeeded()
        barHost.addSubview(targetBar)
        horizontalTargetBarView = targetBar
    }
    
    private func applySourceAddressBarTransform(_ transform: CGAffineTransform) {
        if let horizontalSourceBarView {
            horizontalSourceBarView.transform = transform
        } else {
            addressBar.transform = transform
        }
    }
    
    private func horizontalBarTravelWidth() -> CGFloat {
        guard let barHost = addressBar.superview else {
            return addressBar.bounds.width
        }
        
        return horizontalBarTravelWidth(in: barHost)
    }
    
    private func horizontalBarTravelWidth(in barHost: UIView, fallbackWidth: CGFloat? = nil) -> CGFloat {
        if barHost.bounds.width > 1 {
            return barHost.bounds.width
        }
        
        if let fallbackWidth, fallbackWidth > 1 {
            return fallbackWidth
        }
        
        return max(addressBar.bounds.width, 1)
    }
    
    private func restingFrame(of view: UIView, in targetView: UIView) -> CGRect {
        guard let superview = view.superview else {
            return view.convert(view.bounds, to: targetView)
        }
        
        let frame = CGRect(
            x: view.center.x - (view.bounds.width / 2),
            y: view.center.y - (view.bounds.height / 2),
            width: view.bounds.width,
            height: view.bounds.height
        )
        return superview.convert(frame, to: targetView)
    }
    
    // MARK: - Swipe Tracking
    
    private func beginSwipe() {
        guard let delegate else {
            return
        }
        
        removeSelectedBarView()
        setPanningUpdateRequestActive(true)
        isSwiping = true
        canOpenTabOverview = Prefs.AppearanceSettings.swipeAddressBarUpEnabled
        canSwitchTabs = Prefs.AppearanceSettings.swipeAddressBarSidewaysEnabled
        let isHorizontalVelocity = abs(smoothedVelocity.x) > abs(smoothedVelocity.y) || !canOpenTabOverview
        swipeAxis = isHorizontalVelocity && canSwitchTabs ? .horizontal : .vertical
        reportedSwipeAxis = swipeAxis
        feedbackGenerator.prepare()
        delegate.addressBarTransitionWillBegin(prepareForGesture: true)
        delegate.beginTabOverviewSwipe(isHorizontal: swipeAxis == .horizontal)
    }
    
    private func updateSwipe(translation: CGPoint) {
        guard let delegate else {
            return
        }
        
        let previousAxis = swipeAxis
        let velocity = smoothedVelocity
        let isHorizontalSwipe = abs(velocity.x) > UX.swipeAxisVelocityThreshold
        && abs(velocity.x) > abs(velocity.y) * 2
        && abs(translation.x) > abs(translation.y)
        let isUpwardSwipe = abs(velocity.y) > UX.swipeAxisVelocityThreshold
        && abs(velocity.y) > abs(velocity.x) * 2
        && abs(translation.y) > abs(translation.x)
        && translation.y <= 0
        if canSwitchTabs, isHorizontalSwipe {
            swipeAxis = .horizontal
        } else if canOpenTabOverview, isUpwardSwipe {
            swipeAxis = .vertical
        }
        
        let hadReachedTrailingPull = hasReachedTrailingPull
        panTranslation = translation
        barOffset = constrainedBarOffset(for: translation)
        if previousAxis != swipeAxis {
            feedbackGenerator.selectionChanged()
            UIView._animateUsingDefaultDampedSpring(withDelay: 0, initialSpringVelocity: 0, options: [], animations: {
                self.layOutSwipeBars()
            }, completion: nil)
        } else {
            layOutSwipeBars()
        }
        UIView.animate(withDuration: UX.swipeBarAlphaDuration) {
            self.updateTrailingBarAlpha()
        }
        
        let tabs = swipeTabs
        let isOnLastTab = delegate.selectedTabIndex == tabs.count - 1
        if hasTrailingAction, swipeAxis == .horizontal, isOnLastTab, hadReachedTrailingPull != hasReachedTrailingPull {
            feedbackGenerator.selectionChanged()
        }
        
        let index = targetIndex(for: barOffset.x, threshold: 0, allowsTrailingAction: true, allowsOutOfBounds: true)
        let tabOverviewProgress = tabOverviewProgress(for: barOffset)
        let selectionProgress = max(min(selectionPercent(for: index) * swipeTranslationFactor(for: tabOverviewProgress), 1), 0)
        let axisChanged = reportedSwipeAxis != swipeAxis
        reportedSwipeAxis = swipeAxis
        
        if index == tabs.count, insertedTab == nil, hasTrailingAction {
            insertedTab = delegate.createTabForSwipe()
        }
        if let insertedTab {
            delegate.setSwipeInsertionProgress(index == tabs.count ? selectionProgress : 0, for: insertedTab)
        }
        
        delegate.updateTabOverviewSwipe(
            selectionProgress: selectionProgress,
            selectsLaterTab: index > delegate.selectedTabIndex,
            tabOverviewProgress: tabOverviewProgress,
            barOffset: barOffset,
            isHorizontal: swipeAxis == .horizontal,
            axisChanged: axisChanged
        )
    }
    
    private func endSwipe(didEnd: Bool) {
        guard let delegate, let barHost = addressBar.superview else {
            return
        }
        
        let tabs = swipeTabs
        let selectedIndex = delegate.selectedTabIndex
        var newIndex = selectedIndex
        var opensTabOverview = false
        if didEnd {
            let deceleration = log(UIScrollView.DecelerationRate.normal.rawValue)
            let projectedOffset = CGPoint(
                x: barOffset.x - smoothedVelocity.x / 1000 / deceleration,
                y: barOffset.y - smoothedVelocity.y / 1000 / deceleration
            )
            let projectedProgress = tabOverviewProgress(for: projectedOffset)
            if abs(barOffset.x) <= abs(barOffset.y), canOpenTabOverview {
                opensTabOverview = projectedProgress >= 0.5
            } else if canSwitchTabs {
                newIndex = targetIndex(
                    for: projectedOffset.x * swipeTranslationFactor(for: projectedProgress),
                    threshold: UX.swipeSelectionThreshold,
                    allowsTrailingAction: false,
                    allowsOutOfBounds: false
                )
            }
        }
        
        let commitsInsertedTab = newIndex == selectedIndex
        && hasTrailingAction
        && selectedIndex == tabs.count - 1
        && hasReachedTrailingPull
        let velocity = smoothedVelocity.x
        let pageWidth = swipePageWidth
        isSwiping = false
        smoothedVelocity = .zero
        
        let selectedTab = tabs[safe: selectedIndex]
        if commitsInsertedTab, let selectedTab {
            let barView = createAddressBarPreview(for: selectedTab)
            UIView.performWithoutAnimation {
                barView.frame = restingFrame(of: addressBar, in: barHost).offsetBy(dx: barOffset.x, dy: barOffset.y)
                barView.layoutIfNeeded()
                barHost.insertSubview(barView, aboveSubview: addressBar)
                addressBar.transform = .identity
            }
            selectedBarView = barView
            addressBar.isHidden = true
        }
        
        var startOffset = barOffset
        if newIndex != selectedIndex {
            startOffset.x += CGFloat(newIndex - selectedIndex) * pageWidth * (isLeftToRight ? 1 : -1)
            delegate.selectTabFromGesture(at: newIndex, mode: delegate.selectedTabMode)
        }
        
        barOffset = startOffset
        UIView.performWithoutAnimation {
            layOutSwipeBars()
        }
        barOffset = .zero
        let initialVelocity = TabOverviewMath.isEqual(startOffset.x, 0, epsilon: 0.1) ? 0 : -velocity / startOffset.x
        animateSwipeBars(initialVelocity: initialVelocity, prefersHighFrameRate: true)
        
        if commitsInsertedTab, let insertedTab, let selectedTab {
            commitInsertedTab(insertedTab, previousTab: selectedTab)
        }
        
        if let insertedTab {
            self.insertedTab = nil
            delegate.setSwipeInsertionProgress(1, for: insertedTab)
            delegate.removeTabForSwipe(insertedTab)
        }
        
        delegate.endTabOverviewSwipe(opensTabOverview: opensTabOverview)
        setPanningUpdateRequestActive(false)
        delegate.addressBarTransitionDidEnd()
    }
    
    private func commitInsertedTab(_ tab: Tab, previousTab: Tab) {
        guard let delegate, let index = delegate.activeTabs.firstIndex(where: { $0 === tab }) else {
            return
        }
        
        delegate.selectTabFromGesture(at: index, mode: delegate.selectedTabMode)
        delegate.setSwipeInsertionProgress(1, for: tab)
        insertedTab = nil
        
        swipeBarViews[previousTab.id] = selectedBarView
        selectedBarView = nil
        guard let barView = trailingBarView else {
            addressBar.isHidden = false
            return
        }
        
        trailingBarView = nil
        selectedBarView = barView
        crossfadeSelectedBarView(to: tab)
        animateSwipeBars(initialVelocity: 0, prefersHighFrameRate: false)
    }
    
    // MARK: - Swipe Geometry
    
    private var swipeTabs: [Tab] {
        guard let delegate else {
            return []
        }
        
        return delegate.activeTabs.filter { $0 !== insertedTab }
    }
    
    private var hasTrailingAction: Bool {
        return canSwitchTabs && swipeTabs.last?.url != nil
    }
    
    private var isLeftToRight: Bool {
        return addressBar.effectiveUserInterfaceLayoutDirection == .leftToRight
    }
    
    private var hasReachedTrailingPull: Bool {
        let threshold = addressBar.usesCompactFloatingStyle
        ? UX.compactFloatingSwipeTrailingPullThreshold
        : UX.swipeTrailingPullThreshold
        return isLeftToRight ? barOffset.x < -threshold : barOffset.x > threshold
    }
    
    private var panBarOffsetX: CGFloat {
        return constrainedBarOffset(for: panTranslation).x
    }
    
    private var swipePageWidth: CGFloat {
        guard let barHost = addressBar.superview else {
            return 0
        }
        if addressBar.usesCompactFloatingStyle {
            let barWidth = restingFrame(of: addressBar, in: barHost).width
            if barWidth > 0 {
                return barWidth + UX.compactFloatingSwipeBarSpacing
            }
        }
        return barHost.bounds.width
    }
    
    private func constrainedBarOffset(for translation: CGPoint) -> CGPoint {
        guard let delegate, let barHost = addressBar.superview else {
            return .zero
        }
        
        let barFrame = restingFrame(of: addressBar, in: barHost)
        guard swipeAxis == .horizontal else {
            let containerView = delegate.transitionContainerView
            let x = TabOverviewMath.rubberBand(translation.x, minimum: 0, maximum: 0, range: barFrame.height * 0.5)
            let y = TabOverviewMath.rubberBand(
                translation.y,
                minimum: containerView.bounds.height / -3,
                maximum: containerView.safeAreaInsets.bottom,
                range: barFrame.height
            )
            return CGPoint(x: x, y: min(y, 0))
        }
        
        let pageWidth = swipePageWidth
        let earlierCount = CGFloat(delegate.selectedTabIndex)
        let laterCount = CGFloat(swipeTabs.count - delegate.selectedTabIndex - (hasTrailingAction ? 0 : 1))
        let minimum = -pageWidth * (isLeftToRight ? laterCount : earlierCount)
        let maximum = pageWidth * (isLeftToRight ? earlierCount : laterCount)
        let x = TabOverviewMath.rubberBand(translation.x, minimum: minimum, maximum: maximum, range: barHost.bounds.width)
        return CGPoint(x: x, y: 0)
    }
    
    private func tabOverviewProgress(for offset: CGPoint) -> CGFloat {
        guard canOpenTabOverview, let height = delegate?.transitionContainerView.bounds.height, height > 0 else {
            return 0
        }
        
        return max(TabOverviewMath.rubberBand(offset.y / (height / -3), minimum: 0, maximum: 1, range: 1), 0)
    }
    
    private func swipeTranslationFactor(for tabOverviewProgress: CGFloat) -> CGFloat {
        guard canOpenTabOverview else {
            return 1
        }
        
        let progress = max(min(tabOverviewProgress, 1), 0)
        return 1 - progress * progress
    }
    
    private func targetIndex(for translation: CGFloat, threshold: CGFloat, allowsTrailingAction: Bool, allowsOutOfBounds: Bool) -> Int {
        guard let delegate, swipePageWidth > 0 else {
            return 0
        }
        
        let pages = translation / swipePageWidth
        let distance = isLeftToRight ? -pages : pages
        let step: Int
        if distance < 0 {
            step = distance <= -threshold ? -1 : 0
        } else {
            step = distance >= threshold ? 1 : 0
        }
        
        let index = delegate.selectedTabIndex + step
        guard !allowsOutOfBounds else {
            return index
        }
        
        let lastIndex = swipeTabs.count - (hasTrailingAction && allowsTrailingAction ? 0 : 1)
        return max(min(index, lastIndex), 0)
    }
    
    private func selectionPercent(for index: Int) -> CGFloat {
        guard let delegate, index != delegate.selectedTabIndex, swipePageWidth > 0 else {
            return 0
        }
        
        return abs(panBarOffsetX) / swipePageWidth
    }
    
    private func visibleSwipeBarIndexes(in barHost: UIView) -> [Int] {
        guard let delegate else {
            return []
        }
        
        let barFrame = restingFrame(of: addressBar, in: barHost)
        let centerIndex = targetIndex(for: barOffset.x, threshold: UX.swipeSelectionThreshold, allowsTrailingAction: false, allowsOutOfBounds: false)
        let remainingOffset = barOffset.x - swipePageWidth * CGFloat(centerIndex - delegate.selectedTabIndex)
        let pageWidth = swipePageWidth
        let spacing = pageWidth - barFrame.width
        let leftInset = addressBar.usesCompactFloatingStyle ? 0 : (barFrame.minX - barHost.bounds.minX - spacing)
        let rightInset = addressBar.usesCompactFloatingStyle ? 0 : (barHost.bounds.maxX - barFrame.maxX - spacing)
        let showsEarlierBar = isLeftToRight ? remainingOffset > -leftInset : remainingOffset < rightInset
        let showsLaterBar = isLeftToRight ? remainingOffset < rightInset : remainingOffset > -leftInset
        let lastIndex = swipeTabs.count - (hasTrailingAction ? 0 : 1)
        
        var indexes = [centerIndex]
        if centerIndex >= 1, showsEarlierBar {
            indexes.append(centerIndex - 1)
        }
        if centerIndex < lastIndex, showsLaterBar {
            indexes.append(centerIndex + 1)
        }
        return indexes
    }
    
    // MARK: - Swipe Bars
    
    private func layOutSwipeBars() {
        guard let delegate, let barHost = addressBar.superview else {
            return
        }
        
        let tabs = swipeTabs
        let selectedIndex = delegate.selectedTabIndex
        let barFrame = restingFrame(of: addressBar, in: barHost)
        let selectedFrame = barFrame.offsetBy(dx: barOffset.x, dy: barOffset.y)
        if let selectedBarView {
            selectedBarView.frame = selectedFrame
        } else {
            addressBar.transform = CGAffineTransform(translationX: barOffset.x, y: barOffset.y)
        }
        
        var indexes = Set(visibleSwipeBarIndexes(in: barHost))
        for (tabID, view) in swipeBarViews {
            if let index = tabs.firstIndex(where: { $0.id == tabID }) {
                indexes.insert(index)
            } else {
                view.removeFromSuperview()
                swipeBarViews[tabID] = nil
            }
        }
        if trailingBarView != nil {
            indexes.insert(tabs.count)
        }
        indexes.remove(selectedIndex)
        if let selectedTab = tabs[safe: selectedIndex] {
            swipeBarViews.removeValue(forKey: selectedTab.id)?.removeFromSuperview()
        }
        
        let pageWidth = swipePageWidth
        let spacing = pageWidth - barFrame.width
        for index in indexes {
            let isLeft = isLeftToRight ? index < selectedIndex : index > selectedIndex
            let gap = spacing + CGFloat(abs(index - selectedIndex) - 1) * pageWidth
            let edge = isLeft ? selectedFrame.minX - gap : selectedFrame.maxX + gap
            var width = barFrame.width
            if index == tabs.count {
                guard hasTrailingAction else {
                    continue
                }
                
                let margin = addressBar.usesCompactFloatingStyle
                ? UX.compactFloatingSwipeTrailingMargin
                : (isLeft ? barFrame.minX - barHost.bounds.minX : barHost.bounds.maxX - barFrame.maxX)
                let nextIndex = targetIndex(for: panBarOffsetX, threshold: 0, allowsTrailingAction: true, allowsOutOfBounds: false)
                let progress = nextIndex >= tabs.count ? selectionPercent(for: nextIndex) : 0
                let availableWidth = isLeft ? edge - barHost.bounds.minX : barHost.bounds.maxX - edge
                width = max(barFrame.height, min(barFrame.width, availableWidth - TabOverviewMath.interpolate(-margin, margin, progress)))
            }
            
            let frame = CGRect(x: isLeft ? edge - width : edge, y: selectedFrame.maxY - barFrame.height, width: width, height: barFrame.height)
            let barView = swipeBarView(at: index, in: tabs, barHost: barHost, frame: frame)
            barView?.frame = frame
            if addressBar.usesCompactFloatingStyle && index != tabs.count {
                barView?.alpha = min(abs(barOffset.x) / UX.compactFloatingSwipeFadeDistance, 1)
            }
        }
    }
    
    private func swipeBarView(at index: Int, in tabs: [Tab], barHost: UIView, frame: CGRect) -> UIView? {
        let existingView = index == tabs.count ? trailingBarView : tabs[safe: index].flatMap { swipeBarViews[$0.id] }
        if let existingView {
            return existingView
        }
        
        let view: UIView
        if index == tabs.count {
            view = createTrailingBarPreview()
            view.alpha = 0
            trailingBarView = view
        } else if let tab = tabs[safe: index] {
            view = createAddressBarPreview(for: tab)
            swipeBarViews[tab.id] = view
        } else {
            return nil
        }
        
        UIView.performWithoutAnimation {
            view.frame = frame
            view.layoutIfNeeded()
            barHost.insertSubview(view, belowSubview: addressBar)
        }
        return view
    }
    
    private func updateTrailingBarAlpha() {
        guard let trailingBarView else {
            return
        }
        
        var alpha: CGFloat = 0
        let nextIndex = targetIndex(for: panBarOffsetX, threshold: 0, allowsTrailingAction: true, allowsOutOfBounds: false)
        if swipeAxis == .horizontal, nextIndex == swipeTabs.count {
            alpha = min(selectionPercent(for: nextIndex) * 2, 1)
        }
        trailingBarView.alpha = alpha
    }
    
    private func crossfadeSelectedBarView(to tab: Tab) {
        guard let selectedBarView, let barHost = addressBar.superview else {
            return
        }
        
        let trailingContentViews = selectedBarView.subviews.filter { !($0 is UIVisualEffectView) }
        let content = createAddressBarPreviewContent(for: tab)
        UIView.performWithoutAnimation {
            content.frame = CGRect(origin: .zero, size: restingFrame(of: addressBar, in: barHost).size)
            content.layoutIfNeeded()
            content.alpha = 0
            selectedBarView.addSubview(content)
        }
        
        UIView.animateKeyframes(withDuration: UX.trailingBarCrossfadeDuration, delay: 0, options: .calculationModeCubic) {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: UX.trailingBarCrossfadeRelativeDuration) {
                trailingContentViews.forEach { $0.alpha = 0 }
            }
            UIView.addKeyframe(withRelativeStartTime: UX.trailingBarContentFadeInStart, relativeDuration: UX.trailingBarCrossfadeRelativeDuration) {
                content.alpha = 1
            }
        } completion: { _ in
            trailingContentViews.forEach { $0.removeFromSuperview() }
        }
        
        UIView.performWithoutAnimation {
            content.frame = selectedBarView.bounds
        }
        content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }
    
    private func animateSwipeBars(initialVelocity: CGFloat, prefersHighFrameRate: Bool) {
        swipeBarGeneration += 1
        let generation = swipeBarGeneration
        let animations = {
            UIView._animateUsingDefaultDampedSpring(withDelay: 0, initialSpringVelocity: initialVelocity, options: .allowUserInteraction, animations: {
                self.layOutSwipeBars()
            }, completion: { _ in
                guard generation == self.swipeBarGeneration, !self.isSwiping else {
                    return
                }
                
                self.removeSwipeBars()
            })
        }
        
        guard #available(iOS 15.0, *), Self.supportsHighFrameRateAnimations else {
            animations()
            return
        }
        
        let frameRateRange = prefersHighFrameRate ? CAFrameRateRange(
            minimum: UX.swipeBarMinimumFrameRate,
            maximum: UX.swipeBarMaximumFrameRate,
            preferred: UX.swipeBarMaximumFrameRate
        ) : .default
        UIView._modifyAnimations(withPreferredFrameRateRange: frameRateRange, updateReason: UX.swipeBarUpdateReason, animations: animations)
    }
    
    private func setPanningUpdateRequestActive(_ isActive: Bool) {
        guard Self.supportsHighFrameRateAnimations else {
            return
        }
        
        if isActive {
            _UIUpdateRequestActivate(Self.panningUpdateRequest, UX.swipePanningUpdateReason)
        } else {
            _UIUpdateRequestDeactivate(Self.panningUpdateRequest, UX.swipePanningUpdateReason)
        }
    }
    
    private func removeSwipeBars() {
        swipeBarViews.values.forEach { $0.removeFromSuperview() }
        swipeBarViews.removeAll()
        trailingBarView?.removeFromSuperview()
        trailingBarView = nil
        removeSelectedBarView()
    }
    
    private func removeSelectedBarView() {
        guard let selectedBarView else {
            return
        }
        
        selectedBarView.removeFromSuperview()
        self.selectedBarView = nil
        addressBar.isHidden = false
    }
    
    // MARK: - Gesture Actions
    
    @objc private func handleSwipe(_ recognizer: UIPanGestureRecognizer) {
        let velocity = recognizer.velocity(in: recognizer.view)
        smoothedVelocity = CGPoint(
            x: smoothedVelocity.x + (velocity.x - smoothedVelocity.x) * 0.5,
            y: smoothedVelocity.y + (velocity.y - smoothedVelocity.y) * 0.5
        )
        
        switch recognizer.state {
        case .began:
            beginSwipe()
            updateSwipe(translation: recognizer.translation(in: recognizer.view))
            
        case .changed:
            updateSwipe(translation: recognizer.translation(in: recognizer.view))
            
        case .ended, .cancelled:
            endSwipe(didEnd: recognizer.state == .ended)
            
        default:
            break
        }
    }
}

// MARK: - UIGestureRecognizerDelegate

extension AddressBarGestures: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let delegate,
              delegate.chromeMode == .phone,
              !delegate.isSearchFocused,
              !delegate.isToolbarMinimized else {
            return false
        }
        
        let isTabOverviewIdle = !delegate.isTabOverviewPresented && !delegate.isTabOverviewTransitionRunning
        guard isTabOverviewIdle || delegate.isTabOverviewDismissing else {
            return false
        }
        
        let canSwitchTabs = Prefs.AppearanceSettings.swipeAddressBarSidewaysEnabled
        let hasTrailingAction = canSwitchTabs && delegate.activeTabs.last?.url != nil
        let hasOtherTabs = canSwitchTabs && delegate.activeTabs.count > 1
        return Prefs.AppearanceSettings.swipeAddressBarUpEnabled || hasTrailingAction || hasOtherTabs
    }
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard !(touch.view is UIButton) else {
            return false
        }
        
        var view: UIView? = selectedBarView == nil ? addressBar : addressBar.superview
        while let currentView = view {
            guard !currentView.isHidden, currentView.alpha > 0.01 else {
                return false
            }
            view = currentView.superview
        }
        
        guard gestureRecognizer.view !== addressBar,
              let delegate else {
            return true
        }
        
        let barFrame = restingFrame(of: addressBar, in: delegate.transitionContainerView)
        let location = touch.location(in: delegate.transitionContainerView)
        return abs(location.y - barFrame.midY) <= max(barFrame.height, UX.swipeMinimumTouchHeight) * 0.5
    }
}
