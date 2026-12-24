//
//  NavigationGestureController.swift
//  Reynard
//
//  Created by Minh Ton on 13/12/26.
//

import UIKit

protocol NavigationGestureControllerDelegate: AnyObject {
    func navigationGestureController(
        _ controller: NavigationGestureController,
        canSwipeIn direction: NavigationGestureController.Direction
    ) -> Bool
    func navigationGestureController(
        _ controller: NavigationGestureController,
        snapshotFor direction: NavigationGestureController.Direction
    ) -> UIImage?
    func navigationGestureControllerDidBeginNavigationGesture(_ controller: NavigationGestureController)
    func navigationGestureController(
        _ controller: NavigationGestureController,
        willEndNavigationGestureIn direction: NavigationGestureController.Direction,
        cancelled: Bool
    )
    func navigationGestureController(
        _ controller: NavigationGestureController,
        willEndNavigationGestureNavigatingIn direction: NavigationGestureController.Direction
    )
    func navigationGestureController(
        _ controller: NavigationGestureController,
        didEndNavigationGestureNavigatingIn direction: NavigationGestureController.Direction
    )
    func navigationGestureControllerDidRemoveSnapshot(_ controller: NavigationGestureController)
}

final class NavigationGestureController: NSObject, _UINavigationInteractiveTransitionBaseDelegate {
    enum Direction {
        case back
        case forward
    }
    
    private struct SnapshotRemovalEvents: OptionSet {
        let rawValue: Int
        
        static let navigationRender = SnapshotRemovalEvents(rawValue: 1 << 0)
        static let repaintAfterNavigation = SnapshotRemovalEvents(rawValue: 1 << 1)
    }
    
    weak var delegate: NavigationGestureControllerDelegate?
    
    private(set) var isActive = false
    private var outstandingSnapshotRemovalEvents: SnapshotRemovalEvents = []
    private var didCallWillEndSwipeGesture = false
    private var didCallEndSwipeGesture = false
    private var removeSnapshotImmediatelyWhenGestureEnds = false
    
    private let liveSwipeView: WebContentView
    private weak var gestureRecognizerView: UIView?
    private var backTransition: _UINavigationInteractiveTransitionBase!
    private var forwardTransition: _UINavigationInteractiveTransitionBase!
    private var trackpadGestureRecognizer: TrackpadPanGestureRecognizer?
    private var trackpadTransition: _UINavigationInteractiveTransitionBase?
    private var swipeTransitionContext: _UIViewControllerOneToOneTransitionContext?
    private var snapshotView: UIView?
    private var transitionContainerView: UIView?
    private var liveSwipeViewClippingView: UIView?
    
    init(gestureRecognizerView: UIView, liveSwipeView: WebContentView) {
        self.liveSwipeView = liveSwipeView
        self.gestureRecognizerView = gestureRecognizerView
        super.init()
        liveSwipeView.navigationGestureController = self
        
        backTransition = _UINavigationInteractiveTransitionBase(
            gestureRecognizerView: gestureRecognizerView,
            animator: nil,
            delegate: self
        )
        forwardTransition = _UINavigationInteractiveTransitionBase(
            gestureRecognizerView: gestureRecognizerView,
            animator: nil,
            delegate: self
        )
        forwardTransition.shouldReverseTranslation = true
        
        if #available(iOS 26.0, *) {
            backTransition.contentSwipeGestureRecognizer?.isEnabled = false
            forwardTransition.contentSwipeGestureRecognizer?.isEnabled = false
        }
        
