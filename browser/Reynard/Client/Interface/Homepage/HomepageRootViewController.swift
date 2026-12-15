//
//  HomepageRootViewController.swift
//  Reynard
//
//  Created by Minh Ton on 21/6/26.
//

import UIKit

final class HomepageRootViewController: UIViewController {
    private enum UX {
        static let topInset: CGFloat = 48
        static let folderTopInset: CGFloat = 20
        static let horizontalInset: CGFloat = 16
        static let bottomInset: CGFloat = 24
        static let embeddedMaximumWidth: CGFloat = 800
        static let detachedMaximumWidth: CGFloat = 700
        static let estimatedBannerHeight: CGFloat = 200
        static let estimatedHeaderHeight: CGFloat = 44
        static let favoriteHorizontalInset: CGFloat = 2
        static let favoriteMaximumIconSize: CGFloat = 74
        static let favoriteMinimumInteritemSpacing: CGFloat = 15
        static let favoriteTitleHeight: CGFloat = 34
        static let favoriteRowSpacing: CGFloat = 16
        static let favoriteShadowPadding: CGFloat = 10
        static let favoritesTitleBottomSpacing: CGFloat = 3
        static let frequentlyVisitedTitleTopSpacing: CGFloat = 16
        static let frequentlyVisitedTitleBottomSpacing: CGFloat = 14
        static let recentlyClosedTabsTitleTopSpacing: CGFloat = 14
        static let recentlyClosedTabsTitleBottomSpacing: CGFloat = 16
        static let recentlyClosedTabHeight: CGFloat = 44
        static let recentlyClosedTabSpacing: CGFloat = 10
        static let shadowMargin: CGFloat = 20
    }
    
    weak var delegate: HomepageSectionDelegate?
    let bookmarkStore: BookmarkStore
    let historyStore = HistoryStore.shared
    let metadataStore = SiteMetadataStore.shared
    let tabStore = TabManagementStore.shared
    let folder: BookmarkFolderSnapshot?
    private let sections: [HomepageSection]
    private var isPrivateBrowsing: Bool
    private(set) var contentMode: HomepageContentMode = .embeddedNarrow
    private var visibleContentInsets: UIEdgeInsets = .zero
    
    var favoritesFolderGUID: String?
    var favoriteItems: [BookmarkContentSnapshot] = []
    var showsExpandedFavorites = false
    var frequentlyVisitedSites: [HistorySiteSnapshot] = []
    var siteMetadataStates: [URL: SiteMetadataState] = [:]
    var recentlyClosedTabs: [TabManagementStore.RecentlyClosedTabSnapshot] = []
    
    private let wallpaperImageView: UIImageView = {
        let imageView = UIImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        return imageView
    }()
    
