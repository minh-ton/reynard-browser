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
        static let frequentlyVisitedCardWidth: CGFloat = 150
        static let frequentlyVisitedCardHeight: CGFloat = 120
        static let frequentlyVisitedCardSpacing: CGFloat = 16
        static let recentlyClosedTabsTitleTopSpacing: CGFloat = 14
        static let recentlyClosedTabsTitleBottomSpacing: CGFloat = 16
        static let recentlyClosedTabHeight: CGFloat = 44
        static let recentlyClosedTabSpacing: CGFloat = 10
        static let shadowMargin: CGFloat = 20
        static let firstAppearanceFavoriteLimit = 12
    }
    
    private enum AppearanceState {
        case disappeared
        case appearing
        case appeared
        case disappearing
    }
    
    private enum UpdatePolicy {
        case firstAppearance
        case full
    }
    
    weak var delegate: HomepageSectionDelegate?
    let bookmarkStore: BookmarkStore
    let historyStore = HistoryStore.shared
    let metadataStore = SiteMetadataStore.shared
    let tabStore = TabManagementStore.shared
    let folder: BookmarkFolderSnapshot?
    private let sections: [HomepageSection]
    private var isPrivateBrowsing: Bool
    private var showsCardsOnly = false
    private(set) var contentMode: HomepageContentMode = .embeddedNarrow
    private var visibleContentInsets: UIEdgeInsets = .zero
    private var appearanceState: AppearanceState = .disappeared
    private var updatePolicy: UpdatePolicy = .full
    private var didAppearAtLeastOnce = false
    private var hasMadeFirstCommit = false
    private var hasDeferredUpdates = false
    private var hasAppliedInitialSnapshot = false
    private var isPresentingContextMenu = false
    
    var favoritesFolderGUID: String?
    var favoriteItems: [BookmarkContentSnapshot] = []
    var folderPreviewBookmarks: [String: [BookmarkSnapshot]] = [:]
    var showsExpandedFavorites = false
    var frequentlyVisitedSites: [HistorySiteSnapshot] = []
    var siteMetadata: [URL: SiteMetadataSnapshot] = [:]
    var recentlyClosedTabs: [TabManagementStore.RecentlyClosedTabSnapshot] = []
    
    private let cellBackdropGroupName = "homepage-cell-\(UUID().uuidString)"
    private let cellBackdropCaptureView = _UIVisualEffectBackdropView()
    private(set) var usesVibrantAppearance = false
    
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
        releaseFrequentlyVisitedMetadata()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        title = folder?.title
        observeChanges()
        configureCollectionView()
        configureHierarchy()
        configureConstraints()
        updatePolicy = currentUpdatePolicy()
        reloadData(animatingDifferences: false)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        appearanceState = .appearing
        
        if folder == nil {
            historyStore.recomputeFrequentSitesIfNecessary()
        }
        
        if view.window != nil {
            applyDeferredUpdates()
        }
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        defer {
            appearanceState = .appeared
        }
        
        guard folder == nil,
              !didAppearAtLeastOnce else {
            return
        }
        
        didAppearAtLeastOnce = true
        updatePolicyDidChange()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        appearanceState = .disappearing
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        appearanceState = .disappeared
    }
    
    override func viewDidMove(to window: UIWindow?, shouldAppearOrDisappear: Bool) {
        super.viewDidMove(to: window, shouldAppearOrDisappear: shouldAppearOrDisappear)
        guard window != nil else {
            return
        }
        
        applyDeferredUpdates()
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
        
        updatePolicyDidChange()
        collapseFavoritesIfNeeded()
        updateScrollInsets()
        collectionView.collectionViewLayout.invalidateLayout()
        reloadData(animatingDifferences: false)
    }
    
    func setUsesVibrantAppearance(_ usesVibrantAppearance: Bool) {
        guard self.usesVibrantAppearance != usesVibrantAppearance else {
            return
        }
        
        self.usesVibrantAppearance = usesVibrantAppearance
        guard isViewLoaded else {
            return
        }
        
        updateCellBackdropRenderMode()
        reloadData(animatingDifferences: true)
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
        
        reloadData(animatingDifferences: false)
    }
    
    func setShowsCardsOnly(_ showsCardsOnly: Bool) {
        guard self.showsCardsOnly != showsCardsOnly else {
            return
        }
        
        self.showsCardsOnly = showsCardsOnly
        guard isViewLoaded else {
            return
        }
        
        reloadData(animatingDifferences: false)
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
            FrequentlyVisitedSiteCollectionViewCell.self,
            forCellWithReuseIdentifier: FrequentlyVisitedSiteCollectionViewCell.reuseIdentifier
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
        cellBackdropCaptureView.frame = view.bounds
        cellBackdropCaptureView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cellBackdropCaptureView.renderMode = 0
        cellBackdropCaptureView.captureGroup.groupName = cellBackdropGroupName
        view.addSubview(cellBackdropCaptureView)
        view.addSubview(collectionView)
    }
    
    private func configureConstraints() {
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }
    
    private func observeChanges() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(bookmarksDidChange(_:)),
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
            selector: #selector(appUpdateStatusDidChange),
            name: .appUpdateAvailable,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appUpdateStatusDidChange),
            name: .appVersionUnsupported,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(frequentSitesDidChange),
            name: .frequentSitesDidChange,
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
        
        let displayedCard = self.displayedCard
        return sections.filter { section in
            let isHiddenSiteSection = showsCardsOnly && section.isSiteSection
            guard !isHiddenSiteSection else {
                return false
            }
            
            switch section {
            case .recommendation, .privateBrowsing:
                return section == displayedCard
            case .favorites:
                return Prefs.HomepageSettings.showsFavorites &&
                (!isPrivateBrowsing || Prefs.HomepageSettings.showsFavoritesInPrivateBrowsing)
            case .frequentlyVisited:
                return Prefs.HomepageSettings.showsFrequentlyVisited &&
                (!isPrivateBrowsing || Prefs.HomepageSettings.showsFrequentlyVisitedInPrivateBrowsing)
            case .recentlyClosedTabs:
                return Prefs.HomepageSettings.showsRecentlyClosedTabs && !isPrivateBrowsing
            }
        }
    }
    
    private var displayedCard: HomepageSection? {
        if BrowserUpdates.shared.isUnsupported {
            return .recommendation(.updateAvailable)
        }
        
        if isPrivateBrowsing {
            return .privateBrowsing
        }
        
        let recommendation = HomepageRecommendation.allCases.first(where: isRecommendationAvailable)
        return recommendation.map { .recommendation($0) }
    }
    
    private var snapshotSections: [HomepageSection] {
        guard updatePolicy == .firstAppearance,
              let firstSiteSection = displayedSections.first(where: \.isSiteSection) else {
            return displayedSections
        }
        
        return displayedSections.filter { section in
            return !section.isSiteSection || section == firstSiteSection
        }
    }
    
    func reloadData(animatingDifferences: Bool) {
        guard !isPresentingContextMenu,
              viewIfLoaded?.window != nil,
              appearanceState != .disappeared else {
            hasDeferredUpdates = true
            return
        }
        
        let hasAppeared = appearanceState == .appeared
        applySnapshot(animatingDifferences: animatingDifferences && hasAppeared)
    }
    
    private func applyDeferredUpdates() {
        defer {
            hasMadeFirstCommit = true
        }
        
        guard hasDeferredUpdates else {
            return
        }
        
        hasDeferredUpdates = false
        let applyUpdates = { [weak self] in
            UIView.performWithoutAnimation {
                self?.applySnapshot(animatingDifferences: false)
            }
        }
        
        let shouldDeferUntilKeyboardAnimatesIn = delegate?.homepageShouldDeferLoadingContentUntilKeyboardAnimatesIn == true
        guard hasMadeFirstCommit,
              !shouldDeferUntilKeyboardAnimatesIn else {
            UIApplication.shared._performBlock(afterCATransactionCommits: applyUpdates)
            return
        }
        
        applyUpdates()
    }
    
    func applySnapshot(animatingDifferences: Bool) {
        guard viewIfLoaded?.window != nil else {
            return
        }
        
        let previousSnapshot = dataSource.snapshot()
        let wasEmpty = previousSnapshot.numberOfSections == 0
        let snapshot = currentSnapshot()
        dataSource.apply(snapshot, animatingDifferences: animatingDifferences)
        
        let isEmpty = snapshot.numberOfSections == 0
        let didChangeEmptiness = isEmpty != wasEmpty
        if !hasAppliedInitialSnapshot || didChangeEmptiness {
            updateCellBackdropRenderMode()
        }
        
        guard hasAppliedInitialSnapshot else {
            hasAppliedInitialSnapshot = true
            return
        }
        
        reconfigureVisibleViews(in: snapshot, previousSnapshot: previousSnapshot, animatingDifferences: animatingDifferences)
    }
    
    private func currentSnapshot() -> NSDiffableDataSourceSnapshot<HomepageSection, HomepageItem> {
        reloadSectionData()
        var snapshot = NSDiffableDataSourceSnapshot<HomepageSection, HomepageItem>()
        for section in snapshotSections {
            let items = items(for: section)
            guard !items.isEmpty else {
                continue
            }
            
            snapshot.appendSections([section])
            snapshot.appendItems(items, toSection: section)
        }
        
        return snapshot
    }
    
    private func reloadSectionData() {
        for section in snapshotSections {
            switch section {
            case .favorites:
                if favoritesFolderGUID == nil {
                    reloadFavoriteItems()
                }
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
            return [.recommendation(recommendation)]
        case .privateBrowsing:
            return [.privateBrowsing]
        case .favorites:
            let isFirstAppearance = updatePolicy == .firstAppearance
            let favoriteItemLimit = isFirstAppearance ? UX.firstAppearanceFavoriteLimit : displayedFavoriteItems.count
            return displayedFavoriteItems.prefix(favoriteItemLimit).map { .favorite(guid: $0.guid) }
        case .frequentlyVisited:
            return frequentlyVisitedSites.map { .frequentlyVisitedSite($0.url) }
        case .recentlyClosedTabs:
            return recentlyClosedTabs.map { .recentlyClosedTab($0.id) }
        }
    }
    
    private func isRecommendationAvailable(_ recommendation: HomepageRecommendation) -> Bool {
        switch recommendation {
        case .updateAvailable:
            return UpdateAvailableCollectionViewCell.isAvailable
        case .performance:
            return PerformanceRecommendationCollectionViewCell.isAvailable
        case .donation:
            return DonationRecommendationCollectionViewCell.isAvailable
        }
    }
    
    // MARK: - Update Policy
    
    private func updatePolicyDidChange() {
        let policy = currentUpdatePolicy()
        guard policy != updatePolicy else {
            return
        }
        
        updatePolicy = policy
        if updatePolicy == .full {
            favoritesFolderGUID = nil
        }
        
        reloadData(animatingDifferences: true)
    }
    
    private func currentUpdatePolicy() -> UpdatePolicy {
        guard folder == nil else {
            return .full
        }
        
        let showsAllContent = contentMode.isDetached || didAppearAtLeastOnce
        return showsAllContent ? .full : .firstAppearance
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
        case .frequentlyVisitedSite:
            return FrequentlyVisitedSiteCollectionViewCell.reuseIdentifier
        case .recentlyClosedTab:
            return RecentlyClosedTabCollectionViewCell.reuseIdentifier
        }
    }
    
    private func configure(_ cell: UICollectionViewCell, for item: HomepageItem) {
        (cell as? HomepageBackdropCapturing)?.setBackdropCaptureView(cellBackdropCaptureView, groupName: cellBackdropGroupName)
        switch item {
        case .recommendation(.performance):
            let cell = cell as! PerformanceRecommendationCollectionViewCell
            cell.delegate = delegate
            cell.setUsesVibrantAppearance(usesVibrantAppearance)
            cell.configure(contentMode: contentMode)
        case .recommendation(.updateAvailable):
            let cell = cell as! UpdateAvailableCollectionViewCell
            cell.delegate = delegate
            cell.setUsesVibrantAppearance(usesVibrantAppearance)
            cell.configure(contentMode: contentMode)
        case .recommendation(.donation):
            let cell = cell as! DonationRecommendationCollectionViewCell
            cell.delegate = delegate
            cell.setUsesVibrantAppearance(usesVibrantAppearance)
            cell.configure(contentMode: contentMode)
        case .privateBrowsing:
            let cell = cell as! PrivateBrowsingCollectionViewCell
            cell.setUsesVibrantAppearance(usesVibrantAppearance)
            cell.configure(contentMode: contentMode)
        case let .favorite(guid):
            configureFavoriteCell(cell, guid: guid)
        case let .frequentlyVisitedSite(url):
            configureFrequentlyVisitedSiteCell(cell as! FrequentlyVisitedSiteCollectionViewCell, url: url)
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
                    self?.tabStore.clearRecentlyClosedTabs()
                }
            )
        case .recommendation, .privateBrowsing:
            break
        }
    }
    
    private func reconfigureVisibleViews(
        in snapshot: NSDiffableDataSourceSnapshot<HomepageSection, HomepageItem>,
        previousSnapshot: NSDiffableDataSourceSnapshot<HomepageSection, HomepageItem>,
        animatingDifferences: Bool
    ) {
        let headerKind = UICollectionView.elementKindSectionHeader
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: headerKind) {
            let section = snapshot.sectionIdentifiers[indexPath.section]
            guard previousSnapshot.indexOfSection(section) != nil,
                  let headerView = collectionView.supplementaryView(forElementKind: headerKind, at: indexPath) as? HomepageSectionHeaderView else {
                continue
            }
            configure(headerView, forSectionAt: indexPath.section)
        }
        
        guard #available(iOS 15.0, *) else {
            reconfigureVisibleCells(previousSnapshot: previousSnapshot)
            return
        }
        
        let visibleItems = collectionView.indexPathsForVisibleItems
            .compactMap(dataSource.itemIdentifier(for:))
            .filter { previousSnapshot.indexOfItem($0) != nil }
        guard !visibleItems.isEmpty else {
            return
        }
        
        var snapshot = snapshot
        snapshot.reconfigureItems(visibleItems)
        let applyReconfiguration = {
            self.dataSource.apply(snapshot, animatingDifferences: true)
        }
        
        guard animatingDifferences else {
            UIView.performWithoutAnimation(applyReconfiguration)
            return
        }
        
        applyReconfiguration()
    }
    
    private func reconfigureVisibleCells(previousSnapshot: NSDiffableDataSourceSnapshot<HomepageSection, HomepageItem>) {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath),
                  let item = dataSource.itemIdentifier(for: indexPath),
                  previousSnapshot.indexOfItem(item) != nil else {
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
        
        let group = NSCollectionLayoutGroup.custom(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(itemHeight))
        ) { _ in
            return (0..<columnCount).map { column in
                NSCollectionLayoutGroupCustomItem(frame: CGRect(
                    x: UX.favoriteHorizontalInset + (CGFloat(column) * (itemWidth + interitemSpacing)),
                    y: 0,
                    width: itemWidth,
                    height: itemHeight
                ))
            }
        }
        
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = UX.favoriteRowSpacing
        section.contentInsets.top = UX.favoriteShadowPadding
        if folder == nil {
            section.boundarySupplementaryItems = [makeHeaderItem()]
        }
        return section
    }
    
    private func frequentlyVisitedLayoutSection() -> NSCollectionLayoutSection {
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1),
            heightDimension: .fractionalHeight(1)
        ))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .absolute(UX.frequentlyVisitedCardWidth),
                heightDimension: .absolute(UX.frequentlyVisitedCardHeight)
            ),
            subitems: [item]
        )
        
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuous
        section.interGroupSpacing = UX.frequentlyVisitedCardSpacing
        section.contentInsets.top = UX.frequentlyVisitedTitleBottomSpacing
        section.contentInsets.bottom = UX.shadowMargin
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
        : view.safeAreaInsets.top + UX.folderTopInset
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
    
    private func updateCellBackdropRenderMode() {
        cellBackdropCaptureView.renderMode = usesVibrantAppearance ? 1 : 0
    }
    
    // MARK: - Notifications
    
    @objc private func homepageSettingsDidChange() {
        collapseFavoritesIfNeeded()
        reloadData(animatingDifferences: true)
    }
    
    @objc private func appUpdateStatusDidChange() {
        reloadData(animatingDifferences: true)
    }
    
    @objc private func bookmarksDidChange(_ notification: Notification) {
        let changedFolderGUIDs = notification.userInfo?[BookmarkStore.changedFolderGUIDsUserInfoKey] as? Set<String>
        if favoritesNeedReload(changedFolderGUIDs: changedFolderGUIDs) {
            favoritesFolderGUID = nil
        }
        
        reloadData(animatingDifferences: true)
    }
    
    @objc private func frequentSitesDidChange() {
        guard displayedSections.contains(.frequentlyVisited) else {
            return
        }
        
        reloadData(animatingDifferences: true)
    }
    
    @objc private func recentlyClosedTabsDidChange() {
        let storedTabIDs = tabStore.recentlyClosedTabs(limit: Prefs.HomepageSettings.recentlyClosedTabLimit).map(\.id)
        guard displayedSections.contains(.recentlyClosedTabs),
              storedTabIDs != recentlyClosedTabs.map(\.id) else {
            return
        }
        
        reloadData(animatingDifferences: true)
    }
}

