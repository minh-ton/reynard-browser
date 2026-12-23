//
//  HomepageRootViewController+Favorites.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

protocol FavoriteCollectionViewCell: UICollectionViewCell {
    var contextMenuPreviewView: UIView { get }
}

extension FavoriteSiteCollectionViewCell: FavoriteCollectionViewCell {}

extension FavoriteFolderCollectionViewCell: FavoriteCollectionViewCell {}

extension HomepageRootViewController {
    // MARK: - Favorites
    
    var displayedFavoriteItems: [BookmarkContentSnapshot] {
        guard hasExpandableFavorites,
              !showsExpandedFavorites else {
            return favoriteItems
        }
        
        return Array(favoriteItems.prefix(collapsedFavoriteItemLimit))
    }
    
    var favoritesExpansionButtonTitle: String? {
        guard hasExpandableFavorites else {
            return nil
        }
        
        return showsExpandedFavorites ? NSLocalizedString("Show Less", comment: "") : NSLocalizedString("Show All", comment: "")
    }
    
    func reloadFavoriteItems() {
        let contents: BookmarkFolderContentsSnapshot
        if let folder {
            contents = bookmarkStore.contents(of: folder.guid)
            title = contents.parent.title
        } else {
            contents = bookmarkStore.favoritesFolderContents()
        }
        
        favoritesFolderGUID = contents.parent.guid
        favoriteItems = contents.items
        folderPreviewBookmarks = Dictionary(uniqueKeysWithValues: favoriteItems.compactMap { item in
            guard case let .folder(folder) = item else {
                return nil
            }
            
            return (folder.guid, previewBookmarks(for: folder))
        })
        
        collapseFavoritesIfNeeded()
    }
    
    func favoritesNeedReload(changedFolderGUIDs: Set<String>?) -> Bool {
        guard let favoritesFolderGUID else {
            return false
        }
        
        guard let changedFolderGUIDs else {
            return true
        }
        
        let favoritesFolderChanged = changedFolderGUIDs.contains(favoritesFolderGUID)
        let previewFolderChanged = folderPreviewBookmarks.keys.contains(where: changedFolderGUIDs.contains)
        return favoritesFolderChanged || previewFolderChanged
    }
    
    func collapseFavoritesIfNeeded() {
        if !hasExpandableFavorites {
            showsExpandedFavorites = false
        }
    }
    
    func toggleFavoritesExpanded() {
        showsExpandedFavorites.toggle()
        reloadData(animatingDifferences: true)
    }
    
    func favoriteReuseIdentifier(guid: String) -> String {
        switch favoriteItem(guid: guid) {
        case .folder:
            return FavoriteFolderCollectionViewCell.reuseIdentifier
        case .bookmark, nil:
            return FavoriteSiteCollectionViewCell.reuseIdentifier
        }
    }
    
    func configureFavoriteCell(_ cell: UICollectionViewCell, guid: String) {
        let titleColor = HomepageWallpaper.foregroundColor(for: contentMode)
        switch favoriteItem(guid: guid) {
        case let .bookmark(bookmark):
            (cell as! FavoriteSiteCollectionViewCell).configure(favorite: bookmark, titleColor: titleColor)
        case let .folder(folder):
            let cell = cell as! FavoriteFolderCollectionViewCell
            cell.setUsesVibrantAppearance(usesVibrantAppearance)
            cell.configure(
                folder: folder,
                previewBookmarks: folderPreviewBookmarks[folder.guid] ?? [],
                titleColor: titleColor
            )
        case nil:
            break
        }
    }
    
    func selectFavorite(guid: String) {
        switch favoriteItem(guid: guid) {
        case let .bookmark(bookmark):
            delegate?.homepageDidRequestOpenURL(bookmark.url, disposition: .currentTab)
        case let .folder(folder):
            delegate?.homepageDidSelectFolder(folder)
        case nil:
            break
        }
    }
    
