//
//  TabOverview+Geometry.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

extension TabOverview {
    enum TabLayout {
        case grid
        case row
        
        var itemSpacing: CGFloat {
            return self == .grid ? 0.1 : 0.067
        }
    }
    
    enum InsertionStyle {
        case none
        case grow
        case recede
    }
    
    // MARK: - Grid Metrics
    
    func thumbnailScale(itemCount: Int) -> CGFloat {
        guard presentedTabLayout == .grid else {
            return 1
        }
        
        let width = bounds.width
        let insetWidth = bounds.inset(by: safeAreaInsets).width
        let totalWidth = totalWidthOfItems(count: itemCount)
        guard insetWidth > 0, width > 0 else {
            return UX.minimumThumbnailScale
        }
        
        let spacing = presentedTabLayout.itemSpacing
        return max(totalWidth / insetWidth, (totalWidth + width * 2 * spacing) / width, UX.minimumThumbnailScale)
    }
    
    func thumbnailScale(itemCount: Int, layout: TabLayout) -> CGFloat {
        let previousLayout = presentedTabLayout
        presentedTabLayout = layout
        defer {
            presentedTabLayout = previousLayout
        }
        
        return thumbnailScale(itemCount: itemCount)
    }
    
    func targetScale(for layout: TabLayout) -> CGFloat {
        return 1 / thumbnailScale(itemCount: items.count, layout: layout)
    }
    
    var tabsPerRow: Int {
        guard presentedTabLayout == .grid else {
            return Int.max
        }
        
        return Self.tabsPerRow(for: bounds, isAccessibilityContentSize: isAccessibilityContentSize)
    }
    
    static func tabsPerRow(for bounds: CGRect, isAccessibilityContentSize: Bool) -> Int {
        let maximumCount: Int
        if isAccessibilityContentSize {
            maximumCount = bounds.width > 900 ? 3 : 2
        } else {
            maximumCount = bounds.width >= 981 ? 4 : 3
        }
        
        let minimumWidth = minimumThumbnailWidth(for: bounds) * 1.1
        let fittingCount = Int(floor(bounds.width / minimumWidth))
        return min(max(fittingCount, 2), maximumCount)
    }
    
    static func minimumThumbnailWidth(for bounds: CGRect) -> CGFloat {
        guard bounds.height <= 1194 else {
            return 195 - 10
        }
        
        let isWide = bounds.height > 0 && bounds.width / bounds.height > 2
        return 195 + (isWide ? 30 : 0)
    }
    
    func totalWidthOfItems(count: Int) -> CGFloat {
        let columnCount = CGFloat(max(min(tabsPerRow, count), 1))
        return bounds.width * columnCount + bounds.width * (columnCount - 1) * presentedTabLayout.itemSpacing
    }
    
    var itemSnapshotsPreserveAspectRatio: Bool {
        return bounds.height > 0 && bounds.width / bounds.height > 1.6
    }
    
    var itemReferenceBounds: CGRect {
        var referenceBounds = Self.itemReferenceBounds(for: bounds)
        if itemSnapshotsPreserveAspectRatio {
            let titleSpace = UX.titlePadding.top + TabOverviewItemView.titleHeight + UX.titlePadding.bottom
            let scale = thumbnailScale(itemCount: items.count, layout: .grid)
            referenceBounds.size.height += max(titleSpace * scale - itemHeaderHeight, 0)
        }
        return referenceBounds
    }
    
    static func itemReferenceBounds(for bounds: CGRect) -> CGRect {
        return CGRect(origin: bounds.origin, size: CGSize(width: bounds.width, height: min(bounds.height, bounds.width * 1.5)))
    }
    
    // MARK: - Locations
    
    func rect(for location: TabOverviewLocation) -> CGRect {
        let referenceBounds = itemReferenceBounds
        let scale = exp(location.logScale)
        return roundToPixels(CGRect(
            x: -location.offset.x / scale,
            y: -location.offset.y / scale,
            width: referenceBounds.width / scale,
            height: referenceBounds.height / scale
        ))
    }
    
    func targetLocation(for item: TabOverviewItem, in items: [TabOverviewItem]) -> TabOverviewLocation {
        let index = items.firstIndex { $0 === item } ?? 0
        return targetLocation(forItemAt: index, itemCount: items.count, insertionStyle: .none)
    }
    
