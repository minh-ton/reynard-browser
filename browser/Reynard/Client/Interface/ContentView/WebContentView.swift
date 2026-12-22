//
//  WebContentView.swift
//  Reynard
//
//  Created by Minh Ton on 10/6/26.
//

import GeckoView
import UIKit

final class WebContentView: UIView, UIScrollViewDelegate {
    private enum UX {
        static let refreshEndDelay: TimeInterval = 2.5
        static let scrollToTopTriggerOffset: CGFloat = 1
        static let restorationThumbnailFadeDuration: TimeInterval = 0.2
    }
    
    enum VisibilityState: Equatable {
        case visible
        case hidden
    }
    
    struct ScrollMetrics {
        let position: CGFloat
        let contentHeight: CGFloat
        let viewportHeight: CGFloat
        let velocity: CGFloat // Points per millisecond.
        let hasSnapPositions: Bool
        let isSmoothScrolling: Bool
    }
    
    private(set) var visibility: VisibilityState = .visible
    private var lastZoomScale: CGFloat?
    private var pageBackgroundTopConstraint: NSLayoutConstraint?
    private var pageBackgroundBottomConstraint: NSLayoutConstraint?
    
    let contentContainerView = UIView()
    private let webView = GeckoView()
    private let pageBackgroundView = UIView()
    private let restorationThumbnailView = UIImageView()
    private var restorationThumbnailHeightConstraint: NSLayoutConstraint?
    private let errorView = WebContentErrorView()
    private let scrollToTopTriggerView = UIScrollView() // For scrolling up when tap the iOS status bar
    private let refreshScrollView = RefreshScrollView()
    private let refreshControl = UIRefreshControl()
    
    weak var navigationGestureController: NavigationGestureController?
    var onScrollMetricsChange: ((ScrollMetrics) -> Void)?
    var onScrollEnd: (() -> Void)?
    var shouldScrollToTop: (() -> Bool)?
    private(set) var isTouchingPage = false
    private(set) var touchHandling: GeckoInputHandling?
    private(set) var isTouchHeldByPage = false
    