// MARK: - Collection View Delegate

extension HomepageRootViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        switch dataSource.itemIdentifier(for: indexPath) {
        case let .favorite(guid):
            selectFavorite(guid: guid)
        case let .frequentlyVisitedSite(url):
            selectFrequentlyVisitedSite(url: url)
        case let .recentlyClosedTab(id):
            delegate?.homepageDidSelectRecentlyClosedTab(id: id)
        case .recommendation, .privateBrowsing, nil:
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
        case let .frequentlyVisitedSite(url):
            return frequentlyVisitedSiteContextMenuConfiguration(url: url, sourceView: cell)
        case let .recentlyClosedTab(id):
            return recentlyClosedTabContextMenuConfiguration(id: id, sourceView: cell)
        case .recommendation, .privateBrowsing, nil:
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
    
    @available(iOS 13.2, *)
    func collectionView(
        _ collectionView: UICollectionView,
        willDisplayContextMenu configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionAnimating?
    ) {
        isPresentingContextMenu = true
    }
    
    @available(iOS 13.2, *)
    func collectionView(
        _ collectionView: UICollectionView,
        willEndContextMenuInteraction configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionAnimating?
    ) {
        animator?.addAnimations { [weak self] in
            guard let self else {
                return
            }
            
            self.isPresentingContextMenu = false
            if self.hasDeferredUpdates {
                self.reloadData(animatingDifferences: true)
                self.hasDeferredUpdates = false
            }
        }
    }
    
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        delegate?.homepageDidStartScrolling()
    }
}