    private(set) lazy var collectionView: UICollectionView = {
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeCollectionViewLayout())
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.alwaysBounceVertical = true
        collectionView.backgroundColor = .clear
        collectionView.keyboardDismissMode = .none
        collectionView.showsVerticalScrollIndicator = false
        return collectionView
    }()
    
    private(set) lazy var dataSource = UICollectionViewDiffableDataSource<HomepageSection, HomepageItem>(
        collectionView: collectionView
    ) { [weak self] collectionView, indexPath, item in
        return self?.dequeueCell(for: item, at: indexPath)
    }
    
    // MARK: - Lifecycle
    
    init(
        delegate: HomepageSectionDelegate?,
        bookmarkStore: BookmarkStore,
        folder: BookmarkFolderSnapshot? = nil,
        sections: [HomepageSection] = HomepageSection.allCases,
        isPrivateBrowsing: Bool = false
    ) {
        self.delegate = delegate
        self.bookmarkStore = bookmarkStore
        self.folder = folder
        self.sections = sections
        self.isPrivateBrowsing = isPrivateBrowsing
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
        cancelMetadataLoads()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        title = folder?.title
        observeChanges()
        configureCollectionView()
        configureHierarchy()
        configureConstraints()
        reloadSectionData()
        applySnapshot(animatingDifferences: false)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if displayedSections.contains(.recentlyClosedTabs) {
            reloadRecentlyClosedTabs()
        }
        applySnapshot(animatingDifferences: true)
    }
    
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateScrollInsets()
    }
    
    // MARK: - Public API
    
    func setContentMode(_ contentMode: HomepageContentMode) {
        guard self.contentMode != contentMode else {
            return
        }
        
        self.contentMode = contentMode
        guard isViewLoaded else {
            return
        }
        
        collapseFavoritesIfNeeded()
        updateWallpaper()
        updateScrollInsets()
        collectionView.collectionViewLayout.invalidateLayout()
        applySnapshot(animatingDifferences: false)
    }
    
    func setPrivateBrowsing(_ isPrivateBrowsing: Bool) {
        guard self.isPrivateBrowsing != isPrivateBrowsing else {
            return
        }
        
        self.isPrivateBrowsing = isPrivateBrowsing
        guard isViewLoaded,
              folder == nil else {
            return
        }
        
        reloadSectionData()
        applySnapshot(animatingDifferences: false)
    }
    
    func setVisibleContentInsets(_ visibleContentInsets: UIEdgeInsets) {
        guard self.visibleContentInsets != visibleContentInsets else {
            return
        }
        
        self.visibleContentInsets = visibleContentInsets
        guard isViewLoaded else {
            return
        }
        updateScrollInsets()
    }
    
    // MARK: - Configuration
    
    private func configureCollectionView() {
        collectionView.delegate = self
        collectionView.dragDelegate = self
        collectionView.dropDelegate = self
        collectionView.dragInteractionEnabled = true
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.register(
            PerformanceRecommendationCollectionViewCell.self,
            forCellWithReuseIdentifier: PerformanceRecommendationCollectionViewCell.reuseIdentifier
        )
        collectionView.register(
            UpdateAvailableCollectionViewCell.self,
            forCellWithReuseIdentifier: UpdateAvailableCollectionViewCell.reuseIdentifier
        )
        collectionView.register(
            DonationRecommendationCollectionViewCell.self,
            forCellWithReuseIdentifier: DonationRecommendationCollectionViewCell.reuseIdentifier
        )
        collectionView.register(
            PrivateBrowsingCollectionViewCell.self,
            forCellWithReuseIdentifier: PrivateBrowsingCollectionViewCell.reuseIdentifier
        )
        collectionView.register(
            FavoriteSiteCollectionViewCell.self,
            forCellWithReuseIdentifier: FavoriteSiteCollectionViewCell.reuseIdentifier
        )
        collectionView.register(
            FavoriteFolderCollectionViewCell.self,
            forCellWithReuseIdentifier: FavoriteFolderCollectionViewCell.reuseIdentifier
        )
        collectionView.register(
            FrequentlyVisitedRowCollectionViewCell.self,
            forCellWithReuseIdentifier: FrequentlyVisitedRowCollectionViewCell.reuseIdentifier
        )
        collectionView.register(
            RecentlyClosedTabCollectionViewCell.self,
            forCellWithReuseIdentifier: RecentlyClosedTabCollectionViewCell.reuseIdentifier
        )
        collectionView.register(
            HomepageSectionHeaderView.self,
            forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
            withReuseIdentifier: HomepageSectionHeaderView.reuseIdentifier
        )
        dataSource.supplementaryViewProvider = { [weak self] collectionView, kind, indexPath in
            let headerView = collectionView.dequeueReusableSupplementaryView(
                ofKind: kind,
                withReuseIdentifier: HomepageSectionHeaderView.reuseIdentifier,
                for: indexPath
            ) as! HomepageSectionHeaderView
            self?.configure(headerView, forSectionAt: indexPath.section)
            return headerView
        }
        updateScrollInsets()
    }
    
    private func configureHierarchy() {
        view.addSubview(wallpaperImageView)
        view.addSubview(collectionView)
        updateWallpaper()
    }
    
    private func configureConstraints() {
        NSLayoutConstraint.activate([
            wallpaperImageView.topAnchor.constraint(equalTo: view.topAnchor),
            wallpaperImageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            wallpaperImageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            wallpaperImageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }
    
    private func observeChanges() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(bookmarksDidChange),
            name: .bookmarkStoreDidChange,
            object: nil
        )
        guard folder == nil else {
            return
        }
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(homepageSettingsDidChange),
            name: .homepageSettingsDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appUpdateAvailable),
            name: .appUpdateAvailable,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(historyDidChange),
            name: .historyStoreDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(recentlyClosedTabsDidChange),
            name: .recentlyClosedTabsDidChange,
            object: nil
        )
    }
    
    // MARK: - Snapshot
    
    var displayedSections: [HomepageSection] {
        guard folder == nil else {
            return sections
        }
        
        return sections.filter { section in
            switch section {
            case .privateBrowsing:
                return isPrivateBrowsing
            case .favorites:
                return Prefs.HomepageSettings.showsFavorites &&
                (!isPrivateBrowsing || Prefs.HomepageSettings.showsFavoritesInPrivateBrowsing)
            case .frequentlyVisited:
                return Prefs.HomepageSettings.showsFrequentlyVisited &&
                (!isPrivateBrowsing || Prefs.HomepageSettings.showsFrequentlyVisitedInPrivateBrowsing)
            case .recentlyClosedTabs:
                return Prefs.HomepageSettings.showsRecentlyClosedTabs && !isPrivateBrowsing
            default:
                return true
            }
        }
    }
    
    func applySnapshot(animatingDifferences: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<HomepageSection, HomepageItem>()
        for section in displayedSections {
            let items = items(for: section)
            guard !items.isEmpty else {
                continue
            }
            
            snapshot.appendSections([section])
            snapshot.appendItems(items, toSection: section)
        }
        
        dataSource.apply(snapshot, animatingDifferences: animatingDifferences && view.window != nil)
        reconfigureVisibleViews()
    }
    
    private func reloadSectionData() {
        for section in displayedSections {
            switch section {
            case .favorites:
                reloadFavoriteItems()
            case .frequentlyVisited:
                reloadFrequentlyVisitedSites()
            case .recentlyClosedTabs:
                reloadRecentlyClosedTabs()
            case .recommendation, .privateBrowsing:
                break
            }
        }
    }
    
    private func items(for section: HomepageSection) -> [HomepageItem] {
        switch section {
        case let .recommendation(recommendation):
            return isRecommendationShown(recommendation) ? [.recommendation(recommendation)] : []
        case .privateBrowsing:
            return [.privateBrowsing]
        case .favorites:
            return displayedFavoriteItems.map { .favorite(guid: $0.guid) }
        case .frequentlyVisited:
            return frequentlyVisitedSites.isEmpty ? [] : [.frequentlyVisited]
        case .recentlyClosedTabs:
            return recentlyClosedTabs.map { .recentlyClosedTab($0.id) }
        }
    }
    
    private func isRecommendationShown(_ recommendation: HomepageRecommendation) -> Bool {
        switch recommendation {
        case .performance:
            return PerformanceRecommendationCollectionViewCell.isRecommendationShown(
                isPrivateBrowsing: isPrivateBrowsing,
                contentMode: contentMode
            )
        case .updateAvailable:
            return UpdateAvailableCollectionViewCell.isRecommendationShown(
                isPrivateBrowsing: isPrivateBrowsing,
                contentMode: contentMode
            )
        case .donation:
            return DonationRecommendationCollectionViewCell.isRecommendationShown(
                isPrivateBrowsing: isPrivateBrowsing,
                contentMode: contentMode
            )
        }
    }
    
    // MARK: - Cells
    
    private func dequeueCell(for item: HomepageItem, at indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: reuseIdentifier(for: item), for: indexPath)
        configure(cell, for: item)
        return cell
    }
    
    private func reuseIdentifier(for item: HomepageItem) -> String {
        switch item {
        case .recommendation(.performance):
            return PerformanceRecommendationCollectionViewCell.reuseIdentifier
        case .recommendation(.updateAvailable):
            return UpdateAvailableCollectionViewCell.reuseIdentifier
        case .recommendation(.donation):
            return DonationRecommendationCollectionViewCell.reuseIdentifier
        case .privateBrowsing:
            return PrivateBrowsingCollectionViewCell.reuseIdentifier
        case let .favorite(guid):
            return favoriteReuseIdentifier(guid: guid)
        case .frequentlyVisited:
            return FrequentlyVisitedRowCollectionViewCell.reuseIdentifier
        case .recentlyClosedTab:
            return RecentlyClosedTabCollectionViewCell.reuseIdentifier
        }
    }
    
    private func configure(_ cell: UICollectionViewCell, for item: HomepageItem) {
        switch item {
        case .recommendation(.performance):
            let cell = cell as! PerformanceRecommendationCollectionViewCell
            cell.delegate = delegate
            cell.configure(contentMode: contentMode)
        case .recommendation(.updateAvailable):
            let cell = cell as! UpdateAvailableCollectionViewCell
            cell.delegate = delegate
            cell.configure(contentMode: contentMode)
        case .recommendation(.donation):
            let cell = cell as! DonationRecommendationCollectionViewCell
            cell.delegate = delegate
            cell.configure(contentMode: contentMode)
        case .privateBrowsing:
            (cell as! PrivateBrowsingCollectionViewCell).configure(contentMode: contentMode)
        case let .favorite(guid):
            configureFavoriteCell(cell, guid: guid)
        case .frequentlyVisited:
            (cell as! FrequentlyVisitedRowCollectionViewCell).configure(urls: frequentlyVisitedSites.map(\.url), delegate: self)
        case let .recentlyClosedTab(id):
            configureRecentlyClosedTabCell(cell as! RecentlyClosedTabCollectionViewCell, id: id)
        }
    }
    
    private func configure(_ headerView: HomepageSectionHeaderView, forSectionAt sectionIndex: Int) {
        let foregroundColor = HomepageWallpaper.foregroundColor(for: contentMode)
        switch dataSource.snapshot().sectionIdentifiers[sectionIndex] {
        case .favorites:
            headerView.configure(
                title: NSLocalizedString("Favorites", comment: ""),
                topSpacing: 0,
                bottomSpacing: UX.favoritesTitleBottomSpacing,
                foregroundColor: foregroundColor,
                buttonTitle: favoritesExpansionButtonTitle,
                buttonAction: { [weak self] in
                    self?.toggleFavoritesExpanded()
                }
            )
        case .frequentlyVisited:
            headerView.configure(
                title: NSLocalizedString("Frequently Visited", comment: ""),
                topSpacing: UX.frequentlyVisitedTitleTopSpacing,
                bottomSpacing: 0,
                foregroundColor: foregroundColor
            )
        case .recentlyClosedTabs:
            headerView.configure(
                title: NSLocalizedString("Recently Closed Tabs", comment: ""),
                topSpacing: UX.recentlyClosedTabsTitleTopSpacing,
                bottomSpacing: 0,
                foregroundColor: foregroundColor,
                buttonTitle: NSLocalizedString("Clear All", comment: ""),
                buttonAction: { [weak self] in
                    self?.clearRecentlyClosedTabs()
                }
            )
        case .recommendation, .privateBrowsing:
            break
        }
    }
    
    private func reconfigureVisibleViews() {
        let headerKind = UICollectionView.elementKindSectionHeader
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: headerKind) {
            guard let headerView = collectionView.supplementaryView(forElementKind: headerKind, at: indexPath) as? HomepageSectionHeaderView else {
                continue
            }
            configure(headerView, forSectionAt: indexPath.section)
        }
        
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath),
                  let item = dataSource.itemIdentifier(for: indexPath) else {
                continue
            }
            configure(cell, for: item)
        }
    }
    
    // MARK: - Layout
    
    private func makeCollectionViewLayout() -> UICollectionViewCompositionalLayout {
        return UICollectionViewCompositionalLayout { [weak self] sectionIndex, environment in
            guard let self else {
                return nil
            }
            
            let section = self.dataSource.snapshot().sectionIdentifiers[sectionIndex]
            return self.layoutSection(for: section, containerWidth: environment.container.effectiveContentSize.width)
        }
    }
    
    private func layoutSection(for section: HomepageSection, containerWidth: CGFloat) -> NSCollectionLayoutSection {
        let maximumWidth = contentMode.isDetached ? UX.detachedMaximumWidth : UX.embeddedMaximumWidth
        let contentWidth = max(min(containerWidth - (UX.horizontalInset * 2), maximumWidth), 0)
        let horizontalInset = (containerWidth - contentWidth) / 2
        
        let layoutSection: NSCollectionLayoutSection
        switch section {
        case .recommendation, .privateBrowsing:
            layoutSection = bannerLayoutSection()
        case .favorites:
            layoutSection = favoritesLayoutSection(contentWidth: contentWidth)
        case .frequentlyVisited:
            layoutSection = frequentlyVisitedLayoutSection()
        case .recentlyClosedTabs:
            layoutSection = recentlyClosedTabsLayoutSection()
        }
        
        layoutSection.contentInsets.leading = horizontalInset
        layoutSection.contentInsets.trailing = horizontalInset
        return layoutSection
    }
    
    private func bannerLayoutSection() -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1),
            heightDimension: .estimated(UX.estimatedBannerHeight)
        )
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        return NSCollectionLayoutSection(group: group)
    }
    
    private func favoritesLayoutSection(contentWidth: CGFloat) -> NSCollectionLayoutSection {
        let columnCount = contentMode.favoriteColumnCount
        let gridWidth = contentWidth - (UX.favoriteHorizontalInset * 2)
        let minimumSpacingWidth = CGFloat(columnCount - 1) * UX.favoriteMinimumInteritemSpacing
        let itemWidth = max(min(UX.favoriteMaximumIconSize, (gridWidth - minimumSpacingWidth) / CGFloat(columnCount)), 1)
        let interitemSpacing = max((gridWidth - (itemWidth * CGFloat(columnCount))) / CGFloat(columnCount - 1), 0)
        let itemHeight = itemWidth + UX.favoriteTitleHeight
        
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .absolute(itemWidth),
            heightDimension: .absolute(itemHeight)
        ))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(itemHeight)),
            subitems: Array(repeating: item, count: columnCount)
        )
        group.interItemSpacing = .fixed(interitemSpacing)
        group.contentInsets = NSDirectionalEdgeInsets(
            top: 0,
            leading: UX.favoriteHorizontalInset,
            bottom: 0,
            trailing: UX.favoriteHorizontalInset
        )
        
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = UX.favoriteRowSpacing
        section.contentInsets.top = UX.favoriteShadowPadding
        if folder == nil {
            section.boundarySupplementaryItems = [makeHeaderItem()]
        }
        return section
    }
    
    private func frequentlyVisitedLayoutSection() -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1),
            heightDimension: .absolute(FrequentlyVisitedRowCollectionViewCell.height)
        )
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets.top = UX.frequentlyVisitedTitleBottomSpacing
        section.boundarySupplementaryItems = [makeHeaderItem()]
        return section
    }
    
    private func recentlyClosedTabsLayoutSection() -> NSCollectionLayoutSection {
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1),
            heightDimension: .fractionalHeight(1)
        ))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .absolute(UX.recentlyClosedTabHeight)
            ),
            subitem: item,
            count: contentMode.recentlyCloseTabsColumnCount
        )
        group.interItemSpacing = .fixed(UX.recentlyClosedTabSpacing)
        
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = UX.recentlyClosedTabSpacing
        section.contentInsets.top = UX.recentlyClosedTabsTitleBottomSpacing
        section.contentInsets.bottom = UX.shadowMargin
        section.boundarySupplementaryItems = [makeHeaderItem()]
        return section
    }
    
    private func makeHeaderItem() -> NSCollectionLayoutBoundarySupplementaryItem {
        return NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .estimated(UX.estimatedHeaderHeight)
            ),
            elementKind: UICollectionView.elementKindSectionHeader,
            alignment: .top
        )
    }
    
    private func updateScrollInsets() {
        let isAtTop = collectionView.contentOffset.y <= -collectionView.contentInset.top
        let effectiveVisibleContentInsets = contentMode.isDetached ? .zero : visibleContentInsets
        let topInset = folder == nil
        ? effectiveVisibleContentInsets.top + UX.topInset
        : max(effectiveVisibleContentInsets.top, view.safeAreaInsets.top) + UX.folderTopInset
        let contentInset = UIEdgeInsets(
            top: topInset,
            left: 0,
            bottom: effectiveVisibleContentInsets.bottom + UX.bottomInset,
            right: 0
        )
        collectionView.contentInset = contentInset
        collectionView.scrollIndicatorInsets = contentInset
        if isAtTop {
            collectionView.contentOffset.y = -contentInset.top
        }
    }
    
    private func updateWallpaper() {
        guard Prefs.HomepageSettings.showsWallpaper,
              !contentMode.isDetached else {
            wallpaperImageView.image = nil
            return
        }
        wallpaperImageView.image = HomepageWallpaper.image
    }
    
    // MARK: - Notifications
    
    @objc private func homepageSettingsDidChange() {
        updateWallpaper()
        reloadSectionData()
        applySnapshot(animatingDifferences: true)
    }
    
    @objc private func appUpdateAvailable() {
        applySnapshot(animatingDifferences: true)
    }
    
    @objc private func bookmarksDidChange() {
        reloadFavoriteItems()
        applySnapshot(animatingDifferences: true)
    }
    
    @objc private func historyDidChange() {
        guard displayedSections.contains(.frequentlyVisited) else {
            return
        }
        
        reloadFrequentlyVisitedSites()
        applySnapshot(animatingDifferences: true)
    }
    
    @objc private func recentlyClosedTabsDidChange() {
        let storedTabIDs = tabStore.recentlyClosedTabs(limit: Prefs.HomepageSettings.recentlyClosedTabLimit).map(\.id)
        guard displayedSections.contains(.recentlyClosedTabs),
              storedTabIDs != recentlyClosedTabs.map(\.id) else {
            return
        }
        
        reloadRecentlyClosedTabs()
        applySnapshot(animatingDifferences: true)
    }
}