    var keyCommandDelegate: GeckoViewKeyCommandDelegate? {
        get { return webView.keyCommandDelegate }
        set { webView.keyCommandDelegate = newValue }
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureHierarchy()
        configureConstraints()
        applyVisibility()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        webView.interactionDelegate = nil
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        scrollToTopTriggerView.contentSize = CGSize(
            width: bounds.width,
            height: bounds.height + UX.scrollToTopTriggerOffset
        )
        scrollToTopTriggerView.contentOffset.y = UX.scrollToTopTriggerOffset
        updateContentTranslation()
    }
    
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.hasDifferentColorAppearance(comparedTo: traitCollection) == true else {
            return
        }
        updateRefreshControlStyle()
    }
    
    private func configureHierarchy() {
        contentContainerView.backgroundColor = .systemBackground
        contentContainerView.translatesAutoresizingMaskIntoConstraints = false
        webView.translatesAutoresizingMaskIntoConstraints = false
        pageBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        errorView.translatesAutoresizingMaskIntoConstraints = false
        restorationThumbnailView.translatesAutoresizingMaskIntoConstraints = false
        scrollToTopTriggerView.translatesAutoresizingMaskIntoConstraints = false
        refreshScrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollToTopTriggerView.delegate = self
        scrollToTopTriggerView.showsVerticalScrollIndicator = false
        scrollToTopTriggerView.contentInsetAdjustmentBehavior = .never
        refreshScrollView.delegate = self
        refreshControl.addTarget(self, action: #selector(refreshControlDidTrigger), for: .valueChanged)
        webView.interactionDelegate = self
        pageBackgroundView.backgroundColor = .systemBackground
        updateRefreshControlStyle()
        errorView.isHidden = true
        restorationThumbnailView.isHidden = true
        restorationThumbnailView.isUserInteractionEnabled = true
        addSubview(contentContainerView)
        contentContainerView.addSubview(scrollToTopTriggerView)
        contentContainerView.addSubview(pageBackgroundView)
        contentContainerView.addSubview(refreshScrollView)
        contentContainerView.addSubview(webView)
        contentContainerView.addSubview(restorationThumbnailView)
        contentContainerView.addSubview(errorView)
    }
    
    private func configureConstraints() {
        let topConstraint = pageBackgroundView.topAnchor.constraint(equalTo: topAnchor)
        let bottomConstraint = pageBackgroundView.bottomAnchor.constraint(equalTo: bottomAnchor)
        NSLayoutConstraint.activate([topConstraint, bottomConstraint])
        pageBackgroundTopConstraint = topConstraint
        pageBackgroundBottomConstraint = bottomConstraint
        
        NSLayoutConstraint.activate([
            contentContainerView.topAnchor.constraint(equalTo: pageBackgroundView.topAnchor),
            contentContainerView.bottomAnchor.constraint(equalTo: pageBackgroundView.bottomAnchor),
            contentContainerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentContainerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            
            scrollToTopTriggerView.topAnchor.constraint(equalTo: topAnchor),
            scrollToTopTriggerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollToTopTriggerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollToTopTriggerView.bottomAnchor.constraint(equalTo: bottomAnchor),
            
            pageBackgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pageBackgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),
            
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor),
            
            restorationThumbnailView.topAnchor.constraint(equalTo: contentContainerView.topAnchor),
            restorationThumbnailView.leadingAnchor.constraint(equalTo: contentContainerView.leadingAnchor),
            restorationThumbnailView.trailingAnchor.constraint(equalTo: contentContainerView.trailingAnchor),
            
            errorView.leadingAnchor.constraint(equalTo: leadingAnchor),
            errorView.trailingAnchor.constraint(equalTo: trailingAnchor),
            
            refreshScrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            refreshScrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            refreshScrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    
    func positionRefreshControl(below topAnchor: NSLayoutYAxisAnchor) {
        refreshScrollView.topAnchor.constraint(equalTo: topAnchor).isActive = true
    }
    
    func setHiddenTopBarHeight(_ height: CGFloat) {
        refreshScrollView.transform = CGAffineTransform(translationX: 0, y: -height)
        updateContentTranslation()
    }
    
    func reduceBottomBounce(by distance: CGFloat) -> Bool {
        return refreshScrollView.reduceBottomBounce(by: distance)
    }
    
    func extendPageBackground(
        from topAnchor: NSLayoutYAxisAnchor,
        to bottomAnchor: NSLayoutYAxisAnchor
    ) {
        pageBackgroundTopConstraint?.isActive = false
        pageBackgroundBottomConstraint?.isActive = false
        let topConstraint = pageBackgroundView.topAnchor.constraint(equalTo: topAnchor)
        let bottomConstraint = pageBackgroundView.bottomAnchor.constraint(equalTo: bottomAnchor)
        NSLayoutConstraint.activate([topConstraint, bottomConstraint])
        pageBackgroundTopConstraint = topConstraint
        pageBackgroundBottomConstraint = bottomConstraint
    }
    
    func setFullscreen(_ fullscreen: Bool) {
        pageBackgroundView.isHidden = fullscreen
        contentContainerView.backgroundColor = fullscreen ? .black : .systemBackground
    }
    
    func setVisibility(_ visibility: VisibilityState) {
        guard self.visibility != visibility else {
            return
        }
        
        self.visibility = visibility
        applyVisibility()
    }
    
    private func applyVisibility() {
        isHidden = visibility == .hidden
        scrollToTopTriggerView.scrollsToTop = visibility == .visible && errorView.isHidden
    }
    
    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        if shouldScrollToTop?() != false {
            webView.session?.scrollTo(.zero)
        }
        return false
    }
    
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === refreshScrollView else {
            return
        }
        updateContentTranslation()
    }
    
    private func updateContentTranslation() {
        let contentOffset = refreshScrollView.contentOffset
        webView.setContentTranslation(
            CGPoint(x: -contentOffset.x, y: -contentOffset.y),
            clipTop: refreshScrollView.frame.minY - webView.frame.minY
        )
    }
    
    func setTab(_ tab: Tab?, pageBackgroundColor: UIColor? = nil) {
        updateLoadError(for: tab)
        updateRestorationThumbnail(for: tab, animated: false)
        pageBackgroundView.backgroundColor = pageBackgroundColor ?? .systemBackground
        updateRefreshControlStyle()
        
        guard webView.session !== tab?.session else {
            return
        }
        lastZoomScale = nil
        refreshScrollView.reset()
        webView.session = tab?.session
    }
    
    func setPageBackgroundColor(_ color: UIColor) {
        pageBackgroundView.backgroundColor = color
        updateRefreshControlStyle()
    }
    
    func updateRestorationThumbnail(for tab: Tab?, animated: Bool) {
        let image = tab?.state.restorationThumbnail
        let fadesOut = image == nil && animated && !restorationThumbnailView.isHidden
        restorationThumbnailView.layer.removeAllAnimations()
        guard fadesOut else {
            restorationThumbnailView.image = image
            updateRestorationThumbnailHeight()
            restorationThumbnailView.alpha = 1
            restorationThumbnailView.isHidden = image == nil
            return
        }
        
        UIView.animate(withDuration: UX.restorationThumbnailFadeDuration, delay: 0, options: .curveEaseIn) {
            self.restorationThumbnailView.alpha = 0
        } completion: { finished in
            guard finished else {
                return
            }
            
            self.restorationThumbnailView.image = nil
            self.restorationThumbnailView.isHidden = true
        }
    }
    
    private func updateRestorationThumbnailHeight() {
        restorationThumbnailHeightConstraint?.isActive = false
        let imageSize = restorationThumbnailView.image?.size ?? .zero
        let aspectRatio = imageSize.width > 0 ? imageSize.height / imageSize.width : 0
        restorationThumbnailHeightConstraint = restorationThumbnailView.heightAnchor.constraint(
            equalTo: restorationThumbnailView.widthAnchor,
            multiplier: aspectRatio
        )
        restorationThumbnailHeightConstraint?.isActive = true
    }
    
    func setPullToRefreshEnabled(_ enabled: Bool) {
        let enabled = enabled && errorView.isHidden
        guard enabled != (refreshScrollView.refreshControl != nil) else {
            return
        }
        if !enabled {
            refreshScrollView.reset()
        }
        refreshScrollView.refreshControl = enabled ? refreshControl : nil
    }
    
    func isDisplaying(session: GeckoSession) -> Bool {
        webView.session === session
    }
    
    func restoreInteraction(for session: GeckoSession) {
        webView.session = session
    }
    
    func addWebViewInteraction(_ interaction: UIInteraction) {
        webView.addInteraction(interaction)
    }
    
    func addWebViewGestureRecognizer(_ recognizer: UIGestureRecognizer) {
        webView.addGestureRecognizer(recognizer)
    }
    
    func thumbnailFrame(in view: UIView) -> CGRect {
        layoutIfNeeded()
        return convert(thumbnailBounds, to: view)
    }
    
    func makeThumbnail(completion: @escaping (UIImage?) -> Void) {
        layoutIfNeeded()
        let captureBounds = contentContainerView.bounds
        guard captureBounds.width > 1, captureBounds.height > 1 else {
            completion(nil)
            return
        }
        
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale *= TabThumbnailController.thumbnailScale
        format.preferredRange = .standard
        guard errorView.isHidden, let session = webView.session else {
            completion(UIGraphicsImageRenderer(size: captureBounds.size, format: format).image { _ in
                contentContainerView.drawHierarchy(in: captureBounds, afterScreenUpdates: false)
            })
            return
        }
        
        let backgroundColor = (pageBackgroundView.isHidden
                               ? contentContainerView.backgroundColor
                               : pageBackgroundView.backgroundColor)?.resolvedColor(with: traitCollection)
        format.opaque = backgroundColor?.cgColor.alpha == 1
        let renderer = UIGraphicsImageRenderer(size: captureBounds.size, format: format)
        let pageFrame = webView.convert(webView.bounds, to: contentContainerView)
        session.snapshot(scale: TabThumbnailController.thumbnailScale) { pageSnapshot in
            guard let pageSnapshot else {
                completion(nil)
                return
            }
            
            TabThumbnailController.renderingQueue.async {
                let image = renderer.image { context in
                    backgroundColor?.setFill()
                    context.fill(captureBounds)
                    pageSnapshot.draw(in: pageFrame)
                }
                DispatchQueue.main.async {
                    completion(image)
                }
            }
        }
    }
    
    private var thumbnailBounds: CGRect {
        return convert(contentContainerView.bounds, from: contentContainerView)
    }
    
    var onErrorAction: ((WebContentErrorView.Action) -> Void)? {
        get { return errorView.onAction }
        set { errorView.onAction = newValue }
    }
    
    func positionErrorView(
        from topAnchor: NSLayoutYAxisAnchor,
        to bottomAnchor: NSLayoutYAxisAnchor,
        viewport: UIView
    ) {
        NSLayoutConstraint.activate([
            errorView.topAnchor.constraint(equalTo: topAnchor),
            errorView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        errorView.configureContentLayout(
            topAnchor: viewport.topAnchor,
            bottomAnchor: viewport.bottomAnchor
        )
    }
    
    func updateLoadError(for tab: Tab?) {
        errorView.configure(
            error: tab?.state.loadError,
            canGoBack: tab?.state.navigationState.canGoBack == true
        )
        webView.accessibilityElementsHidden = !errorView.isHidden
        applyVisibility()
    }
    
    @objc private func refreshControlDidTrigger() {
        webView.session?.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + UX.refreshEndDelay) { [refreshControl] in
            if refreshControl.isRefreshing {
                refreshControl.endRefreshing()
            }
        }
    }
    
    private func updateRefreshControlStyle() {
        guard let pageBackgroundColor = pageBackgroundView.backgroundColor else {
            return
        }
        refreshControl.overrideUserInterfaceStyle = pageBackgroundColor.isLightColor(in: traitCollection)
        ? .light
        : .dark
    }
}

