//
//  HomepageSection.swift
//  Reynard
//
//  Created by Minh Ton on 21/6/26.
//

import UIKit

nonisolated enum HomepageRecommendation: CaseIterable, Hashable {
    case performance
    case updateAvailable
    case donation
}

nonisolated enum HomepageSection: CaseIterable, Hashable {
    case recommendation(HomepageRecommendation)
    case privateBrowsing
    case favorites
    case frequentlyVisited
    case recentlyClosedTabs
    
    static var allCases: [HomepageSection] {
        return HomepageRecommendation.allCases.map { .recommendation($0) } + [
            .privateBrowsing,
            .favorites,
            .frequentlyVisited,
            .recentlyClosedTabs,
        ]
    }
    
    var isSiteSection: Bool {
        switch self {
        case .favorites, .frequentlyVisited, .recentlyClosedTabs:
            return true
        case .recommendation, .privateBrowsing:
            return false
        }
    }
}

nonisolated enum HomepageItem: Hashable {
    case recommendation(HomepageRecommendation)
    case privateBrowsing
    case favorite(guid: String)
    case frequentlyVisitedSite(URL)
    case recentlyClosedTab(UUID)
}

protocol HomepageSectionDelegate: AnyObject {
    var homepageShouldDeferLoadingContentUntilKeyboardAnimatesIn: Bool { get }
    
    func homepageDidRequestOpenURL(_ url: URL, disposition: TabOpenDisposition)
    func homepageDidRequestShareURL(_ url: URL, sourceView: UIView)
    func homepageDidRequestHideFromSuggestions(siteID: Int64)
    func homepageDidSelectRecentlyClosedTab(id: UUID)
    func homepageDidSelectSettings()
    func homepageDidSelectFolder(_ folder: BookmarkFolderSnapshot)
    func homepageDidStartScrolling()
}
