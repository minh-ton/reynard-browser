//
//  BrowserViewController+TabManager.swift
//  Reynard
//
//  Created by Minh Ton on 15/5/26.
//

import GeckoView
import UIKit

extension BrowserViewController: TabManagerDelegate {
    func tabManagerDidChangeTabs(_ tabManager: TabManager) {
        if let selectedTab = tabManager.selectedTab {
            if !contentView.isDisplaying(session: selectedTab.session) {
                browserChrome.addressBar.clearKeyCommandHint()
                contentView.setTab(
                    selectedTab,
                    pageBackgroundColor: sessionManager.pageBackgroundColor(for: selectedTab.session)
                )
            }
        } else {
            browserChrome.addressBar.clearKeyCommandHint()
            contentView.setTab(nil)
        }
        
        refreshAddressBar()
        updateNavigationButtons()
        updatePageActionButtons()
        
        let isTabOverviewHidden = !tabOverview.isPresented && !tabOverview.isTransitionRunning
        if isTabOverviewHidden {
            tabOverview.setMode(TabOverview.Mode(tabMode: tabManager.selectedTabMode), animated: false)
        }
        
        tabOverview.applyPendingTabChanges()
        let animateTabBarVisibility = tabBar.visibility != targetTabBarVisibility
        updateBrowserLayout(animated: animateTabBarVisibility)
        tabBar.reloadTabs(animated: isTabOverviewHidden)
        homepageOverlayCoordinator.updatePresentation(animated: false)
    }
    
    func tabManagerDidLoadRestoredFavicons(_ tabManager: TabManager) {
        tabBar.reloadTabs(animated: false)
        if tabOverview.isPresented {
            (tabManager.regularTabs + tabManager.privateTabs).forEach { tabOverview.refreshTab(withID: $0.id) }
        } else {
            tabOverview.reloadTabs()
        }
    }
    
    func tabManagerDidTerminateSelectedTab(_ tabManager: TabManager) {
        guard let tab = tabManager.selectedTab else {
            return
        }
        
        toolbarController.reset()
        contentView.updateLoadError(for: tab)
    }
    
    func tabManager(_ tabManager: TabManager, didFinishLoading session: GeckoSession) {
        contentView.didFinishLoading(session: session)
    }
    
    func tabManager(_ tabManager: TabManager, didSelect tab: Tab, previous previousTab: Tab?) {
        browserChrome.addressBar.clearKeyCommandHint()
        toolbarController.unlock(for: .pageNavigation)
        toolbarController.reset()
        
        if tab.state.loadingState.isLoading {
            toolbarController.lock(for: .pageNavigation)
        }
        
        browserChrome.addressBar.setLoadingProgress(
            tab.state.loadingState.progress,
            isLoading: tab.state.loadingState.isLoading
        )
        refreshAddressBar()
        browserChrome.updatePageZoomLevel(tab.session.settings.pageZoom.level)
        updateNavigationButtons()
        updatePageActionButtons()
        
        let isTabOverviewHidden = !tabOverview.isPresented && !tabOverview.isTransitionRunning
        if isTabOverviewHidden {
            tabOverview.setMode(TabOverview.Mode(tabMode: tabManager.selectedTabMode), animated: false)
            tabOverview.reloadTabs()
        }
        
        let animateTabBarVisibility = tabBar.visibility != targetTabBarVisibility
        homepageOverlayCoordinator.updatePresentation(animated: false)
        
        if animateTabBarVisibility {
            updateBrowserLayout(animated: true)
        } else {
            updateBrowserLayoutIfNeeded(animated: false)
            setNeedsStatusBarAppearanceUpdate()
        }
        
        tabBar.reloadTabs(animated: isTabOverviewHidden)
        
        contentView.setTab(
            tab,
            pageBackgroundColor: sessionManager.pageBackgroundColor(for: tab.session)
        )
        addonCoordinator.handleTabSelectionChange(from: previousTab, to: tab)
        
        if isShowingFullscreenMedia,
           fullscreenSession !== tab.session {
            applyFullscreenState(false, for: fullscreenSession)
        }
        
        requestHomepageAddressBarFocus()
        
        if !tabOverview.isPresented && !tabOverview.isTransitionRunning {
            requestContentKeyboardFocus(for: tab.session)
        }
    }
    