extension WebContentView: GeckoViewInteractionDelegate {
    func touchSequenceDidBegin(_ sequenceID: UInt64) {
        isTouchingPage = true
        touchHandling = nil
        isTouchHeldByPage = false
        refreshScrollView.beginPan(deviceCategory: 0)
    }
    
    func touchSequence(
        _ sequenceID: UInt64,
        didResolve inputHandling: GeckoInputHandling,
        scrollableEdges: GeckoScrollableEdges,
        overscrollAxes: GeckoOverscrollAxes,
        isDefaultPrevented: Bool,
        hitsVerticallyScrollableSubframe: Bool
    ) {
        touchHandling = inputHandling
        isTouchHeldByPage = isDefaultPrevented || hitsVerticallyScrollableSubframe
    }
    
    func touchSequenceDidEnd(_ sequenceID: UInt64) {
        isTouchingPage = false
        refreshScrollView.endPan()
    }
    
    func trackpadScrollDidBegin(_ delta: CGPoint, deviceCategory: UInt) {
        refreshScrollView.beginPan(deviceCategory: deviceCategory)
    }
    
    func trackpadScrollDidUpdate(_ delta: CGPoint) {}
    
    func trackpadScrollDidEnd() {
        refreshScrollView.endPan()
    }
    
    func trackpadScrollDidCancel() {
        refreshScrollView.endPan()
    }
    
