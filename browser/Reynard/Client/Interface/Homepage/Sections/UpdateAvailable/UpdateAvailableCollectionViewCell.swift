//
//  UpdateAvailableCollectionViewCell.swift
//  Reynard
//
//  Created by Minh Ton on 28/6/26.
//

import UIKit

final class UpdateAvailableCollectionViewCell: UICollectionViewCell, HomepageBackdropCapturing {
    private enum UX {
        static let horizontalInset: CGFloat = 2
        static let sectionBottomSpacing: CGFloat = 24
        static let cornerRadius: CGFloat = 17
        static let shadowOpacity: Float = 0.08
        static let shadowRadius: CGFloat = 5
        static let shadowOffsetWidth: CGFloat = 0
        static let shadowOffsetHeight: CGFloat = 2
        static let labelSpacing: CGFloat = 8
        static let buttonStackTopSpacing: CGFloat = 14
        static let buttonSpacing: CGFloat = 22
        static let buttonImageSpacing: CGFloat = 6
        static let actionIconSize: CGFloat = 15
        static let titleFontSize: CGFloat = 22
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
    
    static let reuseIdentifier = "UpdateAvailableCollectionViewCell"
    
    weak var delegate: HomepageSectionDelegate?
    
    private var homepageContentMode: HomepageContentMode = .embeddedNarrow
    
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
        label.font = UIFontMetrics(forTextStyle: .title2).scaledFont(
            for: .systemFont(ofSize: UX.titleFontSize, weight: .bold)
        )
        label.textAlignment = .left
        label.textColor = .label
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    private let messageLabel: UILabel = {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .body)
        label.textAlignment = .left
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    private let buttonStackView: UIStackView = {
        let stackView = UIStackView()
        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.distribution = .fill
        stackView.spacing = UX.buttonSpacing
        return stackView
    }()
    
    private let buttonTrailingSpacerView: UIView = {
        let view = UIView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }()
    
    private lazy var settingsButton: UIButton = {
        return makeActionButton(
            title: NSLocalizedString("Open Settings", comment: ""),
            imageName: "reynard.gearshape",
            action: #selector(openSettings)
        )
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
    
    override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        updateActionButtonLayout(cardWidth: layoutAttributes.size.width - (UX.horizontalInset * 2))
        return super.preferredLayoutAttributesFitting(layoutAttributes)
    }
    
    func setBackdropCaptureView(_ captureView: UIView, groupName: String) {
        blurView.setHomepageBackdropCaptureView(captureView, groupName: groupName)
    }
    
    func setUsesVibrantAppearance(_ usesVibrantAppearance: Bool) {
        layer.shadowOpacity = usesVibrantAppearance ? 0 : UX.shadowOpacity
    }
    
    func configure(contentMode: HomepageContentMode) {
        homepageContentMode = contentMode
        updateContentInsets()
        updateContent()
    }
    
    static var isAvailable: Bool {
        return Prefs.HomepageSettings.showsNewUpdates && BrowserUpdates.shared.hasUpdate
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
        cardView.addSubview(textStackView)
        
        textStackView.addArrangedSubview(titleLabel)
        textStackView.addArrangedSubview(messageLabel)
        textStackView.addArrangedSubview(buttonStackView)
        textStackView.setCustomSpacing(UX.buttonStackTopSpacing, after: messageLabel)
        
        buttonStackView.addArrangedSubview(settingsButton)
        buttonStackView.addArrangedSubview(buttonTrailingSpacerView)
    }
    
    private func configureConstraints() {
        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: UX.horizontalInset),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -UX.horizontalInset),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -UX.sectionBottomSpacing),
            
            blurView.topAnchor.constraint(equalTo: cardView.topAnchor),
            blurView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            blurView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
            
            textStackView.topAnchor.constraint(equalTo: cardView.layoutMarginsGuide.topAnchor),
            textStackView.leadingAnchor.constraint(equalTo: cardView.layoutMarginsGuide.leadingAnchor),
            textStackView.trailingAnchor.constraint(equalTo: cardView.layoutMarginsGuide.trailingAnchor),
            textStackView.bottomAnchor.constraint(equalTo: cardView.layoutMarginsGuide.bottomAnchor),
        ])
    }
    
    private func makeActionButton(title: String, imageName: String, action: Selector) -> UIButton {
        let configuration = UIImage.SymbolConfiguration(pointSize: UX.actionIconSize, weight: .regular)
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setImage(UIImage(named: imageName, in: .main, with: configuration), for: .normal)
        button.tintColor = .label
        button.titleLabel?.font = .preferredFont(forTextStyle: .body)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.contentHorizontalAlignment = .leading
        button.semanticContentAttribute = .forceLeftToRight
        button.titleEdgeInsets = UIEdgeInsets(top: 0, left: UX.buttonImageSpacing, bottom: 0, right: -UX.buttonImageSpacing)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }
    
    // MARK: - Content
    
    private func updateContent() {
        let isUnsupported = BrowserUpdates.shared.isUnsupported
        buttonStackView.isHidden = isUnsupported
        
        if isUnsupported {
            titleLabel.text = NSLocalizedString("No Longer Supported", comment: "")
            messageLabel.text = NSLocalizedString("This version of Reynard Browser is no longer supported and will not receive further updates.", comment: "")
        } else {
            titleLabel.text = NSLocalizedString("Update Available", comment: "")
            messageLabel.text = NSLocalizedString("A new version of Reynard Browser is available. Open Settings to update.", comment: "")
        }
    }
    
    // MARK: - Actions
    
    @objc private func openSettings() {
        delegate?.homepageDidSelectSettings()
    }
    
    // MARK: - Layout
    
    private func updateContentInsets() {
        cardView.directionalLayoutMargins = contentInsets
    }
    
    private func updateActionButtonLayout(cardWidth: CGFloat) {
        let availableButtonWidth = cardWidth - cardView.directionalLayoutMargins.leading - cardView.directionalLayoutMargins.trailing
        guard availableButtonWidth > 0 else {
            return
        }
        
        let requiredHorizontalButtonWidth = settingsButton.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        
        let usesVerticalButtons = requiredHorizontalButtonWidth > availableButtonWidth
        buttonStackView.axis = usesVerticalButtons ? .vertical : .horizontal
        buttonStackView.alignment = usesVerticalButtons ? .fill : .center
        buttonStackView.spacing = usesVerticalButtons ? UX.labelSpacing : UX.buttonSpacing
        buttonTrailingSpacerView.isHidden = usesVerticalButtons
    }
    
    private var contentInsets: NSDirectionalEdgeInsets {
        switch homepageContentMode {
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