    func tabManager(_ tabManager: TabManager, didReplaceSelectedSession previousSession: GeckoSession, with replacementSession: GeckoSession) {
        browserChrome.addressBar.clearKeyCommandHint()
        if contentView.isDisplaying(session: previousSession) {
            contentView.setTab(
                tabManager.selectedTab,
                pageBackgroundColor: tabManager.selectedTab.map {
                    sessionManager.pageBackgroundColor(for: $0.session)
                }
            )
        }
        
        addonCoordinator.handleSelectedTabSessionReplacement(from: previousSession, to: replacementSession)
    }
    
    func tabManager(_ tabManager: TabManager, didUpdate tab: Tab, reason: TabManagerUpdateReason) {
        let changesTabOverviewCard = reason == .title || reason == .favicon || reason == .thumbnail
        if changesTabOverviewCard, tabOverview.isPresented {
            tabOverview.refreshTab(withID: tab.id)
        }
        
        guard let index = tabManager.activeTabs.firstIndex(where: { $0 === tab }) else {
            return
        }
        
        let isSelectedTab = tab === tabManager.selectedTab
        
        switch reason {
        case .title:
            if isSelectedTab {
                refreshAddressBar()
            }
            
            tabBar.reloadTab(at: index)
            if !tabOverview.isPresented {
                tabOverview.reloadTabs()
            }
            
        case .location:
            downloadsCoordinator.cancelConfirmations(for: tab)
            if isSelectedTab {
                contentView.keyCommandDelegate = self
                browserChrome.addressBar.clearKeyCommandHint()
                contentView.resetScrollTracking()
                toolbarController.reset(preserveManualCollapse: true)
                contentView.noteHistoryLocationChange(isLoading: tab.state.loadingState.isLoading)
                refreshAddressBar()
                browserChrome.updatePageZoomLevel(tab.session.settings.pageZoom.level)
                updateNavigationButtons()
                updatePageActionButtons()
                homepageOverlayCoordinator.updatePresentation(animated: true)
                requestHomepageAddressBarFocus()
            }
            
        case .favicon:
            tabBar.reloadTab(at: index)
            if !tabOverview.isPresented {
                tabOverview.reloadTabs()
            }
            
        case .navigationState:
            if isSelectedTab {
                updateNavigationButtons()
                contentView.updateLoadError(for: tab)
            }
            
        case .loadError:
            if isSelectedTab {
                contentView.updateLoadError(for: tab)
                refreshAddressBar()
                homepageOverlayCoordinator.updatePresentation(animated: false)
                toolbarController.reset()
            }
            
        case .loading:
            if isSelectedTab {
                browserChrome.addressBar.setLoadingProgress(
                    tab.state.loadingState.progress,
                    isLoading: tab.state.loadingState.isLoading
                )
                
                if tab.state.loadingState.isLoading {
                    contentView.updateLoadError(for: tab)
                    contentView.resetScrollTracking()
                    toolbarController.lock(for: .pageNavigation)
                } else {
                    toolbarController.unlock(for: .pageNavigation)
                }
                
                if !tab.state.loadingState.isLoading {
                    contentView.finishHistoryLoad()
                }
            }
            
        case .thumbnail:
            if !tabOverview.isPresented {
                tabOverview.refreshTab(withID: tab.id)
            }
            
        case .restorationThumbnail:
            if isSelectedTab {
                contentView.updateRestorationThumbnail(for: tab)
            }
            
        case .pageBackgroundColor:
            guard isSelectedTab else {
                return
            }
            
            contentView.setPageBackgroundColor(sessionManager.pageBackgroundColor(for: tab.session))
            
        case .firstContentfulPaint:
            if isSelectedTab {
                contentView.finishHistoryLoad()
            }
            
        case .readerMode:
            if isSelectedTab {
                refreshAddressBar()
                updatePageActionButtons()
            }
            
        case .audio:
            refreshAddressBarAudioButton()
        }
    }
    
