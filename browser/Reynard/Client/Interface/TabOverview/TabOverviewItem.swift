//
//  TabOverviewItem.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

final class TabOverviewItem {
    private enum UX {
        static let snapshotAlphaDeceleration: CGFloat = 0.962
        static let topBackdropHeightDeceleration: CGFloat = 0.95
        static let valueDeceleration: CGFloat = 0.988
        static let percentEpsilon: CGFloat = 0.01
    }
    
    enum DragState {
        case none
        case lifted
        case dropped
        case dropping
    }
    
    let tabID: UUID
    var isPlaceholder = false
    var isClosing = false
    var isIncoming = false
    var isInteractivelyInserted = false
    var interactiveInsertionProgress: CGFloat = 0
    var isAlternate = false
    var dragState = DragState.none
    
    var interpolatedLocation: TabOverviewInterpolatedLocation?
    let snapshotAlpha = TabOverviewInterpolatedValue(value: 1, decelerationFactor: UX.snapshotAlphaDeceleration)
    let topBackdropHeight = TabOverviewInterpolatedValue(value: 0, decelerationFactor: UX.topBackdropHeightDeceleration)
    let cornerRadius = TabOverviewInterpolatedValue(value: 0, decelerationFactor: UX.valueDeceleration)
    let heightTransitionPercent = TabOverviewInterpolatedValue(value: 1, decelerationFactor: UX.valueDeceleration)
    let boundsLogScale = TabOverviewInterpolatedValue(value: 0, decelerationFactor: UX.valueDeceleration)
    
    var interpolatedValues: [TabOverviewInterpolatedValue] {
        return [snapshotAlpha, topBackdropHeight, cornerRadius, heightTransitionPercent, boundsLogScale]
    }
    
    var interpolatedValuesAreSteady: Bool {
        guard interpolatedLocation?.isInSteadyState(constraints: nil) ?? true else {
            return false
        }
        
        return interpolatedValues.allSatisfy(\.isInSteadyState)
    }
    
    private(set) var frame = CGRect.zero
    
    var alpha: CGFloat = 1 {
        didSet {
            if alpha != oldValue {
                updateItemView()
            }
        }
    }
    
    var renderedSnapshotAlpha: CGFloat = 1 {
        didSet {
            if renderedSnapshotAlpha != oldValue {
                updateItemView()
            }
        }
    }
    
    var dimmingAlpha: CGFloat = 0 {
        didSet {
            if dimmingAlpha != oldValue {
                updateItemView()
            }
        }
    }
    
    var isVisibleInTabOverview = false
    var closeStartLocation = TabOverviewLocation.zero
    var closeLastLayoutLocation = TabOverviewLocation.zero
    var isCloseSynchronized = false
    private(set) var itemView: TabOverviewItemView?
    var dropPreviewItemView: TabOverviewItemView?
    private(set) var borrowedContentView: UIView?
    
    init(tabID: UUID, isPlaceholder: Bool = false) {
        self.tabID = tabID
        self.isPlaceholder = isPlaceholder
        snapshotAlpha.epsilon = UX.percentEpsilon
        heightTransitionPercent.epsilon = UX.percentEpsilon
        boundsLogScale.epsilon = UX.percentEpsilon
    }
    
    func resetDecelerationFactors() {
        snapshotAlpha.decelerationFactor = UX.snapshotAlphaDeceleration
        topBackdropHeight.decelerationFactor = UX.topBackdropHeightDeceleration
        cornerRadius.decelerationFactor = UX.valueDeceleration
        heightTransitionPercent.decelerationFactor = UX.valueDeceleration
        boundsLogScale.decelerationFactor = UX.valueDeceleration
    }
    
    func configureInitialValues(usesRowLayout: Bool, cornerRadius radius: CGFloat, onePixel: CGFloat) {
        topBackdropHeight.epsilon = onePixel
        cornerRadius.epsilon = onePixel
        cornerRadius.reset(to: radius)
        heightTransitionPercent.reset(to: usesRowLayout ? 0 : 1)
        boundsLogScale.reset(to: 0)
    }
    
    // MARK: - Views
    
    func setFrame(_ frame: CGRect) {
        guard frame != self.frame else {
            return
        }
        
        self.frame = frame
        updateItemView()
    }
    
    func ensureItemView(in containerView: UIView, make: () -> TabOverviewItemView) -> TabOverviewItemView {
        if let itemView {
            if itemView.superview !== containerView {
                containerView.addSubview(itemView)
            }
            
            return itemView
        }
        
        let view = make()
        containerView.addSubview(view)
        itemView = view
        updateItemView()
        if let borrowedContentView {
            view.insertBorrowedContentView(borrowedContentView)
        }
        
        return view
    }
    
    func removeItemView() -> TabOverviewItemView? {
        let view = itemView
        view?.removeBorrowedContentView()
        view?.removeFromSuperview()
        itemView = nil
        return view
    }
    
    func setBorrowedContentView(_ view: UIView?) {
        itemView?.removeBorrowedContentView()
        borrowedContentView = view
        if let view {
            itemView?.insertBorrowedContentView(view)
        }
    }
    
    func updateItemView() {
        guard let itemView else {
            return
        }
        
        if dragState != .dropped {
            itemView.alpha = alpha
        }
        
        itemView.frame = frame
        itemView.snapshotView.alpha = renderedSnapshotAlpha
        itemView.dimmingView.alpha = dimmingAlpha
    }
}