// MARK: - Collection View Delegate

extension HomepageRootViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        switch dataSource.itemIdentifier(for: indexPath) {
        case let .favorite(guid):
            selectFavorite(guid: guid)
        case let .recentlyClosedTab(id):
            delegate?.homepageDidSelectRecentlyClosedTab(id: id)
        case .recommendation, .privateBrowsing, .frequentlyVisited, nil:
            break
        }
    }
    
    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let cell = collectionView.cellForItem(at: indexPath) else {
            return nil
        }
        
        switch dataSource.itemIdentifier(for: indexPath) {
        case let .favorite(guid):
            return favoriteContextMenuConfiguration(guid: guid, cell: cell as! FavoriteCollectionViewCell)
        case let .recentlyClosedTab(id):
            return recentlyClosedTabContextMenuConfiguration(id: id, sourceView: cell)
        case .recommendation, .privateBrowsing, .frequentlyVisited, nil:
            return nil
        }
    }
    
    func collectionView(
        _ collectionView: UICollectionView,
        previewForHighlightingContextMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        return favoriteContextMenuPreview(for: configuration)
    }
    
    func collectionView(
        _ collectionView: UICollectionView,
        previewForDismissingContextMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        return favoriteContextMenuPreview(for: configuration)
    }
    
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        delegate?.homepageDidStartScrolling()
    }
}
