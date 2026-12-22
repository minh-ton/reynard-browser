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
    func tabThumbnailController(_ controller: TabThumbnailController, captureGeometryFor tab: Tab) -> TabThumbnailController.CaptureGeometry?
    func tabThumbnailControllerCanCollapseToolbar(_ controller: TabThumbnailController) -> Bool
    func tabThumbnailController(
        _ controller: TabThumbnailController,
        renderThumbnailOf tab: Tab,
        completion: @escaping (UIImage?) -> Void
    )
}

final class TabThumbnailController {
    private enum UX {
        static let canvasMinimumAspectRatio: CGFloat = 1.5
        static let canvasExtraHeight: CGFloat = 200
        static let topBackdropPixels: CGFloat = 200
    }
    
    struct CaptureGeometry {
        let cropRect: CGRect
        let windowSize: CGSize
        let displayScale: CGFloat
        let backgroundColor: UIColor
    }
    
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
        
        let geometry = delegate.tabThumbnailController(self, captureGeometryFor: tab)
        delegate.tabThumbnailController(self, renderThumbnailOf: tab) { [weak self] renderedThumbnail in
            guard let renderedThumbnail, let geometry else {
                self?.finishCapture(of: tab, with: nil)
                return
            }
            
            Self.renderingQueue.async {
                let thumbnail = Self.renderCanvas(from: renderedThumbnail, geometry: geometry)
                DispatchQueue.main.async {
                    self?.finishCapture(of: tab, with: thumbnail)
                }
            }
        }
    }
    
    func captureBeforeHiding(_ tab: Tab) {
        guard delegate?.tabThumbnailControllerIsContentCovered(self) == false else {
            return
        }
        
        captureThumbnail(of: tab)
    }
    
    private static func renderCanvas(from image: UIImage, geometry: CaptureGeometry) -> UIImage {
        let windowSize = geometry.windowSize
        let cropRect = geometry.cropRect
        let visibleWidth = image.size.width * cropRect.width
        guard windowSize.width > 0, visibleWidth > 0 else {
            return image
        }
        
        let canvasHeight = max(windowSize.height, windowSize.width * UX.canvasMinimumAspectRatio)
        + UX.canvasExtraHeight - UX.topBackdropPixels / geometry.displayScale
        let topHeight = cropRect.minY * image.size.height
        let canvasSize = CGSize(width: visibleWidth, height: canvasHeight * visibleWidth / windowSize.width + topHeight)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = image.scale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: canvasSize, format: format).image { context in
            geometry.backgroundColor.setFill()
            context.fill(CGRect(origin: .zero, size: canvasSize))
            image.draw(in: CGRect(
                x: -cropRect.minX * image.size.width,
                y: 0,
                width: image.size.width,
                height: image.size.height
            ))
        }
    }
    
    private func finishCapture(of tab: Tab, with thumbnail: UIImage?) {
        if let thumbnail {
            store(thumbnail, for: tab)
        }
        
        pendingCompletions.removeValue(forKey: tab.id)?.forEach { $0(thumbnail) }
    }
    
    private func store(_ thumbnail: UIImage, for tab: Tab) {
        guard delegate?.tabThumbnailController(self, showsHomepageIn: tab) == true else {
            tabManager.updateThumbnail(thumbnail, for: tab)
            return
        }
        
        tabManager.tabs(for: tab.mode)
            .filter { homepageTab in
                let showsHomepage = delegate?.tabThumbnailController(self, showsHomepageIn: homepageTab) == true
                return showsHomepage && homepageTab.homepageShowsCardsOnly == tab.homepageShowsCardsOnly
            }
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
        let requiresToolbar = delegate?.tabThumbnailControllerCanCollapseToolbar(self) == false
        NavigationHistoryStore.shared.setRequiresToolbar(requiresToolbar, for: entry, in: tab.id)
        
        let history = tab.state.tabSessionState?.history.compactMap(\.identifier) ?? []
        delegate?.tabThumbnailController(self, renderThumbnailOf: tab) { [weak self] thumbnail in
            guard let thumbnail else {
                return
            }
            
            self?.tabManager.updateHistoryThumbnail(thumbnail, for: entry, in: history, of: tab)
        }
    }
}
