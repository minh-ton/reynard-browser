//
//  RecentlyClosedTabCollectionViewCell.swift
//  Reynard
//
//  Created by Minh Ton on 25/6/26.
//

import UIKit

final class RecentlyClosedTabCollectionViewCell: UICollectionViewCell, HomepageBackdropCapturing {
    private enum UX {
        static let horizontalInset: CGFloat = 16
        static let titleFontSize: CGFloat = 15
        static let pillCornerRadius: CGFloat = 22
        static let blurEffect = UIBlurEffect(style: .systemChromeMaterial)
        static let shadowOpacity: Float = 0.08
        static let shadowRadius: CGFloat = 5
        static let shadowOffsetWidth: CGFloat = 0
        static let shadowOffsetHeight: CGFloat = 2
    }
    
    static let reuseIdentifier = "RecentlyClosedTabCollectionViewCell"
    
    private static let titleFont = UIFontMetrics(forTextStyle: .subheadline).scaledFont(
        for: .systemFont(ofSize: UX.titleFontSize, weight: .regular)
    )
    
    private let pillView: UIVisualEffectView = {
        let view = UIVisualEffectView(effect: nil)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isUserInteractionEnabled = false
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.pillCornerRadius
        view.clipsToBounds = true
        return view
    }()
    
    private let titleLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = RecentlyClosedTabCollectionViewCell.titleFont
        label.textColor = .label
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    private var usesVibrantAppearance = false
    
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue,
                  #available(iOS 14.0, *),
                  pillView.effect == nil else {
                return
            }
            
            let backgroundConfiguration = UIBackgroundConfiguration.listGroupedCell().updated(for: configurationState)
            pillView.contentView.backgroundColor = backgroundConfiguration.backgroundColor
        }
    }
    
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
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        updatePillShape()
        updatePillShadow()
    }
    
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else {
            return
        }
        
        updateAppearance()
    }
    
    func setBackdropCaptureView(_ captureView: UIView, groupName: String) {
        pillView.setHomepageBackdropCaptureView(captureView, groupName: groupName)
    }
    
    func setUsesVibrantAppearance(_ usesVibrantAppearance: Bool) {
        guard usesVibrantAppearance != self.usesVibrantAppearance else {
            return
        }
        
        self.usesVibrantAppearance = usesVibrantAppearance
        updateBackground()
    }
    
    func configure(tab: TabManagementStore.RecentlyClosedTabSnapshot) {
        let title = tab.title.trimmingCharacters(in: .whitespacesAndNewlines)
        titleLabel.text = title.isEmpty ? NSLocalizedString("Untitled", comment: "") : title
    }
    
    // MARK: - Configuration
    
    private func configureCell() {
        configureAppearance()
        configureHierarchy()
        configureConstraints()
    }
    
    private func configureAppearance() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        clipsToBounds = false
        contentView.clipsToBounds = false
        layer.cornerCurve = .continuous
        layer.cornerRadius = UX.pillCornerRadius
        layer.shadowRadius = UX.shadowRadius
        layer.shadowOffset = CGSize(width: UX.shadowOffsetWidth, height: UX.shadowOffsetHeight)
        updateBackground()
        updateAppearance()
    }
    
    private func configureHierarchy() {
        contentView.addSubview(pillView)
        pillView.contentView.addSubview(titleLabel)
    }
    
    private func configureConstraints() {
        NSLayoutConstraint.activate([
            pillView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            pillView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            pillView.topAnchor.constraint(equalTo: contentView.topAnchor),
            pillView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            
            titleLabel.leadingAnchor.constraint(equalTo: pillView.contentView.leadingAnchor, constant: UX.horizontalInset),
            titleLabel.trailingAnchor.constraint(equalTo: pillView.contentView.trailingAnchor, constant: -UX.horizontalInset),
            titleLabel.centerYAnchor.constraint(equalTo: pillView.contentView.centerYAnchor),
        ])
    }
    
    // MARK: - Layout
    
    private func updatePillShape() {
        let cornerRadius = pillView.bounds.height > 0 ? pillView.bounds.height / 2 : UX.pillCornerRadius
        pillView.layer.cornerRadius = cornerRadius
        layer.cornerRadius = cornerRadius
    }
    
    private func updatePillShadow() {
        let cornerRadius = bounds.height > 0 ? bounds.height / 2 : UX.pillCornerRadius
        layer.shadowPath = UIBezierPath(
            roundedRect: bounds,
            cornerRadius: cornerRadius
        ).cgPath
    }
    
    // MARK: - Appearance
    
    private func updateBackground() {
        guard usesVibrantAppearance else {
            pillView.contentView.backgroundColor = .secondarySystemGroupedBackground
            pillView.effect = nil
            layer.shadowOpacity = UX.shadowOpacity
            return
        }
        
        pillView.contentView.backgroundColor = nil
        pillView.effect = UX.blurEffect
        layer.shadowOpacity = 0
    }
    
    private func updateAppearance() {
        titleLabel.textColor = .label
        layer.shadowColor = UIColor.black.cgColor
    }
}