    func tabManager(_ tabManager: TabManager, animateReturnTo tab: Tab, completion: @escaping () -> Void) {
        browserChrome.addressBar.animateAutomaticTabTransition(to: tab, returning: true, completion: completion)
    }
    
    func tabManager(_ tabManager: TabManager, animateNewTabSelectionTo tab: Tab, completion: @escaping () -> Void) {
        guard tabManager.activeTabs.contains(where: { $0 === tab }) else {
            completion()
            return
        }
        
        browserChrome.addressBar.animateAutomaticTabTransition(to: tab, completion: completion)
    }
    
    func reloadTerminatedTab() {
        guard let tab = tabManager.selectedTab,
              !tab.session.isOpen() else {
            return
        }
        
        tabManager.selectTab(tab)
    }
}

extension BrowserViewController: TabSessionHandlerDelegate {
    func tabSessionHandler(_ handler: TabSessionHandler, didRequestContextMenuAt point: CGPoint, for element: ContextElement, in session: GeckoSession) {
        guard contentView.isDisplaying(session: session) else {
            return
        }
        
        if element.type == .image,
           let source = element.srcUri?.trimmingCharacters(in: .whitespacesAndNewlines),
           let url = URL(string: source) {
            let linkURL = element.linkUri
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .flatMap { URL(string: $0) }
            contextMenuCoordinator.present(
                at: point,
                target: .image(url, linkURL: linkURL),
                allowsPreview: !element.isMouseInput
            )
            return
        }
        
        guard let link = element.linkUri?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: link) else {
            return
        }
        
        contextMenuCoordinator.present(at: point, target: .link(url), allowsPreview: !element.isMouseInput)
    }
    
    func tabSessionHandler(_ handler: TabSessionHandler, didChangeFullscreen fullScreen: Bool, for session: GeckoSession) {
        guard tabManager.selectedTab?.session === session else {
            return
        }
        
        applyFullscreenState(fullScreen, for: session)
    }
    
    func tabSessionHandler(_ handler: TabSessionHandler, didReceiveExternalResponse response: WebResponse, for session: GeckoSession) {
        if addonCoordinator.handleExternalResponse(response) {
            return
        }
        
        guard let tab = handler.tab else {
            response.body?.close()
            return
        }
        
        downloadsCoordinator.process(response, for: tab)
    }
}

extension BrowserViewController: TabThumbnailControllerDelegate {
    func tabThumbnailControllerIsContentCovered(_ controller: TabThumbnailController) -> Bool {
        let isTabOverviewShown = tabOverview.isPresented || tabOverview.isTransitionRunning
        return isTabOverviewShown || toolbarController.isLocked(for: .addressBarTransition)
    }
    
    func tabThumbnailController(_ controller: TabThumbnailController, showsHomepageIn tab: Tab) -> Bool {
        return homepageOverlayCoordinator.isHomepageTab(tab)
    }
    
    func tabThumbnailController(_ controller: TabThumbnailController, captureGeometryFor tab: Tab) -> TabThumbnailController.CaptureGeometry? {
        guard let cropRect = contentView.thumbnailGeometry(in: contentView)?.cropRect else {
            return nil
        }
        
        let isHomepage = homepageOverlayCoordinator.isHomepageTab(tab)
        return TabThumbnailController.CaptureGeometry(
            cropRect: cropRect,
            windowSize: view.bounds.size,
            displayScale: view.traitCollection.displayScale,
            backgroundColor: isHomepage ? .systemBackground : sessionManager.pageBackgroundColor(for: tab.session)
        )
    }
    
    func tabThumbnailController(
        _ controller: TabThumbnailController,
        renderThumbnailOf tab: Tab,
        completion: @escaping (UIImage?) -> Void
    ) {
        if homepageOverlayCoordinator.isHomepageTab(tab) {
            homepageOverlayCoordinator.makeThumbnail(for: tab, completion: completion)
            return
        }
        
        guard tabManager.selectedTab === tab,
              !contentView.isHidden,
              contentView.isDisplaying(session: tab.session) else {
            completion(nil)
            return
        }
        
        contentView.makeWebThumbnail(completion: completion)
    }
}
