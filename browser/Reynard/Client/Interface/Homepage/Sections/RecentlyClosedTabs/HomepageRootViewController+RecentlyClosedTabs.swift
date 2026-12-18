//
//  HomepageRootViewController+RecentlyClosedTabs.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

extension HomepageRootViewController {
    // MARK: - Recently Closed Tabs
    
    func reloadRecentlyClosedTabs() {
        recentlyClosedTabs = tabStore.recentlyClosedTabs(limit: Prefs.HomepageSettings.recentlyClosedTabLimit)
    }
    
    func configureRecentlyClosedTabCell(_ cell: RecentlyClosedTabCollectionViewCell, id: UUID) {
        guard let tab = recentlyClosedTab(id: id) else {
            return
        }
        
        cell.setUsesVibrantAppearance(usesVibrantAppearance)
        cell.configure(tab: tab)
    }
    
    func recentlyClosedTabContextMenuConfiguration(id: UUID, sourceView: UIView) -> UIContextMenuConfiguration? {
        guard let tab = recentlyClosedTab(id: id) else {
            return nil
        }
        
        return RecentlyCloseTabItemActions.configuration(
            for: tab,
            url: tab.url.flatMap(URL.init(string:)),
            shareLink: { [weak self, weak sourceView] url in
                guard let sourceView else {
                    return
                }
                
                self?.delegate?.homepageDidRequestShareURL(url, sourceView: sourceView)
            },
            removeTab: { [weak self] in
                self?.tabStore.removeRecentlyClosedTab(id: tab.id)
            }
        )
    }
    
    private func recentlyClosedTab(id: UUID) -> TabManagementStore.RecentlyClosedTabSnapshot? {
        return recentlyClosedTabs.first { $0.id == id }
    }
}