    func targetLocation(forItemAt index: Int, itemCount: Int, insertionStyle: InsertionStyle) -> TabOverviewLocation {
        var scale = thumbnailScale(itemCount: itemCount)
        let columnCount = tabsPerRow
        let referenceBounds = itemReferenceBounds
        var cellWidth = referenceBounds.width / scale
        let cellHeight = referenceBounds.height / scale
        let spacing = presentedTabLayout.itemSpacing
        let column = index % columnCount
        let row = index / columnCount
        
        var x = referenceBounds.minX + (cellWidth + cellWidth * spacing) * CGFloat(column)
        var y = referenceBounds.minY
        if presentedTabLayout == .grid {
            x += (referenceBounds.width - totalWidthOfItems(count: itemCount) / scale) * 0.5
            y += safeAreaInsets.top + cellWidth * spacing + barInsets
        }
        y += (cellHeight + cellWidth * spacing) * CGFloat(row)
        
        if insertionStyle == .grow, presentationState != .dismissing {
            let growScale = UX.insertionScale / scale
            let shrink = 1 - 1 / growScale
            if column < max(items.count, 1) {
                x += shrink * cellWidth * 0.5
            }
            y += shrink * cellHeight * 0.5
            cellWidth /= growScale
            scale *= growScale
        }
        
        if effectiveUserInterfaceLayoutDirection == .rightToLeft {
            x = referenceBounds.width - x - cellWidth
        }
        
        return TabOverviewLocation(
            offset: CGPoint(x: scale * -x, y: scale * -y),
            zOffset: insertionStyle == .recede ? UX.insertionZOffset : 0,
            logScale: log(scale)
        )
    }
    
    func targetLocationCentered(on location: TabOverviewLocation) -> TabOverviewLocation {
        let scrollBounds = self.scrollBounds
        let itemRect = rect(for: location)
        let rect = itemRect.insetBy(
            dx: min(itemRect.width - scrollBounds.width, 0) / 2,
            dy: min(itemRect.height - scrollBounds.height, 0) / 2
        )
        var y = -rect.minY
        if itemSnapshotsPreserveAspectRatio {
            y += (UX.titlePadding.top + TabOverviewItemView.titleHeight + UX.titlePadding.bottom) * 0.5
        }
        return TabOverviewLocation(offset: CGPoint(x: -rect.minX, y: y), zOffset: 0, logScale: 0)
    }
    
    func rescaleLocation(_ location: TabOverviewLocation, centeringAt logScale: CGFloat) -> TabOverviewLocation {
        let scale = exp(logScale - location.logScale)
        let center = CGPoint(x: bounds.width * 0.5, y: bounds.height * 0.5)
        return TabOverviewLocation(
            offset: CGPoint(
                x: center.x + scale * (location.offset.x - center.x),
                y: center.y + scale * (location.offset.y - center.y)
            ),
            zOffset: location.zOffset,
            logScale: logScale
        )
    }
    
    func closestItem(to location: TabOverviewLocation) -> TabOverviewItem? {
        return closestItem { item in
            let itemLocation = targetLocation(for: item, in: items)
            let rescaled = rescaleLocation(location, centeringAt: itemLocation.logScale)
            let dx = itemLocation.offset.x - rescaled.offset.x
            let dy = itemLocation.offset.y - rescaled.offset.y
            return dx * dx + dy * dy
        }
    }
    
    func closestItem(distance: (TabOverviewItem) -> CGFloat) -> TabOverviewItem? {
        return items.min { distance($0) < distance($1) }
    }
    
    var bottomEdgeOfTabs: CGFloat {
        let lastIndex = max(items.count - 1, 0)
        return rect(for: targetLocation(forItemAt: lastIndex, itemCount: items.count, insertionStyle: .none)).maxY
    }
    
    // MARK: - Scrolling
    
    var scrollBounds: CGRect {
        switch presentedTabLayout {
        case .row:
            return bounds
        case .grid:
            var scrollBounds = bounds
            scrollBounds.size.height -= safeAreaInsets.bottom + (toolbarPosition == .bottom ? headerHeight : 0)
            return scrollBounds
        }
    }
    
    var contentSize: CGSize {
        let referenceBounds = itemReferenceBounds
        switch presentedTabLayout {
        case .row:
            let count = CGFloat(items.count)
            return CGSize(
                width: referenceBounds.width * count + referenceBounds.width * presentedTabLayout.itemSpacing * (count - 1),
                height: referenceBounds.height
            )
        case .grid:
            let spacing = referenceBounds.width * presentedTabLayout.itemSpacing / thumbnailScale(itemCount: items.count)
            let dismissalSpace = presentationState == .dismissing ? bounds.height - referenceBounds.height : 0
            return CGSize(width: referenceBounds.width, height: bottomEdgeOfTabs + spacing + max(dismissalSpace, 0))
        }
    }
    
