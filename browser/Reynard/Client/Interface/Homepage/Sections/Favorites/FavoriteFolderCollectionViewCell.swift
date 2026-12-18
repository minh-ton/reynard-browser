//
//  FavoriteFolderCollectionViewCell.swift
//  Reynard
//
//  Created by Minh Ton on 22/6/26.
//

import UIKit

final class FavoriteFolderCollectionViewCell: UICollectionViewCell, HomepageBackdropCapturing {
    private enum UX {
        static let maximumIconSize: CGFloat = 74
        static let iconCornerRadius: CGFloat = 17
        static let shadowOpacity: Float = 0.18
        static let shadowRadius: CGFloat = 5
        static let shadowOffsetWidth: CGFloat = 0
        static let shadowOffsetHeight: CGFloat = 2
        static let titleHeight: CGFloat = 34
        static let titleFontSize: CGFloat = 12
        static let previewInset: CGFloat = 7
        static let previewSpacing: CGFloat = 5
        static let previewIconCornerRadius: CGFloat = 6
        static let emptyIconSize: CGFloat = 64
    }
    
    static let reuseIdentifier = "FavoriteFolderCollectionViewCell"
    
    var contextMenuPreviewView: UIView {
        return folderBackgroundView
    }
    
    private static let titleFont = UIFontMetrics(forTextStyle: .caption1).scaledFont(
        for: .systemFont(ofSize: UX.titleFontSize, weight: .semibold)
    )
    
    private let folderBackgroundView: UIVisualEffectView = {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        view.translatesAutoresizingMaskIntoConstraints = false
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.iconCornerRadius
        view.clipsToBounds = true
        return view
    }()
    
    private let emptyIconView: UIImageView = {
        let view = UIImageView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.contentMode = .scaleAspectFit
        view.image = UIImage(named: "reynard.folder")?.withRenderingMode(.alwaysTemplate)
        view.tintColor = .white
        return view
    }()
    