    func rootOverscrollDidChange(_ overscroll: CGPoint) {
        refreshScrollView.updateOverscroll(overscroll)
    }
    
    func rootOverscrollDidEnd(withVelocity velocity: CGPoint) {
        refreshScrollView.endOverscroll(velocity: velocity)
    }
    
    func compositorScrollPositionDidChange(
        _ scrollY: Double,
        zoom: Double,
        contentHeight: Double,
        viewportHeight: Double,
        velocity: Double,
        hasSnapPositions: Bool,
        isSmoothScrolling: Bool
    ) {
        let zoomScale = CGFloat(zoom)
        let isZooming = lastZoomScale.map { $0 != zoomScale } ?? false
        defer {
            lastZoomScale = zoomScale
        }
        guard !isZooming || zoomScale == 1 else {
            return
        }
        onScrollMetricsChange?(ScrollMetrics(
            position: CGFloat(scrollY),
            contentHeight: CGFloat(contentHeight),
            viewportHeight: CGFloat(viewportHeight),
            velocity: CGFloat(velocity),
            hasSnapPositions: hasSnapPositions,
            isSmoothScrolling: isSmoothScrolling
        ))
    }
    
    func compositorScrollDidEnd() {
        onScrollEnd?()
    }
    
    func allowedEdgeSwipeDirections() -> GeckoEdgeSwipeDirections {
        return navigationGestureController?.allowedTrackpadDirections ?? []
    }
    