    func constrainedLocation(_ location: TabOverviewLocation) -> TabOverviewLocation {
        let scrollBounds = self.scrollBounds
        let contentSize = self.contentSize
        let minimumContent = CGRect(origin: scrollBounds.origin, size: contentSize).grown(to: scrollBounds.size, keepsVerticalOrigin: true)
        let scale = exp(location.logScale)
        var content = CGRect(
            x: minimumContent.minX,
            y: minimumContent.minY,
            width: scale * minimumContent.width,
            height: scale * minimumContent.height
        ).grown(to: scrollBounds.size, keepsVerticalOrigin: false)
        if effectiveUserInterfaceLayoutDirection == .rightToLeft {
            content.origin.x -= content.width - scale * itemReferenceBounds.width
        }
        
        let visible = CGRect(origin: CGPoint(x: -location.offset.x, y: -location.offset.y), size: scrollBounds.size)
        let leftOvershoot = max(content.minX - visible.minX, 0)
        let topOvershoot = max(content.minY - visible.minY, 0)
        let rightOvershoot = max(visible.maxX - content.maxX, 0)
        let bottomOvershoot = max(visible.maxY - content.maxY, 0)
        return TabOverviewLocation(
            offset: CGPoint(
                x: location.offset.x - leftOvershoot + rightOvershoot,
                y: location.offset.y - topOvershoot + bottomOvershoot
            ),
            zOffset: location.zOffset,
            logScale: location.logScale
        )
    }
    
    func rubberBandedOffset(_ offset: CGPoint) -> CGPoint {
        let constrained = constrainedLocation(TabOverviewLocation(offset: offset, zOffset: 0, logScale: interpolatedLocation.location.logScale))
        let scrollBounds = self.scrollBounds
        return CGPoint(
            x: TabOverviewMath.rubberBand(offset.x, bound: constrained.offset.x, range: scrollBounds.width),
            y: TabOverviewMath.rubberBand(offset.y, bound: constrained.offset.y, range: scrollBounds.height)
        )
    }
    
    func offsetRemovingRubberBand(_ offset: CGPoint) -> CGPoint {
        let constrained = constrainedLocation(TabOverviewLocation(offset: offset, zOffset: 0, logScale: interpolatedLocation.location.logScale))
        let scrollBounds = self.scrollBounds
        return CGPoint(
            x: TabOverviewMath.removeRubberBand(offset.x, bound: constrained.offset.x, range: scrollBounds.width),
            y: TabOverviewMath.removeRubberBand(offset.y, bound: constrained.offset.y, range: scrollBounds.height)
        )
    }
    
    // MARK: - Transition Progress
    
    func currentScalePercentage(for location: TabOverviewLocation?) -> CGFloat {
        guard presentedTabLayout != .row, presentationState != .hidden else {
            return 0
        }
        
        let gridLogScale = log(thumbnailScale(itemCount: items.count))
        let itemLogScale = location?.logScale ?? gridLogScale
        guard gridLogScale != 0 else {
            return 1
        }
        
        var percentage = (itemLogScale - interpolatedLocation.location.logScale) / gridLogScale
        if percentage < 0 {
            percentage /= 1 - percentage
        }
        if percentage > 1 {
            percentage = (percentage - 1) / percentage + 1
        }
        return percentage
    }
    
    func snapshotFadePercentage(for location: TabOverviewLocation?) -> CGFloat {
        let progress = TabOverviewMath.clampPercent(currentScalePercentage(for: location), 0.25, 0.75)
        return progress * progress * progress * (progress * (progress * 6 - 15) + 10)
    }
    
    func titleViewSquishPercentage(for location: TabOverviewLocation?) -> CGFloat {
        guard presentedTabLayout == .grid else {
            return 0
        }
        
        return TabOverviewMath.clampPercent(currentScalePercentage(for: location), 0.7, 1)
    }
    
    func cornerRadius(for location: TabOverviewLocation?, scale: CGFloat) -> CGFloat {
        let displayCornerRadius = self.displayCornerRadius
        let usesRow = presentedTabLayout == .row
        
        let previousLayout = presentedTabLayout
        presentedTabLayout = .grid
        let gridPercentage = currentScalePercentage(for: location)
        presentedTabLayout = previousLayout
        
        let minimumPercentage: CGFloat = displayCornerRadius != 0 || usesRow ? 0 : 0.75
        let progress = TabOverviewMath.clampPercent(gridPercentage, minimumPercentage, usesRow ? 0.1 : 1)
        
        var cardProgress: CGFloat = 0
        if !isPresentingInteractively {
            if presentationState == .dismissing {
                cardProgress = progress >= 1 ? 1 : 0
            } else {
                cardProgress = progress > 0 ? 1 : 0
            }
        }
        let displayCornerScale = isPresentingInteractively ? exp(location?.logScale ?? 0) : scale
        return cardProgress * UX.gridCornerRadius + displayCornerRadius / displayCornerScale * (1 - cardProgress)
    }
}

private extension CGRect {
    func grown(to size: CGSize, keepsVerticalOrigin: Bool) -> CGRect {
        var rect = self
        if rect.width < size.width {
            rect.origin.x -= (size.width - rect.width) * 0.5
            rect.size.width = size.width
        }
        if rect.height < size.height {
            if !keepsVerticalOrigin {
                rect.origin.y -= (size.height - rect.height) * 0.5
            }
            rect.size.height = size.height
        }
        return rect
    }
}
