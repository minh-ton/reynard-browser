//
//  TabThumbnailController.swift
//  Reynard
//
//  Created by Minh Ton on 11/12/26.
//

import GeckoView
import UIKit

protocol TabThumbnailControllerDelegate: AnyObject {
    func tabThumbnailControllerIsContentCovered(_ controller: TabThumbnailController) -> Bool
    func tabThumbnailController(_ controller: TabThumbnailController, showsHomepageIn tab: Tab) -> Bool
    func tabThumbnailController(
        _ controller: TabThumbnailController,
        renderThumbnailOf tab: Tab,
        completion: @escaping (UIImage?) -> Void
    )
}

final class TabThumbnailController {
    static let thumbnailScale: CGFloat = 1 / 1.5
    static let renderingQueue = DispatchQueue(label: "com.minh-ton.Reynard.TabThumbnailController.RenderingQueue", qos: .userInitiated)
    
    private weak var delegate: TabThumbnailControllerDelegate?
    private unowned let tabManager: TabManager
    private var pendingCompletions: [UUID: [(UIImage?) -> Void]] = [:]
    private var capturedHistoryEntries: [UUID: GeckoSessionHistoryIdentifier] = [:]
    
    init(delegate: TabThumbnailControllerDelegate?, tabManager: TabManager) {
        self.delegate = delegate
        self.tabManager = tabManager
    }
    
    // MARK: - Tab Thumbnails
    
    func captureThumbnail(of tab: Tab, completion: ((UIImage?) -> Void)? = nil) {
        guard !tab.state.loadingState.isLoading,
              let delegate else {
            completion?(nil)
            return
        }
        
        let isCapturing = pendingCompletions[tab.id] != nil
        pendingCompletions[tab.id, default: []].append { completion?($0) }
        guard !isCapturing else {
            return
        }
        
        delegate.tabThumbnailController(self, renderThumbnailOf: tab) { [weak self] thumbnail in
            if let thumbnail {
                self?.store(thumbnail, for: tab)
            }
            self?.pendingCompletions.removeValue(forKey: tab.id)?.forEach { $0(thumbnail) }
        }
    }
    
    func captureBeforeHiding(_ tab: Tab) {
        guard delegate?.tabThumbnailControllerIsContentCovered(self) == false else {
            return
        }
        
        captureThumbnail(of: tab)
    }
    
    private func store(_ thumbnail: UIImage, for tab: Tab) {
        guard delegate?.tabThumbnailController(self, showsHomepageIn: tab) == true else {
            tabManager.updateThumbnail(thumbnail, for: tab)
            return
        }
        
        tabManager.tabs(for: tab.mode)
            .filter { delegate?.tabThumbnailController(self, showsHomepageIn: $0) == true }
            .forEach { tabManager.updateThumbnail(thumbnail, for: $0) }
    }
    
    // MARK: - History Thumbnails
    
    func captureHistoryThumbnail(of tab: Tab) {
        guard let entry = tab.state.displayedHistoryEntry else {
            return
        }
        
        capturedHistoryEntries[tab.id] = entry
        captureHistoryThumbnail(of: tab, for: entry)
    }
    
    func locationWillChange(in tab: Tab, to url: String) {
        let capturedEntry = capturedHistoryEntries.removeValue(forKey: tab.id)
        guard let currentURL = tab.url,
              currentURL != url,
              let entry = tab.state.displayedHistoryEntry,
              entry != capturedEntry else {
            return
        }
        
        captureHistoryThumbnail(of: tab, for: entry)
    }
    
    private func captureHistoryThumbnail(of tab: Tab, for entry: GeckoSessionHistoryIdentifier) {
        let history = tab.state.tabSessionState?.history.compactMap(\.identifier) ?? []
        delegate?.tabThumbnailController(self, renderThumbnailOf: tab) { [weak self] thumbnail in
            guard let thumbnail else {
                return
            }
            
            self?.tabManager.updateHistoryThumbnail(thumbnail, for: entry, in: history, of: tab)
        }
    }
}
