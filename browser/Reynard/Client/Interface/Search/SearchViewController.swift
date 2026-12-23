//
//  SearchViewController.swift
//  Reynard
//
//  Created by Minh Ton on 1/6/26.
//

import UIKit

protocol SearchViewControllerDelegate: AnyObject {
    func searchViewController(_ controller: SearchViewController, didSelectSuggestion suggestion: String, result: UserDataSearchResult?)
    func searchViewController(_ controller: SearchViewController, didUpdateAutocompleteFor query: String, result: UserDataSearchResult?, topDomain: String?)
    func searchViewControllerDidStartScrolling(_ controller: SearchViewController)
}

final class SearchViewController: UIViewController, UITableViewDelegate {
    private enum UX {
        static let limitedCompletionCountWithUserData = 4
        static let tableInset: CGFloat = 8
        static let estimatedRowHeight: CGFloat = 60
        static let sectionHeaderHeight: CGFloat = 34
        static let bestMatchHeaderHeight: CGFloat = 8
        static let headerLabelLeading: CGFloat = 24
        static let headerLabelTrailing: CGFloat = 16
        static let headerLabelTop: CGFloat = 10
        static let headerLabelBottom: CGFloat = 6
        static let sectionHeaderFontSize: CGFloat = 15
    }
    
    private nonisolated enum SuggestionSection: Hashable {
        case bestMatch
        case topDomains
        case searchSuggestions
        case userDataResults
    }
    
    private nonisolated enum SuggestionRow: Hashable {
        case bestMatch(UserDataSearchResult)
        case topDomain(String, query: String)
        case autocomplete(query: String)
        case completion(String, query: String)
        case userDataResult(UserDataSearchResult)
    }
    
    weak var delegate: SearchViewControllerDelegate?
    var overlayContentHeightDidChange: ((CGFloat) -> Void)?
    
    private let viewModel: SearchViewModel
    private var results = SearchResults.empty
    private var chromeMode: BrowserChromeMode = .phone
    private var lastReportedOverlayContentHeight: CGFloat = -1
    private var selectedSuggestion: SuggestionRow?
    
