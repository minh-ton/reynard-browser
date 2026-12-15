//
//  HomepageRootViewController+FrequentlyVisited.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

extension HomepageRootViewController: FrequentlyVisitedRowDelegate {
    enum SiteMetadataState {
        case loading(Task<Void, Never>)
        case loaded(SiteMetadataSnapshot)
        
        func cancelLoad() {
            guard case let .loading(task) = self else {
                return
            }
            
            task.cancel()
        }
    }
    
    // MARK: - Frequently Visited
    
    func reloadFrequentlyVisitedSites() {
        frequentlyVisitedSites = historyStore.frequentSites(
            limit: Prefs.HomepageSettings.frequentlyVisitedSiteCount,
            minVisitCount: 3
        ).items
        let retainedURLs = Set(frequentlyVisitedSites.map(\.url))
        siteMetadataStates = siteMetadataStates.filter { url, state in
            if retainedURLs.contains(url) {
                return true
            }
            
            state.cancelLoad()
            return false
        }
        
        metadataStore.prune(keeping: frequentlyVisitedSites.map(\.url))
    }
    
    func configureFrequentlyVisitedSiteCell(_ cell: FrequentlyVisitedSiteCollectionViewCell, url: URL) {
        guard let site = frequentlyVisitedSite(url: url) else {
            return
        }
        
        cell.configure(site: site, metadata: metadata(for: site))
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
    
    func cancelMetadataLoads() {
        siteMetadataStates.values.forEach { $0.cancelLoad() }
    }
    
    private func frequentlyVisitedSite(url: URL) -> HistorySiteSnapshot? {
        return frequentlyVisitedSites.first { $0.url == url }
    }
    
    // MARK: - Metadata
    
    private func metadata(for site: HistorySiteSnapshot) -> SiteMetadataSnapshot? {
        if case let .loaded(metadata) = siteMetadataStates[site.url] {
            return metadata
        }
        
        if let cachedMetadata = metadataStore.cachedMetadata(for: site.url) {
            siteMetadataStates[site.url] = .loaded(cachedMetadata)
            return cachedMetadata
        }
        
        loadMetadata(for: site.url)
        return nil
    }
    
    private func loadMetadata(for url: URL) {
        guard siteMetadataStates[url] == nil else {
            return
        }
        
        let task = Task { [weak self] in
            guard let self else {
                return
            }
            
            let metadata = await self.metadataStore.metadata(for: url)
            guard !Task.isCancelled else {
                return
            }
            
            await MainActor.run {
                guard let metadata,
                      self.frequentlyVisitedSite(url: url) != nil else {
                    self.siteMetadataStates[url] = nil
                    return
                }
                
                self.siteMetadataStates[url] = .loaded(metadata)
                if let indexPath = self.dataSource.indexPath(for: .frequentlyVisited),
                   let cell = self.collectionView.cellForItem(at: indexPath) as? FrequentlyVisitedRowCollectionViewCell {
                    cell.reconfigureSite(url: url)
                }
            }
        }
        
        siteMetadataStates[url] = .loading(task)
    }
}