    private let previewGridView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .clear
        return view
    }()
    
    private let titleLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = FavoriteFolderCollectionViewCell.titleFont
        label.textAlignment = .center
        label.textColor = .label
        label.numberOfLines = 2
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    private var previewIconViews: [FavoriteSiteIconView] = []
    private var folderWidthConstraint: NSLayoutConstraint?
    private var folderHeightConstraint: NSLayoutConstraint?
    
    // MARK: - Lifecycle
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureCell()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func prepareForReuse() {
        super.prepareForReuse()
        titleLabel.text = nil
        previewIconViews.forEach { $0.reset() }
        configurePreview(bookmarks: [])
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        updateFolderSize()
    }
    
    func setBackdropCaptureView(_ captureView: UIView, groupName: String) {
        folderBackgroundView.setHomepageIconBackdropCaptureView(captureView, groupName: groupName)
    }
    
    func setUsesVibrantAppearance(_ usesVibrantAppearance: Bool) {
        layer.shadowOpacity = usesVibrantAppearance ? 0 : UX.shadowOpacity
    }
    
    func configure(
        folder: BookmarkFolderSnapshot,
        previewBookmarks: [BookmarkSnapshot],
        titleColor: UIColor
    ) {
        titleLabel.text = folder.title
        titleLabel.textColor = titleColor
        configurePreview(bookmarks: Array(previewBookmarks.prefix(4)))
    }
    
    // MARK: - Configuration
    
    private func configureCell() {
        configureAppearance()
        configureHierarchy()
        configureConstraints()
        configurePreviewIconViews()
        configurePreview(bookmarks: [])
    }
    
    private func configureAppearance() {
        backgroundColor = .clear
        clipsToBounds = false
        contentView.clipsToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = UX.shadowRadius
        layer.shadowOffset = CGSize(width: UX.shadowOffsetWidth, height: UX.shadowOffsetHeight)
    }
    
    private func configureHierarchy() {
        contentView.addSubview(folderBackgroundView)
        folderBackgroundView.contentView.addSubview(emptyIconView)
        folderBackgroundView.contentView.addSubview(previewGridView)
        contentView.addSubview(titleLabel)
    }
    
    private func configureConstraints() {
        let folderWidthConstraint = folderBackgroundView.widthAnchor.constraint(equalToConstant: UX.maximumIconSize)
        let folderHeightConstraint = folderBackgroundView.heightAnchor.constraint(equalToConstant: UX.maximumIconSize)
        self.folderWidthConstraint = folderWidthConstraint
        self.folderHeightConstraint = folderHeightConstraint
        
        NSLayoutConstraint.activate([
            folderBackgroundView.topAnchor.constraint(equalTo: contentView.topAnchor),
            folderBackgroundView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            folderWidthConstraint,
            folderHeightConstraint,
            
            emptyIconView.centerXAnchor.constraint(equalTo: folderBackgroundView.centerXAnchor),
            emptyIconView.centerYAnchor.constraint(equalTo: folderBackgroundView.centerYAnchor),
            emptyIconView.widthAnchor.constraint(equalToConstant: UX.emptyIconSize),
            emptyIconView.heightAnchor.constraint(equalToConstant: UX.emptyIconSize),
            
            previewGridView.leadingAnchor.constraint(equalTo: folderBackgroundView.leadingAnchor, constant: UX.previewInset),
            previewGridView.trailingAnchor.constraint(equalTo: folderBackgroundView.trailingAnchor, constant: -UX.previewInset),
            previewGridView.topAnchor.constraint(equalTo: folderBackgroundView.topAnchor, constant: UX.previewInset),
            previewGridView.bottomAnchor.constraint(equalTo: folderBackgroundView.bottomAnchor, constant: -UX.previewInset),
            
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            titleLabel.topAnchor.constraint(equalTo: folderBackgroundView.bottomAnchor),
            titleLabel.heightAnchor.constraint(equalToConstant: UX.titleHeight),
        ])
    }
    
    private func configurePreviewIconViews() {
        for _ in 0..<4 {
            let iconView = FavoriteSiteIconView()
            iconView.translatesAutoresizingMaskIntoConstraints = false
            iconView.backgroundColor = .white
            iconView.clipsToBounds = true
            iconView.layer.cornerCurve = .continuous
            iconView.layer.cornerRadius = UX.previewIconCornerRadius
            previewGridView.addSubview(iconView)
            previewIconViews.append(iconView)
        }
        
        NSLayoutConstraint.activate([
            previewIconViews[0].leadingAnchor.constraint(equalTo: previewGridView.leadingAnchor),
            previewIconViews[0].topAnchor.constraint(equalTo: previewGridView.topAnchor),
            previewIconViews[0].trailingAnchor.constraint(equalTo: previewGridView.centerXAnchor, constant: -(UX.previewSpacing / 2)),
            previewIconViews[0].bottomAnchor.constraint(equalTo: previewGridView.centerYAnchor, constant: -(UX.previewSpacing / 2)),
            
            previewIconViews[1].leadingAnchor.constraint(equalTo: previewGridView.centerXAnchor, constant: UX.previewSpacing / 2),
            previewIconViews[1].topAnchor.constraint(equalTo: previewGridView.topAnchor),
            previewIconViews[1].trailingAnchor.constraint(equalTo: previewGridView.trailingAnchor),
            previewIconViews[1].bottomAnchor.constraint(equalTo: previewGridView.centerYAnchor, constant: -(UX.previewSpacing / 2)),
            
            previewIconViews[2].leadingAnchor.constraint(equalTo: previewGridView.leadingAnchor),
            previewIconViews[2].topAnchor.constraint(equalTo: previewGridView.centerYAnchor, constant: UX.previewSpacing / 2),
            previewIconViews[2].trailingAnchor.constraint(equalTo: previewGridView.centerXAnchor, constant: -(UX.previewSpacing / 2)),
            previewIconViews[2].bottomAnchor.constraint(equalTo: previewGridView.bottomAnchor),
            
            previewIconViews[3].leadingAnchor.constraint(equalTo: previewGridView.centerXAnchor, constant: UX.previewSpacing / 2),
            previewIconViews[3].topAnchor.constraint(equalTo: previewGridView.centerYAnchor, constant: UX.previewSpacing / 2),
            previewIconViews[3].trailingAnchor.constraint(equalTo: previewGridView.trailingAnchor),
            previewIconViews[3].bottomAnchor.constraint(equalTo: previewGridView.bottomAnchor),
        ])
    }
    
    private func configurePreview(bookmarks: [BookmarkSnapshot]) {
        emptyIconView.isHidden = !bookmarks.isEmpty
        previewGridView.isHidden = bookmarks.isEmpty
        
        for index in previewIconViews.indices {
            let iconView = previewIconViews[index]
            guard bookmarks.indices.contains(index) else {
                iconView.reset()
                iconView.isHidden = true
                continue
            }
            
            iconView.isHidden = false
            iconView.configure(bookmark: bookmarks[index])
        }
    }
    
    // MARK: - Layout
    
    private func updateFolderSize() {
        let iconSize = min(bounds.width, UX.maximumIconSize)
        if abs((folderWidthConstraint?.constant ?? 0) - iconSize) > 0.5 {
            folderWidthConstraint?.constant = iconSize
        }
        if abs((folderHeightConstraint?.constant ?? 0) - iconSize) > 0.5 {
            folderHeightConstraint?.constant = iconSize
        }
        let cornerRadius = iconSize / UX.maximumIconSize * UX.iconCornerRadius
        folderBackgroundView.layer.cornerRadius = cornerRadius
        layer.shadowPath = UIBezierPath(
            roundedRect: CGRect(x: (bounds.width - iconSize) / 2, y: 0, width: iconSize, height: iconSize),
            cornerRadius: cornerRadius
        ).cgPath
    }
}