    func edgeSwipeDidBegin(_ direction: GeckoEdgeSwipeDirections) {
        navigationGestureController?.beginTrackpadGesture(direction)
    }
    
    func edgeSwipeDidChange(_ translation: CGPoint, timestamp: TimeInterval) {
        navigationGestureController?.changeTrackpadGesture(translation: translation, timestamp: timestamp)
    }
    
    func edgeSwipeDidEnd(_ timestamp: TimeInterval) {
        navigationGestureController?.endTrackpadGesture(at: timestamp)
    }
    
    func edgeSwipeDidCancel() {
        navigationGestureController?.cancelTrackpadGesture()
    }
}

private final class RefreshScrollView: UIScrollView {
    private enum UX {
        static let bounceDecayRate: CGFloat = -0.01005
        static let bounceSettleDistance: CGFloat = 0.5
    }
    
    private var isPanning = false
    private var rubberBandCoefficient: CGFloat = 0
    private var overscrollOrigin: CGPoint?
    private var overscroll = CGPoint.zero
    private var velocity = CGPoint.zero
    private var bounceOffset = CGPoint.zero
    private var bounceDisplayLink: CADisplayLink?
    private var lastBounceTimestamp: CFTimeInterval = 0
    private var restingOffset: CGPoint {
        return CGPoint(x: 0, y: -adjustedContentInset.top)
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        scrollsToTop = false
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var isTracking: Bool {
        return isPanning && overscrollOrigin != nil
    }
    
    @objc(_isBouncing) private func isBouncingBack() -> Bool {
        return bounceDisplayLink != nil
    }
    
    // MARK: - Overscroll
    
    func beginPan(deviceCategory: UInt) {
        isPanning = true
        rubberBandCoefficient = Self.rubberBandCoefficient(for: deviceCategory)
    }
    
    func endPan() {
        isPanning = false
    }
    
    func updateOverscroll(_ overscroll: CGPoint) {
        stopBounce()
        let origin = overscrollOrigin ?? CGPoint(
            x: unbandedOffset(for: contentOffset.x, bound: restingOffset.x, range: bounds.width),
            y: unbandedOffsetY(for: contentOffset.y)
        )
        overscrollOrigin = origin
        self.overscroll = overscroll
        let offsetY = rubberBandedOffsetY(for: origin.y + overscroll.y)
        contentOffset = CGPoint(
            x: rubberBandedOffset(for: origin.x + overscroll.x, bound: restingOffset.x, range: bounds.width),
            y: overscroll.y > 0 ? max(offsetY, restingOffset.y) : offsetY
        )
        
        if overscroll == .zero {
            endOverscroll(velocity: .zero)
        }
    }
    
    func endOverscroll(velocity: CGPoint) {
        overscrollOrigin = nil
        self.velocity = velocity
        startBounce()
    }
    
    // Moves up to `distance` of the bounce past the bottom edge into the page as its scroll range grows,
    // and returns whether there was any bounce to move.
    func reduceBottomBounce(by distance: CGFloat) -> Bool {
        let bounce = contentOffset.y - restingOffset.y
        guard bounce > 0 else {
            return false
        }
        
        let offset = CGPoint(x: contentOffset.x, y: contentOffset.y - min(distance, bounce))
        if let origin = overscrollOrigin {
            overscrollOrigin = CGPoint(x: origin.x, y: unbandedOffsetY(for: offset.y) - overscroll.y)
        } else {
            bounceOffset = offset
        }
        contentOffset = offset
        return true
    }
    
    func reset() {
        overscrollOrigin = nil
        velocity = .zero
        stopBounce()
        if refreshControl?.isRefreshing == true {
            UIView.performWithoutAnimation {
                refreshControl?.endRefreshing()
            }
        }
        contentOffset = restingOffset
    }
    
    // MARK: - Rubber Banding
    
    // UIScrollView's coefficient for each _scrollDeviceCategory: touch, small and large trackpads,
    // continuous mouse, and high and low resolution wheels.
    private static func rubberBandCoefficient(for deviceCategory: UInt) -> CGFloat {
        switch deviceCategory {
        case 1:
            return 0.715
        case 2, 4:
            return 0.17
        case 3:
            return 0.4
        case 5:
            return 0.5
        default:
            return 0.55
        }
    }
    
    private func rubberBandedOffsetY(for offset: CGFloat) -> CGFloat {
        let minimumOffset = restingOffset.y
        let isPastTop = offset < minimumOffset
        let followsFinger = offset > minimumOffset - refreshControlHeight
        if isPastTop && followsFinger {
            return offset
        }
        
        let decoration = isPastTop ? refreshControlDecoration : 0
        return rubberBandedOffset(for: offset + decoration, bound: minimumOffset, range: bounds.height) - decoration
    }
    
    private func unbandedOffsetY(for offset: CGFloat) -> CGFloat {
        let minimumOffset = restingOffset.y
        let isPastTop = offset < minimumOffset
        let followsFinger = offset > minimumOffset - refreshControlHeight
        if isPastTop && followsFinger {
            return offset
        }
        
        let decoration = isPastTop ? refreshControlDecoration : 0
        return unbandedOffset(for: offset + decoration, bound: minimumOffset, range: bounds.height) - decoration
    }
    
    private var refreshControlHeight: CGFloat {
        return refreshControl?.bounds.height ?? 0
    }
    
    private var refreshControlDecoration: CGFloat {
        return adjustedContentInset.top > 0 ? 0 : refreshControlHeight
    }
    
    private func rubberBandedOffset(for offset: CGFloat, bound: CGFloat, range: CGFloat) -> CGFloat {
        let range = max(range, 1)
        let distance = rubberBandCoefficient * abs(offset - bound)
        let bandedDistance = range * distance / (range + distance)
        return offset < bound ? bound - bandedDistance : bound + bandedDistance
    }
    
    private func unbandedOffset(for offset: CGFloat, bound: CGFloat, range: CGFloat) -> CGFloat {
        let range = max(range, 1)
        let bandedDistance = min(abs(offset - bound), range - 1)
        let distance = range * bandedDistance / (rubberBandCoefficient * (range - bandedDistance))
        return offset < bound ? bound - distance : bound + distance
    }
    
    // MARK: - Bounce
    
    private func startBounce() {
        stopBounce()
        guard contentOffset != restingOffset || velocity != .zero else {
            return
        }
        
        let displayLink = CADisplayLink(target: self, selector: #selector(stepBounce(_:)))
        if #available(iOS 15.0, *) {
            displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        }
        displayLink.add(to: .main, forMode: .common)
        bounceDisplayLink = displayLink
        bounceOffset = contentOffset
        lastBounceTimestamp = CACurrentMediaTime()
    }
    
    private func stopBounce() {
        bounceDisplayLink?.invalidate()
        bounceDisplayLink = nil
    }
    
    @objc private func stepBounce(_ displayLink: CADisplayLink) {
        let interval = CGFloat(displayLink.timestamp - lastBounceTimestamp) * 1000
        guard interval > 0 else {
            return
        }
        lastBounceTimestamp = displayLink.timestamp
        
        let restingOffset = self.restingOffset
        let offset = CGPoint(
            x: bounceStep(from: bounceOffset.x, to: restingOffset.x, velocity: &velocity.x, interval: interval),
            y: bounceStep(from: bounceOffset.y, to: restingOffset.y, velocity: &velocity.y, interval: interval)
        )
        if offset == restingOffset {
            stopBounce()
        }
        bounceOffset = offset
        contentOffset = offset
    }
    
    private func bounceStep(
        from offset: CGFloat,
        to restingOffset: CGFloat,
        velocity: inout CGFloat,
        interval: CGFloat
    ) -> CGFloat {
        let decelerationFactor = decelerationRate.rawValue
        let decay = exp(UX.bounceDecayRate * interval)
        let deceleration = pow(decelerationFactor, interval)
        var offset = restingOffset + decay * (offset - restingOffset)
        offset += decelerationFactor * decay * velocity * (1 - deceleration) / (1 - decelerationFactor)
        velocity *= deceleration * decay
        
        if abs(offset - restingOffset) < UX.bounceSettleDistance {
            velocity = 0
            return restingOffset
        }
        return offset
    }
}
