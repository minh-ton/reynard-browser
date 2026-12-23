//
//  BookmarkStateController.swift
//  Reynard
//
//  Created by Minh Ton on 23/12/26.
//

import Foundation

final class BookmarkStateController {
    private let onStateChange: (BookmarkState?) -> Void
    private var url: URL?
    private var state: BookmarkState?
    private var lookupTask: Task<Void, Never>?
    
    init(onStateChange: @escaping (BookmarkState?) -> Void) {
        self.onStateChange = onStateChange
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(bookmarkStoreDidChange),
            name: .bookmarkStoreDidChange,
            object: nil
        )
    }
    
    // MARK: - State
    
    func state(for url: URL?) -> BookmarkState? {
        return state?.url == url ? state : nil
    }
    
    func update(for url: URL?) {
        self.url = url
        lookupTask?.cancel()
        guard let url else {
            setState(nil)
            return
        }
        
        lookupTask = Task { [weak self] in
            let state = await BookmarkStore.shared.bookmarkState(for: url)
            guard !Task.isCancelled else {
                return
            }
            
            self?.setState(state)
        }
    }
    
    private func setState(_ state: BookmarkState?) {
        guard self.state != state else {
            return
        }
        
        self.state = state
        onStateChange(state)
    }
    
    // MARK: - Notifications
    
    @objc private func bookmarkStoreDidChange() {
        update(for: url)
    }
}