        let isLeftToRight = UIView.userInterfaceLayoutDirection(
            for: gestureRecognizerView.semanticContentAttribute
        ) == .leftToRight
        (backTransition.gestureRecognizer as? UIScreenEdgePanGestureRecognizer)?.edges = isLeftToRight ? .left : .right
        (forwardTransition.gestureRecognizer as? UIScreenEdgePanGestureRecognizer)?.edges = isLeftToRight ? .right : .left
    }
    
    // MARK: - Interactive Transition Delegate
    
    func startInteractiveTransition(_ interactiveTransition: _UINavigationInteractiveTransitionBase) {
        beginSwipe(interactiveTransition, direction: direction(for: interactiveTransition))
    }
    
    func shouldBeginInteractiveTransition(_ interactiveTransition: _UINavigationInteractiveTransitionBase) -> Bool {
        guard !isActive else {
            return false
        }
        
        return delegate?.navigationGestureController(self, canSwipeIn: direction(for: interactiveTransition)) == true
    }
    
    func interactiveTransition(
        _ interactiveTransition: _UINavigationInteractiveTransitionBase,
        gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        return otherGestureRecognizer is UITapGestureRecognizer
    }
    
    func interactiveTransition(
        _ interactiveTransition: _UINavigationInteractiveTransitionBase,
        gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        return true
    }
    
    func gestureRecognizer(
        forInteractiveTransition interactiveTransition: _UINavigationInteractiveTransitionBase,
        withTarget target: Any,
        action: Selector
    ) -> UIPanGestureRecognizer {
        let recognizerClass = NSClassFromString("_UIParallaxTransitionPanGestureRecognizer") as! UIScreenEdgePanGestureRecognizer.Type
        let recognizer = recognizerClass.init(target: target, action: action)
        if #available(iOS 13.4, *) {
            recognizer.allowedScrollTypesMask = []
        }
        return recognizer
    }
    
    // MARK: - Trackpad Gestures
    
    var allowedTrackpadDirections: GeckoEdgeSwipeDirections {
        guard !isActive else {
            return []
        }
        
        var directions: GeckoEdgeSwipeDirections = []
        if delegate?.navigationGestureController(self, canSwipeIn: .back) == true {
            directions.insert(.left)
        }
        if delegate?.navigationGestureController(self, canSwipeIn: .forward) == true {
            directions.insert(.right)
        }
        return directions
    }
    
    func beginTrackpadGesture(_ direction: GeckoEdgeSwipeDirections) {
        guard !isActive, let gestureRecognizerView else {
            return
        }
        
        trackpadGestureRecognizer = TrackpadPanGestureRecognizer(view: gestureRecognizerView)
        trackpadTransition = direction.contains(.left) ? backTransition : forwardTransition
        handleTrackpadGesture(.began)
    }
    
    func changeTrackpadGesture(translation: CGPoint, timestamp: TimeInterval) {
        trackpadGestureRecognizer?.move(to: translation, at: timestamp)
        handleTrackpadGesture(.changed)
    }
    
    func endTrackpadGesture(at timestamp: TimeInterval) {
        trackpadGestureRecognizer?.end(at: timestamp)
        handleTrackpadGesture(.ended)
        trackpadGestureRecognizer = nil
        trackpadTransition = nil
    }
    
    func cancelTrackpadGesture() {
        handleTrackpadGesture(.cancelled)
        trackpadGestureRecognizer = nil
        trackpadTransition = nil
    }
    
    private func handleTrackpadGesture(_ state: UIGestureRecognizer.State) {
        guard let trackpadGestureRecognizer, let trackpadTransition else {
            return
        }
        
        trackpadGestureRecognizer.state = state
        trackpadTransition.handleNavigationTransition(trackpadGestureRecognizer)
    }
    
    // MARK: - Swipe Lifecycle
    
    private func beginSwipe(_ transition: _UINavigationInteractiveTransitionBase, direction: Direction) {
        guard !isActive, let superview = liveSwipeView.superview else {
            return
        }
        
        isActive = true
        delegate?.navigationGestureControllerDidBeginNavigationGesture(self)
        
        let liveSwipeViewFrame = liveSwipeView.thumbnailFrame(in: superview)
        let liveSwipeViewBounds = CGRect(origin: .zero, size: liveSwipeViewFrame.size)
        
        let snapshotViewController = UIViewController()
        let snapshotView = UIView(frame: liveSwipeViewBounds)
        snapshotView.isUserInteractionEnabled = false
        snapshotView.backgroundColor = .white
        if let snapshot = delegate?.navigationGestureController(self, snapshotFor: direction) {
            let snapshotLayer = CALayer()
            snapshotLayer.frame = liveSwipeViewBounds
            snapshotLayer.contents = snapshot.cgImage
            snapshotLayer.contentsGravity = .topLeft
            snapshotLayer.contentsScale = snapshot.scale
            snapshotView.layer.addSublayer(snapshotLayer)
        }
        snapshotViewController.view = snapshotView
        self.snapshotView = snapshotView
        
        let transitionContainerView = UIView(frame: liveSwipeViewFrame)
        let liveSwipeViewClippingView = UIView(frame: liveSwipeViewBounds)
        liveSwipeViewClippingView.clipsToBounds = true
        
        let portalViewClass = NSClassFromString("_UIPortalView") as! UIView.Type
        let livePortalView = portalViewClass.init(frame: liveSwipeViewBounds)
        livePortalView.setValue(liveSwipeView.contentContainerView, forKey: "sourceView")
        livePortalView.setValue(true, forKey: "hidesSourceView")
        
        superview.insertSubview(transitionContainerView, aboveSubview: liveSwipeView)
        transitionContainerView.addSubview(liveSwipeViewClippingView)
        liveSwipeViewClippingView.addSubview(livePortalView)
        self.transitionContainerView = transitionContainerView
        self.liveSwipeViewClippingView = liveSwipeViewClippingView
        
        let targetedViewController = UIViewController()
        targetedViewController.view = liveSwipeViewClippingView
        
        let animationController = _UINavigationParallaxTransition(
            currentOperation: direction == .back ? .pop : .push
        )
        
        let swipeTransitionContext = _UIViewControllerOneToOneTransitionContext()
        swipeTransitionContext.fromViewController = targetedViewController
        swipeTransitionContext.toViewController = snapshotViewController
        swipeTransitionContext.containerView = transitionContainerView
        swipeTransitionContext.fromStartFrame = liveSwipeViewBounds
        swipeTransitionContext.toEndFrame = liveSwipeViewBounds
        swipeTransitionContext.toStartFrame = .zero
        swipeTransitionContext.fromEndFrame = .zero
        swipeTransitionContext._animator = animationController
        swipeTransitionContext._interactor = transition
        swipeTransitionContext._setTransitionIs(inFlight: true)
        self.swipeTransitionContext = swipeTransitionContext
        didCallWillEndSwipeGesture = false
        didCallEndSwipeGesture = false
        removeSnapshotImmediatelyWhenGestureEnds = false
        swipeTransitionContext._transitionCoordinator().notifyWhenInteractionChanges { [weak self] context in
            guard !context.isInteractive else {
                return
            }
            
            self?.willEndSwipe(direction, cancelled: context.isCancelled)
        }
        swipeTransitionContext._completionHandler = { [weak self] context, didComplete in
            guard let self, let context, context === self.swipeTransitionContext else {
                return
            }
            
            self.endSwipe(direction, context: context, cancelled: !didComplete)
        }
        
        transition.animationController = animationController
        transition.startInteractiveTransition(swipeTransitionContext)
    }
    
    private func willEndSwipe(_ direction: Direction, cancelled: Bool) {
        didCallWillEndSwipeGesture = true
        delegate?.navigationGestureController(self, willEndNavigationGestureIn: direction, cancelled: cancelled)
        guard !cancelled else {
            return
        }
        
        outstandingSnapshotRemovalEvents = [.navigationRender, .repaintAfterNavigation]
        delegate?.navigationGestureController(self, willEndNavigationGestureNavigatingIn: direction)
    }
    
    private func endSwipe(
        _ direction: Direction,
        context: _UIViewControllerTransitionContext,
        cancelled: Bool
    ) {
        if !didCallWillEndSwipeGesture {
            willEndSwipe(direction, cancelled: cancelled)
        }
        
        didCallEndSwipeGesture = true
        
        context._setTransitionIs(inFlight: false)
        context._interactor = nil
        context._animator = nil
        
        if let snapshotView, let transitionContainerView {
            snapshotView.frame = transitionContainerView.frame
            transitionContainerView.superview?.insertSubview(snapshotView, aboveSubview: transitionContainerView)
        }
        liveSwipeViewClippingView?.removeFromSuperview()
        liveSwipeViewClippingView = nil
        transitionContainerView?.removeFromSuperview()
        transitionContainerView = nil
        
        guard !cancelled else {
            removeSwipeSnapshot()
            return
        }
        
        delegate?.navigationGestureController(self, didEndNavigationGestureNavigatingIn: direction)
        
        if removeSnapshotImmediatelyWhenGestureEnds {
            removeSwipeSnapshot()
        }
    }
    
    // MARK: - Snapshot Removal
    
    func navigationDidRender() {
        snapshotRemovalEventOccurred(.navigationRender)
    }
    
    func didRepaintAfterNavigation() {
        snapshotRemovalEventOccurred(.repaintAfterNavigation)
    }
    
    func reset() {
        removeSwipeSnapshot()
        resetState()
    }
    
    private func snapshotRemovalEventOccurred(_ event: SnapshotRemovalEvents) {
        guard outstandingSnapshotRemovalEvents.contains(event) else {
            return
        }
        
        outstandingSnapshotRemovalEvents.remove(event)
        if outstandingSnapshotRemovalEvents.isEmpty {
            removeSwipeSnapshot()
        }
    }
    
    private func removeSwipeSnapshot() {
        outstandingSnapshotRemovalEvents = []
        guard isActive else {
            return
        }
        
        guard didCallEndSwipeGesture else {
            removeSnapshotImmediatelyWhenGestureEnds = true
            return
        }
        
        resetState()
    }
    
    private func resetState() {
        snapshotView?.removeFromSuperview()
        snapshotView = nil
        swipeTransitionContext = nil
        guard isActive else {
            return
        }
        
        isActive = false
        delegate?.navigationGestureControllerDidRemoveSnapshot(self)
    }
    
    // MARK: - Transitions
    
    private func direction(for transition: _UINavigationInteractiveTransitionBase) -> Direction {
        return transition === backTransition ? .back : .forward
    }
}

