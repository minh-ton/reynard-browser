//
//  DonationRecommendationCollectionViewCell.swift
//  Reynard
//
//  Created by Minh Ton on 24/6/26.
//

import UIKit

final class DonationRecommendationCollectionViewCell: UICollectionViewCell, HomepageBackdropCapturing {
    private enum UX {
        static let horizontalInset: CGFloat = 2
        static let sectionBottomSpacing: CGFloat = 24
        static let cornerRadius: CGFloat = 17
        static let shadowOpacity: Float = 0.08
        static let shadowRadius: CGFloat = 5
        static let shadowOffsetWidth: CGFloat = 0
        static let shadowOffsetHeight: CGFloat = 2
        static let borderWidth: CGFloat = 2
        static let labelSpacing: CGFloat = 8
        static let buttonStackTopSpacing: CGFloat = 14
        static let buttonSpacing: CGFloat = 22
        static let buttonImageSpacing: CGFloat = 6
        static let actionIconSize: CGFloat = 15
        static let titleFontSize: CGFloat = 22
        static let coffeeImageWidth: CGFloat = 55.9
        static let coffeeImageHeight: CGFloat = 80.6
        static let coffeeImageTopOffset: CGFloat = -30
        static let coffeeImageTrailingOffset: CGFloat = 2
        static let coffeeImageRotation: CGFloat = .pi / 9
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
    
    private enum DonationRecommendationLink {
        static let buyMeACoffee = URL(string: "https://buymeacoffee.com/hnimnot")!
    }
    
    static let reuseIdentifier = "DonationRecommendationCollectionViewCell"
    
    weak var delegate: HomepageSectionDelegate?
    
    private var homepageContentMode: HomepageContentMode = .embeddedNarrow
    
    private let cardView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.cornerRadius
        view.layer.borderColor = UIColor.systemYellow.cgColor
        view.layer.borderWidth = UX.borderWidth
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
    
    private let tintView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = UIColor.systemYellow.withAlphaComponent(0.08)
        view.isUserInteractionEnabled = false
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
        label.text = "Support The Project"
        label.textAlignment = .left
        label.textColor = .label
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    private let messageLabel: UILabel = {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .body)
        label.text = "Hi, I'm Minh, the developer of Reynard. If you find the project useful, sponsoring me helps keep it alive and maintained. Thanks for the support!"
        label.textAlignment = .left
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    private lazy var donateButton: UIButton = {
        return makeActionButton(
            title: "Buy Me a Coffee",
            imageName: "reynard.arrow.up.right",
            action: #selector(openDonationLink)
        )
    }()
    
    private lazy var notNowButton: UIButton = {
        return makeActionButton(
            title: "Not Now",
            imageName: "reynard.clock",
            action: #selector(postponeDonationRecommendation)
        )
    }()
    
    private let buttonTrailingSpacerView: UIView = {
        let view = UIView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }()
    
    private let buttonStackView: UIStackView = {
        let stackView = UIStackView()
        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.distribution = .fill
        stackView.spacing = UX.buttonSpacing
        return stackView
    }()
    
    private let coffeeImageView: UIImageView = {
        let imageView = UIImageView(image: UIImage(named: "bmc"))
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = false
        imageView.transform = CGAffineTransform(rotationAngle: UX.coffeeImageRotation)
        return imageView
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
    }
    
    static func isRecommendationShown(isPrivateBrowsing: Bool, contentMode: HomepageContentMode) -> Bool {
        if isPrivateBrowsing || contentMode.isDetached {
            return false
        }
        
        if PerformanceRecommendationCollectionViewCell.isRecommendationShown(
            isPrivateBrowsing: isPrivateBrowsing,
            contentMode: contentMode
        ) {
            return false
        }
        
        if UpdateAvailableCollectionViewCell.isRecommendationShown(
            isPrivateBrowsing: isPrivateBrowsing,
            contentMode: contentMode
        ) {
            return false
        }
        
        return Date() >= Prefs.HomepageSettings.donationRecommendationShowTime
    }
    
    // MARK: - Configuration
    
    private func configureView() {
        configureAppearance()
        configureHierarchy()
        configureConstraints()
    }
    
    private func configureAppearance() {
        contentView.backgroundColor = .clear
        clipsToBounds = false
        contentView.clipsToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = UX.shadowRadius
        layer.shadowOffset = CGSize(width: UX.shadowOffsetWidth, height: UX.shadowOffsetHeight)
    }
    
    private func configureHierarchy() {
        contentView.addSubview(cardView)
        contentView.addSubview(coffeeImageView)
        
        cardView.addSubview(blurView)
        cardView.addSubview(tintView)
        cardView.addSubview(textStackView)
        
        textStackView.addArrangedSubview(titleLabel)
        textStackView.addArrangedSubview(messageLabel)
        textStackView.addArrangedSubview(buttonStackView)
        textStackView.setCustomSpacing(UX.buttonStackTopSpacing, after: messageLabel)
        
        buttonStackView.addArrangedSubview(donateButton)
        buttonStackView.addArrangedSubview(notNowButton)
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
            
            tintView.topAnchor.constraint(equalTo: cardView.topAnchor),
            tintView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            tintView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            tintView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
            
            textStackView.topAnchor.constraint(equalTo: cardView.layoutMarginsGuide.topAnchor),
            textStackView.leadingAnchor.constraint(equalTo: cardView.layoutMarginsGuide.leadingAnchor),
            textStackView.trailingAnchor.constraint(equalTo: cardView.layoutMarginsGuide.trailingAnchor),
            textStackView.bottomAnchor.constraint(equalTo: cardView.layoutMarginsGuide.bottomAnchor),
            
            coffeeImageView.widthAnchor.constraint(equalToConstant: UX.coffeeImageWidth),
            coffeeImageView.heightAnchor.constraint(equalToConstant: UX.coffeeImageHeight),
            coffeeImageView.topAnchor.constraint(equalTo: cardView.topAnchor, constant: UX.coffeeImageTopOffset),
            coffeeImageView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: UX.coffeeImageTrailingOffset),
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
    
    
    // MARK: - Actions
    
    @objc private func openDonationLink() {
        delegate?.homepageDidRequestOpenURL(DonationRecommendationLink.buyMeACoffee, disposition: .currentTab)
    }
    
    @objc private func postponeDonationRecommendation() {
        let multiplier = max(Prefs.HomepageSettings.donationRecommendationMultiplier, 1)
        Prefs.HomepageSettings.donationRecommendationShowTime = nextDonationRecommendationShowTime(months: multiplier)
        Prefs.HomepageSettings.donationRecommendationMultiplier = multiplier * 2
        NotificationCenter.default.post(name: .homepageSettingsDidChange, object: nil)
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
        
        let requiredHorizontalButtonWidth = donateButton.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        + notNowButton.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        + UX.buttonSpacing
        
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
    
    // MARK: - Helpers
    
    private func nextDonationRecommendationShowTime(months: Int) -> Date {
        return Calendar.current.date(byAdding: .month, value: months, to: Date()) ?? Date().addingTimeInterval(TimeInterval(months * 30 * 86_400))
    }
}
