//
//  TabBar+ContextMenu.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

extension TabBar: UIContextMenuInteractionDelegate {
    // MARK: - Configuration
    
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let item = item(at: convert(location, to: contentView)),
              item.dragState == .none,
              let dataSource,
              let tab = tab(for: item) else {
            return nil
        }
        
        let menu = TabContextMenu.make(for: tab, dataSource: dataSource)
        let previewProvider = TabContextMenu.previewProvider(for: tab, itemView: item.view, in: self, dataSource: dataSource)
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
            self?.activateItem(item)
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
        return item(for: configuration).flatMap(liftingPreview(for:))
    }
    
    private func item(for configuration: UIContextMenuConfiguration) -> TabBarItem? {
        guard let tabID = configuration.identifier as? UUID else {
            return nil
        }
        
        return items.first { $0.tabID == tabID }
    }
}