private final class TrackpadPanGestureRecognizer: UIPanGestureRecognizer {
    private enum UX {
        static let minimumVelocitySampleDuration: TimeInterval = 0.001
        static let velocityResetDuration: TimeInterval = 0.13
        static let currentVelocityWeight: CGFloat = 0.2
        static let previousVelocityWeight: CGFloat = 0.8
    }
    
    private struct VelocitySample {
        let start: CGPoint
        let end: CGPoint
        let duration: TimeInterval
        
        var velocity: CGPoint {
            guard duration >= UX.minimumVelocitySampleDuration else {
                return .zero
            }
            
            return CGPoint(
                x: (end.x - start.x) / duration,
                y: (end.y - start.y) / duration
            )
        }
    }
    
    private final class ScrollEvent: NSObject {
        @objc let timestamp: TimeInterval
        
        init(timestamp: TimeInterval) {
            self.timestamp = timestamp
        }
    }
    
    private weak var trackedView: UIView?
    private var trackedState: UIGestureRecognizer.State = .possible
    private var translation: CGPoint = .zero
    private var timestamp: TimeInterval = 0
    private var velocitySample: VelocitySample?
    private var previousVelocitySample: VelocitySample?
    
    init(view: UIView) {
        trackedView = view
        super.init(target: nil, action: nil)
    }
    
