//
//  Notifications.swift
//  Reynard
//
//  Created by Minh Ton on 11/6/26.
//

import Foundation

extension Notification.Name {
    static let addressBarPositionDidChange = Notification.Name("Chrome.AddressBarPositionDidChange")
    static let compactFloatingToolbarDidChange = Notification.Name("Chrome.CompactFloatingToolbarDidChange")
    static let landscapeTabBarDidChange = Notification.Name("Chrome.LandscapeTabBarDidChange")
    static let showFullWebsiteAddressDidChange = Notification.Name("Chrome.ShowFullWebsiteAddressDidChange")
    static let toolbarItemsDidChange = Notification.Name("Chrome.ToolbarItemsDidChange")
    static let appearanceGestureSettingsDidChange = Notification.Name("Appearance.GestureSettingsDidChange")
    static let newTabDisplayOptionDidChange = Notification.Name("Browsing.NewTabDisplayOptionDidChange")
    static let homepageSettingsDidChange = Notification.Name("Homepage.SettingsDidChange")
    static let appUpdateAvailable = Notification.Name("Settings.AppUpdateAvailable")
    static let appVersionUnsupported = Notification.Name("Settings.AppVersionUnsupported")
    static let bookmarkStoreDidChange = Notification.Name("BookmarkStore.DidChange")
    static let downloadStoreDidChange = Notification.Name("DownloadStore.DidChange")
    static let downloadStoreDidStartDownload = Notification.Name("DownloadStore.DidStartDownload")
    static let downloadStoreDidFinishLastDownload = Notification.Name("DownloadStore.DidFinishLastDownload")
    static let historyStoreDidChange = Notification.Name("HistoryStore.DidChange")
    static let frequentSitesDidChange = Notification.Name("HistoryStore.FrequentSitesDidChange")
    static let recentlyClosedTabsDidChange = Notification.Name("TabManagementStore.RecentlyClosedTabsDidChange")
    static let sceneSessionsDidDiscard = Notification.Name("GeckoView.DidDiscardSceneSessions")
    static let criticalMemoryPressureDidReceive = Notification.Name("GeckoView.DidReceiveCriticalMemoryPressure")
    static let engineViewDidShow = Notification.Name("GeckoView.DidShow")
    static let geckoRuntimeChildProcessDidStart = Notification.Name("GeckoRuntime.ChildProcessDidStart")
    static let selectionSystemUIDidDismiss = Notification.Name("Selection.SystemUIDidDismiss")
    static let jitlessModeDidActivate = Notification.Name("JITless.ModeDidActivate")
}
