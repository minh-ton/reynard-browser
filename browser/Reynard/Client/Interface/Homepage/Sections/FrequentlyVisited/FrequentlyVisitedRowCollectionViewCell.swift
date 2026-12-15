//
//  FrequentlyVisitedRowCollectionViewCell.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

protocol FrequentlyVisitedRowDelegate: AnyObject {
    func configureFrequentlyVisitedSiteCell(_ cell: FrequentlyVisitedSiteCollectionViewCell, url: URL)
    func frequentlyVisitedSiteContextMenuConfiguration(url: URL, sourceView: UIView) -> UIContextMenuConfiguration?
    func selectFrequentlyVisitedSite(url: URL)
}

final class FrequentlyVisitedRowCollectionViewCell: UICollectionViewCell {
    private enum UX {
        static let cardWidth: CGFloat = 150
        static let cardHeight: CGFloat = 120
        static let cardSpacing: CGFloat = 16
        static let shadowMargin: CGFloat = 20
    }
    
    static let reuseIdentifier = "FrequentlyVisitedRowCollectionViewCell"
    static let height = UX.cardHeight + UX.shadowMargin
    
    private weak var delegate: FrequentlyVisitedRowDelegate?
    private var urls: [URL] = []
    
    private let siteCollectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: UX.cardWidth, height: UX.cardHeight)
        layout.minimumLineSpacing = UX.cardSpacing
        layout.sectionInset = UIEdgeInsets(
            top: UX.shadowMargin,
            left: UX.shadowMargin,
            bottom: UX.shadowMargin,
            right: UX.shadowMargin
        )
        
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.register(
            FrequentlyVisitedSiteCollectionViewCell.self,
            forCellWithReuseIdentifier: FrequentlyVisitedSiteCollectionViewCell.reuseIdentifier
        )
        return collectionView
    }()
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        siteCollectionView.dataSource = self
        siteCollectionView.delegate = self
        contentView.addSubview(siteCollectionView)
        
        NSLayoutConstraint.activate([
            siteCollectionView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: -UX.shadowMargin),
            siteCollectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: -UX.shadowMargin),
            siteCollectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: UX.shadowMargin),
            siteCollectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func configure(urls: [URL], delegate: FrequentlyVisitedRowDelegate) {
        self.urls = urls
        self.delegate = delegate
        siteCollectionView.reloadData()
    }
    
    func reconfigureSite(url: URL) {
        guard let index = urls.firstIndex(of: url),
              let cell = siteCollectionView.cellForItem(at: IndexPath(item: index, section: 0)) as? FrequentlyVisitedSiteCollectionViewCell else {
            return
        }
        
        delegate?.configureFrequentlyVisitedSiteCell(cell, url: url)
    }
}

// MARK: - Collection View Data Source

extension FrequentlyVisitedRowCollectionViewCell: UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return urls.count
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: FrequentlyVisitedSiteCollectionViewCell.reuseIdentifier,
            for: indexPath
        ) as! FrequentlyVisitedSiteCollectionViewCell
        delegate?.configureFrequentlyVisitedSiteCell(cell, url: urls[indexPath.item])
        return cell
    }
}

// MARK: - Collection View Delegate

extension FrequentlyVisitedRowCollectionViewCell: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        delegate?.selectFrequentlyVisitedSite(url: urls[indexPath.item])
    }
    
    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let cell = collectionView.cellForItem(at: indexPath) else {
            return nil
        }
        
        return delegate?.frequentlyVisitedSiteContextMenuConfiguration(url: urls[indexPath.item], sourceView: cell)
    }
}