    static func preloadFavoriteFavicons() {
        let bookmarkStore = BookmarkStore.shared
        let favoriteURLs = bookmarkStore.favoritesFolderContents().items.prefix(60).flatMap { item -> [URL] in
            switch item {
            case let .bookmark(bookmark):
                return [bookmark.url]
            case let .folder(folder):
                let childBookmarkURLs = bookmarkStore.contents(of: folder.guid).items.compactMap { child -> URL? in
                    guard case let .bookmark(bookmark) = child else {
                        return nil
                    }
                    
                    return bookmark.url
                }
                return Array(childBookmarkURLs.prefix(4))
            }
        }
        
        FaviconStore.shared.preloadFavicons(for: favoriteURLs)
    }
    
    private var collapsedFavoriteItemLimit: Int {
        return Prefs.HomepageSettings.favoriteRowCount * contentMode.favoriteColumnCount
    }
    
    private var hasExpandableFavorites: Bool {
        return folder == nil && favoriteItems.count > collapsedFavoriteItemLimit
    }
    
    private func favoriteItem(guid: String) -> BookmarkContentSnapshot? {
        return favoriteItems.first { $0.guid == guid }
    }
    
    private func previewBookmarks(for folder: BookmarkFolderSnapshot) -> [BookmarkSnapshot] {
        return bookmarkStore.contents(of: folder.guid).items.compactMap { item in
            guard case let .bookmark(bookmark) = item else {
                return nil
            }
            return bookmark
        }
    }
    
    // MARK: - Favorite Context Menu
    
    func favoriteContextMenuConfiguration(guid: String, cell: FavoriteCollectionViewCell) -> UIContextMenuConfiguration? {
        let previewView = cell.contextMenuPreviewView
        switch favoriteItem(guid: guid) {
        case let .bookmark(bookmark):
            return FavoritesItemActions.configuration(
                for: bookmark,
                openInNewTab: { [weak self] in
                    self?.delegate?.homepageDidRequestOpenURL(bookmark.url, disposition: .newTab)
                },
                openInNewPrivateTab: { [weak self] in
                    self?.delegate?.homepageDidRequestOpenURL(bookmark.url, disposition: .newPrivateTab)
                },
                shareLink: { [weak self, weak previewView] url in
                    guard let previewView else {
                        return
                    }
                    
                    self?.delegate?.homepageDidRequestShareURL(url, sourceView: previewView)
                },
                editBookmark: { [weak self] in
                    guard let self else {
                        return
                    }
                    
                    self.presentEditor(EditBookmarkViewController(bookmark: bookmark, store: self.bookmarkStore))
                },
                deleteBookmark: { [weak self] in
                    _ = self?.bookmarkStore.removeBookmark(guid: bookmark.guid)
                }
            )
            
        case let .folder(folder):
            return FavoritesItemActions.configuration(
                for: folder,
                editFolder: { [weak self] in
                    guard let self else {
                        return
                    }
                    
                    self.presentEditor(NewBookmarkFolderViewController(folder: folder, store: self.bookmarkStore))
                },
                deleteFolder: { [weak self] in
                    _ = self?.bookmarkStore.removeFolder(guid: folder.guid)
                }
            )
            
        case nil:
            return nil
        }
    }
    
    func favoriteContextMenuPreview(for configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        guard let guid = configuration.identifier as? String,
              let indexPath = dataSource.indexPath(for: .favorite(guid: guid)),
              let cell = collectionView.cellForItem(at: indexPath) as? FavoriteCollectionViewCell else {
            return nil
        }
        
        return UITargetedPreview(view: cell.contextMenuPreviewView)
    }
    
    private func presentEditor(_ viewController: UIViewController) {
        let navigationController = UINavigationController(rootViewController: viewController)
        navigationController.modalPresentationStyle = .pageSheet
        UIApplication.shared.topViewController(in: view.window)?.present(navigationController, animated: true)
    }
    
    // MARK: - Favorite Drag and Drop
    
