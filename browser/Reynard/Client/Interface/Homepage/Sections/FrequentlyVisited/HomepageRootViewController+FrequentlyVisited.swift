//
//  HomepageRootViewController+FrequentlyVisited.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

extension HomepageRootViewController {
    // MARK: - Frequently Visited
    
    func reloadFrequentlyVisitedSites() {
        let sites = historyStore.frequentSites(limit: Prefs.HomepageSettings.frequentlyVisitedSiteCount)
        guard sites != frequentlyVisitedSites else {
            return
        }
        
        sites.forEach { metadataStore.retainMetadata(for: $0.url) }
        frequentlyVisitedSites.forEach { metadataStore.releaseMetadata(for: $0.url) }
        frequentlyVisitedSites = sites
        
        let retainedURLs = Set(frequentlyVisitedSites.map(\.url))
        siteMetadata = siteMetadata.filter { url, _ in
            return retainedURLs.contains(url)
        }
    }
    
    func configureFrequentlyVisitedSiteCell(_ cell: FrequentlyVisitedSiteCollectionViewCell, url: URL) {
        guard let site = frequentlyVisitedSite(url: url) else {
            return
        }
        
        cell.setUsesVibrantAppearance(usesVibrantAppearance)
        cell.configure(site: site, metadata: siteMetadata[url])
        requestMetadata(for: site)
    }
    
    func frequentlyVisitedSiteContextMenuConfiguration(url: URL, sourceView: UIView) -> UIContextMenuConfiguration? {
        guard let site = frequentlyVisitedSite(url: url) else {
            return nil
        }
        
        return FrequentlyVisitedSiteActions.configuration(
            for: site,
            openInNewTab: { [weak self] in
                self?.delegate?.homepageDidRequestOpenURL(site.url, disposition: .newTab)
            },
            openInNewPrivateTab: { [weak self] in
                self?.delegate?.homepageDidRequestOpenURL(site.url, disposition: .newPrivateTab)
            },
            shareLink: { [weak self, weak sourceView] url in
                guard let sourceView else {
                    return
                }
                
                self?.delegate?.homepageDidRequestShareURL(url, sourceView: sourceView)
            },
            removeLink: { [weak self] in
                self?.delegate?.homepageDidRequestHideFromSuggestions(siteID: site.id)
            }
        )
    }
    
    func selectFrequentlyVisitedSite(url: URL) {
        delegate?.homepageDidRequestOpenURL(url, disposition: .currentTab)
    }
    
    func releaseFrequentlyVisitedMetadata() {
        frequentlyVisitedSites.forEach { metadataStore.releaseMetadata(for: $0.url) }
    }
    
    private func frequentlyVisitedSite(url: URL) -> HistorySiteSnapshot? {
        return frequentlyVisitedSites.first { $0.url == url }
    }
    
    // MARK: - Metadata
    
    private func requestMetadata(for site: HistorySiteSnapshot) {
        let url = site.url
        metadataStore.requestMetadata(for: url) { [weak self] metadata in
            guard let self,
                  let metadata,
                  let site = self.frequentlyVisitedSite(url: url),
                  self.siteMetadata[url] != metadata else {
                return
            }
            
            self.siteMetadata[url] = metadata
            guard let indexPath = self.dataSource.indexPath(for: .frequentlyVisitedSite(url)),
                  let cell = self.collectionView.cellForItem(at: indexPath) as? FrequentlyVisitedSiteCollectionViewCell else {
                return
            }
            
            cell.configure(site: site, metadata: metadata)
        }
    }
}
