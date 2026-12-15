//
//  TabOverview+ContextMenu.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

extension TabOverview: UIContextMenuInteractionDelegate {
    // MARK: - Configuration
    
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let item = item(at: location), item.dragState == .none else {
            return nil
        }
        
        let canShowMenu = !lastDecelerationWasInterrupted && presentationState == .presented
        guard canShowMenu, let dataSource, let tab = tab(for: item) else {
            return nil
        }
        
        let menu = TabContextMenu.make(for: tab, dataSource: dataSource)
        let previewProvider = TabContextMenu.previewProvider(for: tab, itemView: view(for: item), in: self, dataSource: dataSource)
        isShowingContextMenu = true
        return UIContextMenuConfiguration(identifier: tab.id as NSUUID, previewProvider: previewProvider) { _ in
            return menu
        }
    }
    
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionCommitAnimating
    ) {
        guard let item = item(for: configuration) else {
            return
        }
        
        animator.preferredCommitStyle = .dismiss
        animator.addCompletion { [weak self] in
            self?.dismiss(with: item)
        }
    }
    
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionAnimating?
    ) {
        guard let animator else {
            isShowingContextMenu = false
            return
        }
        
        animator.addCompletion { [weak self] in
            self?.isShowingContextMenu = false
        }
    }
    
    // MARK: - Previews
    
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        return item(for: configuration).flatMap(liftingPreview(for:))
    }
    
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForDismissingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        guard let item = item(for: configuration),
              let itemView = item.itemView,
              let snapshotView = itemView.snapshotView(afterScreenUpdates: false),
              let itemLocation = item.interpolatedLocation else {
            return nil
        }
        
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        let frame = itemView.frame
        let targetLocation = targetLocation(for: item, in: items)
        if targetLocation.logScale == itemLocation.location.logScale {
            itemLocation.reset(to: targetLocation)
            layOutDisplayedItem(item, forceVisible: false)
            if let itemView = view(for: item) {
                return UITargetedPreview(view: itemView.previewView, parameters: parameters)
            }
        }
        
        let target = UIPreviewTarget(
            container: scrollingContainerView,
            center: CGPoint(x: frame.midX, y: frame.midY),
            transform: CGAffineTransform(scaleX: 0, y: 0)
        )
        return UITargetedPreview(view: snapshotView, parameters: parameters, target: target)
    }
    
    private func item(for configuration: UIContextMenuConfiguration) -> TabOverviewItem? {
        guard let tabID = configuration.identifier as? UUID else {
            return nil
        }
        
        return items.first { $0.tabID == tabID }
    }
}
