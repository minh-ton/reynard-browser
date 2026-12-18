//
//  TabContextMenu.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

protocol TabContextMenuDataSource: TabListSource {
    func arrangeTabs(by arrangement: TabArrangement, mode: TabMode)
    func closeTab(at index: Int, mode: TabMode)
    func closeTabs(otherThan tab: Tab)
}

enum TabContextMenu {
    static func make(for tab: Tab, dataSource: TabContextMenuDataSource) -> UIMenu {
        var mainActions: [UIMenuElement] = []
        if let url = tab.shareableURL {
            mainActions.append(UIAction(
                title: NSLocalizedString("Copy Link", comment: "Tab context menu"),
                image: UIImage(systemName: "doc.on.doc")
            ) { _ in
                UIPasteboard.general.url = url
            })
        }
        
        var bottomActions: [UIMenuElement] = []
        let hasOtherTabs = tabCount(for: tab, in: dataSource) >= 2
        if hasOtherTabs {
            bottomActions.append(arrangeMenu(for: tab, dataSource: dataSource))
        }
        
        bottomActions.append(closeTabAction(for: tab, dataSource: dataSource))
        if hasOtherTabs {
            bottomActions.append(closeOtherTabsAction(for: tab, dataSource: dataSource))
        }
        
        let menus = [mainActions, bottomActions]
            .filter { !$0.isEmpty }
            .map { UIMenu(title: "", options: .displayInline, children: $0) }
        return UIMenu(title: "", children: menus)
    }
    
    static func previewProvider(
        for tab: Tab,
        itemView: @autoclosure () -> UIView?,
        in tabView: UIView,
        dataSource: TabListSource
    ) -> UIContextMenuContentPreviewProvider? {
        let showsPreview = tabCount(for: tab, in: dataSource) == 1 && tabView.traitCollection.verticalSizeClass == .compact
        guard showsPreview, let snapshotView = itemView()?.snapshotView(afterScreenUpdates: false) else {
            return nil
        }
        
        let previewController = UIViewController()
        previewController.view = snapshotView
        previewController.preferredContentSize = tabView.bounds.size
        return { previewController }
    }
    
    private static func tabs(for tab: Tab, in dataSource: TabListSource) -> [Tab] {
        return tab.isPrivate ? dataSource.privateTabs : dataSource.regularTabs
    }
    
    private static func tabCount(for tab: Tab, in dataSource: TabListSource) -> Int {
        return tabs(for: tab, in: dataSource).count
    }
    
    private static func arrangeMenu(for tab: Tab, dataSource: TabContextMenuDataSource) -> UIMenu {
        let arrangeByTitle = UIAction(
            title: NSLocalizedString("Arrange Tabs By Title", comment: "Tab context menu"),
            image: UIImage(systemName: "arrow.up.arrow.down")
        ) { _ in
            dataSource.arrangeTabs(by: .title, mode: tab.mode)
        }
        let arrangeByWebsite = UIAction(
            title: NSLocalizedString("Arrange Tabs By Website", comment: "Tab context menu"),
            image: UIImage(systemName: "globe")
        ) { _ in
            dataSource.arrangeTabs(by: .website, mode: tab.mode)
        }
        return UIMenu(
            title: NSLocalizedString("Arrange Tabs By", comment: "Tab context menu"),
            image: UIImage(systemName: "arrow.up.arrow.down"),
            children: [arrangeByTitle, arrangeByWebsite]
        )
    }
    
    private static func closeTabAction(for tab: Tab, dataSource: TabContextMenuDataSource) -> UIAction {
        return UIAction(
            title: NSLocalizedString("Close Tab", comment: "Tab context menu"),
            image: UIImage(systemName: "xmark"),
            attributes: .destructive
        ) { _ in
            guard let index = tabs(for: tab, in: dataSource).firstIndex(where: { $0 === tab }) else {
                return
            }
            
            dataSource.closeTab(at: index, mode: tab.mode)
        }
    }
    
    private static func closeOtherTabsAction(for tab: Tab, dataSource: TabContextMenuDataSource) -> UIAction {
        return UIAction(
            title: NSLocalizedString("Close Other Tabs", comment: "Tab context menu"),
            image: UIImage(systemName: "xmark"),
            attributes: .destructive
        ) { _ in
            dataSource.closeTabs(otherThan: tab)
        }
    }
}
