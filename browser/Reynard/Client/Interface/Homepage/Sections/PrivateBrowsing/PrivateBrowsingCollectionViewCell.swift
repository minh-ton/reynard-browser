//
//  PrivateBrowsingCollectionViewCell.swift
//  Reynard
//
//  Created by Minh Ton on 23/6/26.
//

import UIKit

final class PrivateBrowsingCollectionViewCell: UICollectionViewCell, HomepageBackdropCapturing {
    private enum UX {
        static let horizontalInset: CGFloat = 2
        static let sectionBottomSpacing: CGFloat = 24
        static let cornerRadius: CGFloat = 17
        static let shadowOpacity: Float = 0.08
        static let shadowRadius: CGFloat = 5
        static let shadowOffsetWidth: CGFloat = 0
        static let shadowOffsetHeight: CGFloat = 2
        static let titleFontSize: CGFloat = 28
        static let messageFontSize: CGFloat = 17
        static let labelSpacing: CGFloat = 10
        static let maximumContentWidth: CGFloat = 580
        static let narrowContentTopInset: CGFloat = 24
        static let narrowContentHorizontalInset: CGFloat = 20
        static let narrowContentBottomInset: CGFloat = 24
        static let wideContentTopInset: CGFloat = 28
        static let wideContentHorizontalInset: CGFloat = 24
        static let wideContentBottomInset: CGFloat = 28
        static let expandedContentTopInset: CGFloat = 32
        static let expandedContentHorizontalInset: CGFloat = 28
        static let expandedContentBottomInset: CGFloat = 32
    }
    
    static let reuseIdentifier = "PrivateBrowsingCollectionViewCell"
    
    private let cardView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.cornerRadius
        view.insetsLayoutMarginsFromSafeArea = false
        view.clipsToBounds = true
        view.backgroundColor = .clear
        return view
    }()
    
    private let blurView: UIVisualEffectView = {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isUserInteractionEnabled = false
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.cornerRadius
        view.clipsToBounds = true
        return view
    }()
    
    private let textContainerView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    private let textStackView: UIStackView = {
        let stackView = UIStackView()
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.distribution = .fill
        stackView.spacing = UX.labelSpacing
        return stackView
    }()
    
    private let titleLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = UIFontMetrics(forTextStyle: .title1).scaledFont(
            for: .systemFont(ofSize: UX.titleFontSize, weight: .bold)
        )
        label.text = NSLocalizedString("Private Browsing", comment: "")
        label.textAlignment = .center
        label.textColor = .label
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    private let messageLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = UIFontMetrics(forTextStyle: .body).scaledFont(
            for: .systemFont(ofSize: UX.messageFontSize, weight: .regular)
        )
        label.text = NSLocalizedString("After you close a tab, Reynard won’t remember any of your browsing history or cookies. However, downloads and new bookmarks will be saved.", comment: "")
        label.textAlignment = .center
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    // MARK: - Lifecycle
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureView()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        contentView.layoutIfNeeded()
        layer.shadowPath = UIBezierPath(roundedRect: cardView.frame, cornerRadius: UX.cornerRadius).cgPath
    }
    
    func setBackdropCaptureView(_ captureView: UIView, groupName: String) {
        blurView.setHomepageBackdropCaptureView(captureView, groupName: groupName)
    }
    
    func setUsesVibrantAppearance(_ usesVibrantAppearance: Bool) {
        layer.shadowOpacity = usesVibrantAppearance ? 0 : UX.shadowOpacity
    }
    
    func configure(contentMode: HomepageContentMode) {
        cardView.directionalLayoutMargins = contentInsets(for: contentMode)
    }
    
    // MARK: - Configuration
    
    private func configureView() {
        configureAppearance()
        configureHierarchy()
        configureConstraints()
    }
    
    private func configureAppearance() {
        contentView.backgroundColor = .clear
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = UX.shadowRadius
        layer.shadowOffset = CGSize(width: UX.shadowOffsetWidth, height: UX.shadowOffsetHeight)
    }
    
    private func configureHierarchy() {
        contentView.addSubview(cardView)
        cardView.addSubview(blurView)
        cardView.addSubview(textContainerView)
        textContainerView.addSubview(textStackView)
        textStackView.addArrangedSubview(titleLabel)
        textStackView.addArrangedSubview(messageLabel)
    }
    
    private func configureConstraints() {
        let preferredContentWidthConstraint = textContainerView.widthAnchor.constraint(
            equalTo: cardView.layoutMarginsGuide.widthAnchor
        )
        preferredContentWidthConstraint.priority = .defaultHigh
        
        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: UX.horizontalInset),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -UX.horizontalInset),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -UX.sectionBottomSpacing),
            
            blurView.topAnchor.constraint(equalTo: cardView.topAnchor),
            blurView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            blurView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
            
            textContainerView.topAnchor.constraint(equalTo: cardView.layoutMarginsGuide.topAnchor),
            textContainerView.bottomAnchor.constraint(equalTo: cardView.layoutMarginsGuide.bottomAnchor),
            textContainerView.centerXAnchor.constraint(equalTo: cardView.centerXAnchor),
            textContainerView.leadingAnchor.constraint(greaterThanOrEqualTo: cardView.layoutMarginsGuide.leadingAnchor),
            textContainerView.trailingAnchor.constraint(lessThanOrEqualTo: cardView.layoutMarginsGuide.trailingAnchor),
            textContainerView.widthAnchor.constraint(lessThanOrEqualToConstant: UX.maximumContentWidth),
            preferredContentWidthConstraint,
            
            textStackView.topAnchor.constraint(equalTo: textContainerView.topAnchor),
            textStackView.leadingAnchor.constraint(equalTo: textContainerView.leadingAnchor),
            textStackView.trailingAnchor.constraint(equalTo: textContainerView.trailingAnchor),
            textStackView.bottomAnchor.constraint(equalTo: textContainerView.bottomAnchor),
        ])
    }
    
    // MARK: - Layout
    
    private func contentInsets(for contentMode: HomepageContentMode) -> NSDirectionalEdgeInsets {
        switch contentMode {
        case .embeddedNarrow, .detachedNarrow:
            return NSDirectionalEdgeInsets(
                top: UX.narrowContentTopInset,
                leading: UX.narrowContentHorizontalInset,
                bottom: UX.narrowContentBottomInset,
                trailing: UX.narrowContentHorizontalInset
            )
        case .embeddedWide, .detachedWide:
            return NSDirectionalEdgeInsets(
                top: UX.wideContentTopInset,
                leading: UX.wideContentHorizontalInset,
                bottom: UX.wideContentBottomInset,
                trailing: UX.wideContentHorizontalInset
            )
        case .embeddedExpanded:
            return NSDirectionalEdgeInsets(
                top: UX.expandedContentTopInset,
                leading: UX.expandedContentHorizontalInset,
                bottom: UX.expandedContentBottomInset,
                trailing: UX.expandedContentHorizontalInset
            )
        }
    }
}
