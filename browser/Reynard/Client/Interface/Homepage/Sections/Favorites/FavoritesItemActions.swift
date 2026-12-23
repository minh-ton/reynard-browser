//
//  FavoritesItemActions.swift
//  Reynard
//
//  Created by Minh Ton on 27/6/26.
//

import UIKit

struct FavoritesItemActions {
    static func configuration(
        for bookmark: BookmarkSnapshot,
        openInNewTab: @escaping () -> Void,
        openInNewPrivateTab: @escaping () -> Void,
        shareLink: @escaping (URL) -> Void,
        editBookmark: @escaping () -> Void,
        deleteBookmark: @escaping () -> Void
    ) -> UIContextMenuConfiguration {
        return UIContextMenuConfiguration(identifier: bookmark.guid as NSString, previewProvider: nil) { _ in
            UIMenu(title: "", children: [
                UIMenu(title: "", options: .displayInline, children: [
                    UIAction(title: NSLocalizedString("Open in New Tab", comment: ""), image: UIImage(named: "reynard.plus.square.on.square")) { _ in
                        openInNewTab()
                    },
                    UIAction(title: NSLocalizedString("Open in New Private Tab", comment: ""), image: UIImage(named: "reynard.plus.square.fill.on.square.fill")) { _ in
                        openInNewPrivateTab()
                    },
                ]),
                UIMenu(title: "", options: .displayInline, children: [
                    UIAction(title: NSLocalizedString("Copy Link", comment: ""), image: UIImage(named: "reynard.document.on.document")) { _ in
                        UIPasteboard.general.string = bookmark.url.absoluteString
                    },
                    UIAction(title: NSLocalizedString("Share Link", comment: ""), image: UIImage(named: "reynard.square.and.arrow.up")) { _ in
                        shareLink(bookmark.url)
                    },
                ]),
                UIMenu(title: "", options: .displayInline, children: [
                    UIAction(title: NSLocalizedString("Edit Bookmark", comment: ""), image: UIImage(named: "reynard.pencil")) { _ in
                        editBookmark()
                    },
                    UIAction(
                        title: NSLocalizedString("Delete Bookmark", comment: ""),
                        image: UIImage(named: "reynard.trash"),
                        attributes: .destructive
                    ) { _ in
                        deleteBookmark()
                    },
                ]),
            ])
        }
    }
    
    static func configuration(
        for folder: BookmarkFolderSnapshot,
        editFolder: @escaping () -> Void,
        deleteFolder: @escaping () -> Void
    ) -> UIContextMenuConfiguration {
        return UIContextMenuConfiguration(identifier: folder.guid as NSString, previewProvider: nil) { _ in
            UIMenu(title: "", children: [
                UIAction(title: NSLocalizedString("Edit Folder", comment: ""), image: UIImage(named: "reynard.pencil")) { _ in
                    editFolder()
                },
                UIAction(
                    title: NSLocalizedString("Delete Folder", comment: ""),
                    image: UIImage(named: "reynard.trash"),
                    attributes: .destructive
                ) { _ in
                    deleteFolder()
                },
            ])
        }
    }
}