    private func favoritePreviewParameters(at indexPath: IndexPath) -> UIDragPreviewParameters? {
        guard let cell = collectionView.cellForItem(at: indexPath) as? FavoriteCollectionViewCell else {
            return nil
        }
        
        let previewView = cell.contextMenuPreviewView
        let parameters = UIDragPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(
            roundedRect: previewView.convert(previewView.bounds, to: cell),
            cornerRadius: previewView.layer.cornerRadius
        )
        return parameters
    }
    
    private func draggedFavoriteItem(in session: UIDropSession) -> BookmarkContentSnapshot? {
        guard let dragItems = session.localDragSession?.items,
              dragItems.count == 1,
              let item = dragItems[0].localObject as? BookmarkContentSnapshot,
              favoriteItem(guid: item.guid) != nil else {
            return nil
        }
        
        return item
    }
}

// MARK: - Collection View Drag Delegate

extension HomepageRootViewController: UICollectionViewDragDelegate {
    func collectionView(
        _ collectionView: UICollectionView,
        itemsForBeginning session: UIDragSession,
        at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard case let .favorite(guid) = dataSource.itemIdentifier(for: indexPath),
              let item = favoriteItem(guid: guid) else {
            return []
        }
        
        let dragItem = UIDragItem(itemProvider: NSItemProvider())
        dragItem.localObject = item
        return [dragItem]
    }
    
    func collectionView(_ collectionView: UICollectionView, dragPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
        return favoritePreviewParameters(at: indexPath)
    }
    
    func collectionView(_ collectionView: UICollectionView, dragSessionWillBegin session: UIDragSession) {
        session.localContext = view.window
    }
    
    func collectionView(_ collectionView: UICollectionView, dragSessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool {
        return true
    }
}

// MARK: - Collection View Drop Delegate

extension HomepageRootViewController: UICollectionViewDropDelegate {
    func collectionView(_ collectionView: UICollectionView, canHandle session: UIDropSession) -> Bool {
        return draggedFavoriteItem(in: session) != nil
    }
    
    func collectionView(
        _ collectionView: UICollectionView,
        dropSessionDidUpdate session: UIDropSession,
        withDestinationIndexPath destinationIndexPath: IndexPath?
    ) -> UICollectionViewDropProposal {
        guard let destinationIndexPath,
              dataSource.snapshot().sectionIdentifiers[destinationIndexPath.section] == .favorites,
              draggedFavoriteItem(in: session) != nil else {
            return UICollectionViewDropProposal(operation: .forbidden)
        }
        
        return UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
    }
    
    func collectionView(_ collectionView: UICollectionView, dropPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
        return favoritePreviewParameters(at: indexPath)
    }
    
    func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
        guard let destinationIndexPath = coordinator.destinationIndexPath,
              let dropItem = coordinator.items.first,
              let item = draggedFavoriteItem(in: coordinator.session),
              let sourceIndex = favoriteItems.firstIndex(where: { $0.guid == item.guid }),
              let favoritesFolderGUID else {
            return
        }
        
        let isFromAnotherWindow = coordinator.session.localDragSession?.localContext as? UIWindow !== view.window
        let isSourceBeforeDestination = sourceIndex < destinationIndexPath.item
        let destinationIndex = isFromAnotherWindow && isSourceBeforeDestination
        ? destinationIndexPath.item - 1
        : destinationIndexPath.item
        
        _ = bookmarkStore.moveBookmarkItem(guid: item.guid, to: destinationIndex, in: favoritesFolderGUID)
        reloadFavoriteItems()
        applySnapshot(animatingDifferences: true)
        coordinator.drop(dropItem.dragItem, toItemAt: IndexPath(item: destinationIndex, section: destinationIndexPath.section))
    }
}

extension BookmarkContentSnapshot {
    var guid: String {
        switch self {
        case let .bookmark(bookmark):
            return bookmark.guid
        case let .folder(folder):
            return folder.guid
        }
    }
}