    private let tableView: UITableView = {
        let tableView = UITableView(frame: .zero, style: .grouped)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.alwaysBounceVertical = true
        tableView.backgroundColor = .clear
        tableView.keyboardDismissMode = .none
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.showsVerticalScrollIndicator = false
        if #available(iOS 15.0, *) {
            tableView.sectionHeaderTopPadding = 0
        }
        return tableView
    }()
    
    private lazy var dataSource = UITableViewDiffableDataSource<SuggestionSection, SuggestionRow>(
        tableView: tableView
    ) { [weak self] tableView, indexPath, row in
        return self?.dequeueCell(for: row, at: indexPath)
    }
    
    // MARK: - Lifecycle
    
    init(viewModel: SearchViewModel = SearchViewModel()) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        configureViewModel()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        configureAppearance()
        configureTableView()
        configureHierarchy()
        configureConstraints()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        reportOverlayContentHeightIfNeeded()
    }
    
    // MARK: - Public API
    
    func updateQuery(_ query: String, openTabs: [UserDataSearch.OpenTab]) {
        viewModel.updateQuery(query, openTabs: openTabs)
    }
    
    func clearSuggestions() {
        viewModel.clear()
    }
    
    func setChromeMode(_ chromeMode: BrowserChromeMode) {
        guard self.chromeMode != chromeMode else {
            return
        }
        
        self.chromeMode = chromeMode
        tableView.reloadData()
        reportOverlayContentHeightIfNeeded()
    }
    
    var hasSuggestions: Bool {
        return dataSource.snapshot().numberOfItems > 0
    }
    
    func moveSuggestionSelection(by offset: Int) {
        let rows = dataSource.snapshot().itemIdentifiers
        guard !rows.isEmpty,
              offset != 0 else {
            return
        }
        
        let currentIndex = selectedSuggestion.flatMap { rows.firstIndex(of: $0) } ?? 0
        let selectedIndex = (currentIndex + offset + rows.count) % rows.count
        selectedSuggestion = rows[selectedIndex]
        updateVisibleSuggestionHighlights()
        
        guard let indexPath = dataSource.indexPath(for: rows[selectedIndex]) else {
            return
        }
        scrollToSuggestionIfNeeded(at: indexPath, offset: offset)
    }
    
    @discardableResult
    func submitSelectedSuggestion() -> Bool {
        guard let selectedSuggestion else {
            return false
        }
        selectSuggestion(selectedSuggestion)
        return true
    }
    
    // MARK: - UITableViewDelegate
    
    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        (cell as? SuggestionCell)?.setFilledBackgroundVisible(isSuggestionHighlighted(at: indexPath))
    }
    
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let sectionKind = suggestionSection(at: section) else {
            return nil
        }
        
        switch sectionKind {
        case .bestMatch:
            return UIView()
        case .topDomains:
            return nil
        case .searchSuggestions:
            return makeSectionHeaderView(title: String(format: NSLocalizedString("%@ Suggestions", comment: "Search provider name"), viewModel.searchSuggestionProvider.name))
        case .userDataResults:
            return makeSectionHeaderView(title: NSLocalizedString("Bookmarks, History, and Tabs", comment: ""))
        }
    }
    
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        guard let sectionKind = suggestionSection(at: section) else {
            return .leastNormalMagnitude
        }
        
        switch sectionKind {
        case .bestMatch:
            return UX.bestMatchHeaderHeight
        case .topDomains:
            return .leastNormalMagnitude
        case .searchSuggestions, .userDataResults:
            return UX.sectionHeaderHeight
        }
    }
    
    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        return isTopSection(section) ? UIView() : nil
    }
    
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        return isTopSection(section) ? UX.bestMatchHeaderHeight : .leastNormalMagnitude
    }
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let suggestionRow = dataSource.itemIdentifier(for: indexPath) else {
            return
        }
        selectSuggestion(suggestionRow)
    }
    
    private func selectSuggestion(_ suggestionRow: SuggestionRow) {
        switch suggestionRow {
        case let .bestMatch(result), let .userDataResult(result):
            delegate?.searchViewController(self, didSelectSuggestion: result.url.absoluteString, result: result)
        case let .topDomain(domain, _):
            delegate?.searchViewController(self, didSelectSuggestion: "https://\(domain)", result: nil)
        case let .autocomplete(suggestion), let .completion(suggestion, _):
            delegate?.searchViewController(self, didSelectSuggestion: suggestion, result: nil)
        }
    }
    
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        delegate?.searchViewControllerDidStartScrolling(self)
    }
    
    // MARK: - View Model
    
    private func configureViewModel() {
        viewModel.resultsDidChange = { [weak self] updatedResults in
            self?.applyResults(updatedResults)
        }
    }
    
    private func applyResults(_ newResults: SearchResults) {
        if newResults.query != results.query {
            selectedSuggestion = nil
        }
        
        let keepsDisplayedResults = newResults.isAwaitingUserData && results.hasQuery
        guard !keepsDisplayedResults else {
            updateVisibleSuggestionHighlights()
            updateAutocomplete(for: newResults)
            return
        }
        
        results = newResults
        applySnapshot()
        updateAutocomplete(for: newResults)
        reportOverlayContentHeightIfNeeded()
    }
    
    private func updateAutocomplete(for results: SearchResults) {
        let topDomain = results.bestMatch == nil ? results.topDomainCompletions.first : nil
        delegate?.searchViewController(
            self,
            didUpdateAutocompleteFor: results.query,
            result: results.hasQuery ? results.bestMatch : nil,
            topDomain: results.hasQuery ? topDomain : nil
        )
    }
    
    // MARK: - Configuration
    
    private func configureAppearance() {
        view.backgroundColor = .clear
    }
    
    private func configureTableView() {
        tableView.delegate = self
        tableView.estimatedRowHeight = UX.estimatedRowHeight
        tableView.contentInset = UIEdgeInsets(top: UX.tableInset, left: 0, bottom: UX.tableInset, right: 0)
        tableView.scrollIndicatorInsets = UIEdgeInsets(top: UX.tableInset, left: 0, bottom: UX.tableInset, right: 0)
        tableView.register(SearchSuggestionCell.self, forCellReuseIdentifier: SearchSuggestionCell.reuseIdentifier)
        tableView.register(UserDataSuggestionCell.self, forCellReuseIdentifier: UserDataSuggestionCell.reuseIdentifier)
    }
    
    private func configureHierarchy() {
        view.addSubview(tableView)
    }
    
    private func configureConstraints() {
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }
    
    private func makeSectionHeaderView(title: String) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: UX.sectionHeaderFontSize, weight: .semibold)
        label.textColor = .secondaryLabel
        label.text = title
        
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: UX.headerLabelLeading),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -UX.headerLabelTrailing),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -UX.headerLabelBottom),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: UX.headerLabelTop),
        ])
        
        return container
    }
    
    // MARK: - Rows
    
    private var showsUserDataResults: Bool {
        return results.hasQuery && !results.userDataResults.isEmpty
    }
    
    private var visibleCompletions: [String] {
        guard showsUserDataResults else {
            return results.completions
        }
        
        return Array(results.completions.prefix(UX.limitedCompletionCountWithUserData))
    }
    
    private func suggestionRows(in section: SuggestionSection) -> [SuggestionRow] {
        switch section {
        case .bestMatch:
            guard results.hasQuery else {
                return []
            }
            
            return results.bestMatch.map { [.bestMatch($0)] } ?? []
        case .topDomains:
            guard results.hasQuery, results.bestMatch == nil else {
                return []
            }
            
            return results.topDomainCompletions.map { .topDomain($0, query: results.query) }
        case .searchSuggestions:
            let completions = visibleCompletions.map { SuggestionRow.completion($0, query: results.query) }
            guard results.hasQuery else {
                return completions
            }
            
            return [.autocomplete(query: results.query)] + completions
        case .userDataResults:
            guard showsUserDataResults else {
                return []
            }
            
            return results.userDataResults.map { .userDataResult($0) }
        }
    }
    
    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<SuggestionSection, SuggestionRow>()
        let sections: [SuggestionSection] = [.bestMatch, .topDomains, .searchSuggestions, .userDataResults]
        for section in sections {
            let rows = suggestionRows(in: section)
            guard !rows.isEmpty else {
                continue
            }
            
            snapshot.appendSections([section])
            snapshot.appendItems(rows, toSection: section)
        }
        
        guard snapshot.itemIdentifiers != dataSource.snapshot().itemIdentifiers else {
            return
        }
        
        if let selectedSuggestion,
           snapshot.indexOfItem(selectedSuggestion) == nil {
            self.selectedSuggestion = nil
        }
        dataSource.apply(snapshot, animatingDifferences: false)
        updateVisibleSuggestionHighlights()
    }
    
    private func suggestionSection(at index: Int) -> SuggestionSection? {
        let sections = dataSource.snapshot().sectionIdentifiers
        guard sections.indices.contains(index) else {
            return nil
        }
        
        return sections[index]
    }
    
    private func isTopSection(_ index: Int) -> Bool {
        let section = suggestionSection(at: index)
        return section == .bestMatch || section == .topDomains
    }
    
    private func isSuggestionHighlighted(at indexPath: IndexPath) -> Bool {
        let highlightedSuggestion = selectedSuggestion ?? dataSource.snapshot().itemIdentifiers.first
        return dataSource.itemIdentifier(for: indexPath) == highlightedSuggestion
    }
    
    private func updateVisibleSuggestionHighlights() {
        tableView.indexPathsForVisibleRows?.forEach { indexPath in
            let cell = tableView.cellForRow(at: indexPath) as? SuggestionCell
            cell?.setFilledBackgroundVisible(isSuggestionHighlighted(at: indexPath))
        }
    }
    
    private func scrollToSuggestionIfNeeded(at indexPath: IndexPath, offset: Int) {
        tableView.layoutIfNeeded()
        let visibleBounds = tableView.bounds.inset(by: tableView.adjustedContentInset)
        guard !visibleBounds.contains(tableView.rectForRow(at: indexPath)) else {
            return
        }
        tableView.scrollToRow(
            at: indexPath,
            at: offset > 0 ? .bottom : .top,
            animated: false
        )
    }
    
    // MARK: - Cells
    
    private func dequeueCell(for row: SuggestionRow, at indexPath: IndexPath) -> UITableViewCell {
        switch row {
        case let .bestMatch(result):
            let cell = tableView.dequeueReusableCell(
                withIdentifier: UserDataSuggestionCell.reuseIdentifier,
                for: indexPath
            ) as! UserDataSuggestionCell
            cell.apply(result: result, showsFavicon: true)
            return cell
        case let .topDomain(domain, query):
            let cell = tableView.dequeueReusableCell(
                withIdentifier: SearchSuggestionCell.reuseIdentifier,
                for: indexPath
            ) as! SearchSuggestionCell
            cell.apply(text: domain, query: query)
            cell.setIcon(UIImage(named: "reynard.globe"))
            cell.setTrailingIconVisible(true)
            cell.setTrailingIconDirection(upward: chromeMode != .phone)
            return cell
        case let .autocomplete(query):
            let cell = tableView.dequeueReusableCell(
                withIdentifier: SearchSuggestionCell.reuseIdentifier,
                for: indexPath
            ) as! SearchSuggestionCell
            cell.apply(text: query, query: query)
            cell.setIcon(UIImage(named: "reynard.magnifyingglass"))
            cell.setTrailingIconVisible(false)
            return cell
        case let .completion(completion, query):
            let cell = tableView.dequeueReusableCell(
                withIdentifier: SearchSuggestionCell.reuseIdentifier,
                for: indexPath
            ) as! SearchSuggestionCell
            cell.apply(text: completion, query: query)
            cell.setIcon(UIImage(named: "reynard.magnifyingglass"))
            cell.setTrailingIconVisible(true)
            cell.setTrailingIconDirection(upward: chromeMode != .phone)
            return cell
        case let .userDataResult(result):
            let cell = tableView.dequeueReusableCell(
                withIdentifier: UserDataSuggestionCell.reuseIdentifier,
                for: indexPath
            ) as! UserDataSuggestionCell
            cell.apply(result: result)
            return cell
        }
    }
    
    // MARK: - Content Height
    
    private func reportOverlayContentHeightIfNeeded() {
        guard isViewLoaded else {
            return
        }
        
        tableView.layoutIfNeeded()
        let contentHeight = tableView.contentSize.height
        guard abs(contentHeight - lastReportedOverlayContentHeight) > 0.5 else {
            return
        }
        
        lastReportedOverlayContentHeight = contentHeight
        DispatchQueue.main.async { [weak self] in
            guard self?.lastReportedOverlayContentHeight == contentHeight else {
                return
            }
            self?.overlayContentHeightDidChange?(contentHeight)
        }
    }
}
