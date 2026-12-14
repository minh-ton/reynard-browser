//
//  TabBarHoverPreviewController.swift
//  Reynard
//
//  Created by Minh Ton on 14/12/26.
//

import UIKit

protocol TabBarHoverPreviewControllerDelegate: AnyObject {
    func hoverPreviewController(_ controller: TabBarHoverPreviewController, showPreviewFor item: TabBarItem)
    func hoverPreviewControllerDismissPreview(_ controller: TabBarHoverPreviewController)
}

final class TabBarHoverPreviewController {
    private enum UX {
        static let showDelay: TimeInterval = 0.6
        static let switchGracePeriod: TimeInterval = 0.5
        static let disabledHoverDuration: TimeInterval = 0.5
    }
    
    weak var delegate: TabBarHoverPreviewControllerDelegate?
    
    private let hoverRecognizer: UIHoverGestureRecognizer
    private weak var previewedItem: TabBarItem?
    private var showTimer: Timer?
    private var disableHoverTimer: Timer?
    private var lastDismissalTime: CFAbsoluteTime = 0
    
    init(hoverRecognizer: UIHoverGestureRecognizer) {
        self.hoverRecognizer = hoverRecognizer
    }
    
    // MARK: - Updates
    
    func update(with item: TabBarItem?) {
        guard let item else {
            cancel(withGracePeriod: true)
            return
        }
        
        guard previewedItem !== item else {
            return
        }
        
        let isWithinGracePeriod = CFAbsoluteTimeGetCurrent() - lastDismissalTime < UX.switchGracePeriod
        if previewedItem != nil || isWithinGracePeriod {
            showPreview(for: item)
            return
        }
        
        showTimer?.invalidate()
        showTimer = Timer.scheduledTimer(withTimeInterval: UX.showDelay, repeats: false) { [weak self, weak item] _ in
            guard let item else {
                return
            }
            
            self?.showPreview(for: item)
        }
    }
    
    func cancel(withGracePeriod: Bool) {
        showTimer?.invalidate()
        showTimer = nil
        let startsGracePeriod = withGracePeriod && previewedItem != nil
        lastDismissalTime = startsGracePeriod ? CFAbsoluteTimeGetCurrent() : 0
        previewedItem = nil
        delegate?.hoverPreviewControllerDismissPreview(self)
    }
    
    func dismiss() {
        cancel(withGracePeriod: false)
        temporarilyDisableHover()
    }
    
    private func showPreview(for item: TabBarItem) {
        showTimer?.invalidate()
        showTimer = nil
        previewedItem = item
        delegate?.hoverPreviewController(self, showPreviewFor: item)
    }
    
    private func temporarilyDisableHover() {
        if let disableHoverTimer, disableHoverTimer.isValid {
            disableHoverTimer.fireDate = Date(timeIntervalSinceNow: UX.disabledHoverDuration)
            return
        }
        
        hoverRecognizer.isEnabled = false
        disableHoverTimer = Timer.scheduledTimer(withTimeInterval: UX.disabledHoverDuration, repeats: false) { [weak self] _ in
            self?.hoverRecognizer.isEnabled = true
            self?.disableHoverTimer = nil
        }
    }
}