    override var view: UIView? {
        return trackedView
    }
    
    override var state: UIGestureRecognizer.State {
        get {
            return trackedState
        }
        set {
            trackedState = newValue
        }
    }
    
    override func translation(in view: UIView?) -> CGPoint {
        return translation
    }
    
    override func velocity(in view: UIView?) -> CGPoint {
        guard let velocitySample else {
            return .zero
        }
        
        let velocity = velocitySample.velocity
        guard let previousVelocitySample,
              previousVelocitySample.duration > TimeInterval(Float.ulpOfOne) else {
            return velocity
        }
        
        let previousVelocity = previousVelocitySample.velocity
        return CGPoint(
            x: velocity.x * UX.currentVelocityWeight + previousVelocity.x * UX.previousVelocityWeight,
            y: velocity.y * UX.currentVelocityWeight + previousVelocity.y * UX.previousVelocityWeight
        )
    }
    
    @objc(_activeEvents)
    func activeEvents() -> NSSet {
        return NSSet(object: ScrollEvent(timestamp: timestamp))
    }
    
    func move(to translation: CGPoint, at timestamp: TimeInterval) {
        let duration = timestamp - self.timestamp
        if duration > 0 {
            previousVelocitySample = velocitySample
            velocitySample = VelocitySample(start: self.translation, end: translation, duration: duration)
        }
        self.translation = translation
        self.timestamp = timestamp
    }
    
    func end(at timestamp: TimeInterval) {
        if timestamp - self.timestamp > UX.velocityResetDuration {
            velocitySample = nil
            previousVelocitySample = nil
        }
        self.timestamp = timestamp
    }
}
