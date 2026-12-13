//
//  TabOverview+Swipe.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

extension TabOverview {
    // MARK: - Swipe Presentation
    
    func beginSwipePresentation(isHorizontal: Bool) {
        syncItems()
        isSwipePresenting = true
        keepsBrowserChromeUntilDismissal = true
        setPresentedTabLayout(.row)
        beginInteractivePresentation(offset: .zero, scale: 1)
        setBrowserToolbarsHidden(!isHorizontal)
    }
    
    func updateSwipePresentation(
        selectionProgress: CGFloat,
        selectsLaterTab: Bool,
        tabOverviewProgress: CGFloat,
        barOffset: CGPoint,
        isHorizontal: Bool,
        axisChanged: Bool
    ) {
        setToolbarAppearance(tabOverviewProgress > 1 ? .pending : .hidden)
        if axisChanged {
            setBrowserToolbarsHidden(!isHorizontal)
        }
        
        let scale = (targetScale(for: .grid) - 1) * tabOverviewProgress + 1
        var offsetX = (1 - scale) * bounds.width * 0.5 + barOffset.x
        if selectionProgress != 0, isHorizontal {
            let movesLeft = selectsLaterTab == (effectiveUserInterfaceLayoutDirection == .leftToRight)
            offsetX = (movesLeft ? -1 : 1) * bounds.width * selectionProgress * UX.swipeSelectionTravel
        }
        
        updateInteractivePresentation(
            offset: CGPoint(x: offsetX, y: (1 - scale) * bounds.height * 0.5 + scale * barOffset.y * 0.5),
            scale: scale,
            animated: axisChanged
        )
    }
    
    func endSwipePresentation(opensTabOverview: Bool) {
        endInteractivePresentation()
        if opensTabOverview {
            keepsBrowserChromeUntilDismissal = false
            setToolbarAppearance(.presented)
            setPresentedTabLayout(.grid)
        } else {
            dismiss(animated: true)
        }
        
        isSwipePresenting = false
    }
    
    func setInteractiveInsertionProgress(_ progress: CGFloat, forTabWithID tabID: UUID) {
        guard let item = items.first(where: { $0.tabID == tabID }), item.isIncoming else {
            return
        }
        
        item.interactiveInsertionProgress = progress
        item.isInteractivelyInserted = true
        setNeedsLayout()
    }
}
