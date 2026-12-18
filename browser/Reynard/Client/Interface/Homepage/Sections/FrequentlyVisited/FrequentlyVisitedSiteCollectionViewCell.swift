//
//  FrequentlyVisitedSiteCollectionViewCell.swift
//  Reynard
//
//  Created by Minh Ton on 24/6/26.
//

import UIKit

final class FrequentlyVisitedSiteCollectionViewCell: UICollectionViewCell, HomepageBackdropCapturing {
    private enum UX {
        static let previewCornerRadius: CGFloat = 17
        static let previewImageViewPadding: CGFloat = 3
        static let previewAspectRatio: CGFloat = 9.0 / 16.0
        static let minimumPreviewImageSize: CGFloat = 40
        static let minimumPreviewImageAspectRatio: CGFloat = 0.3
        static let titleFontSize: CGFloat = 12
        static let titleHeight: CGFloat = 30
        static let iconSize: CGFloat = 44
        static let titleTopSpacing: CGFloat = 3
        static let titleBottomSpacing: CGFloat = 3
        static let titleHorizontalInset: CGFloat = 10
        static let blurEffect = UIBlurEffect(style: .systemChromeMaterial)
        static let previewBackgroundColor = UIColor { traitCollection in
            let isDark = traitCollection.userInterfaceStyle == .dark
            let color: UIColor = isDark ? .systemGray5 : .systemGray6
            return color.resolvedColor(with: traitCollection)
        }
        static let shadowOpacity: Float = 0.08
        static let shadowRadius: CGFloat = 5
        static let shadowOffsetWidth: CGFloat = 0
        static let shadowOffsetHeight: CGFloat = 2
    }
    
    static let reuseIdentifier = "FrequentlyVisitedSiteCollectionViewCell"
    
    private static let titleFont = UIFontMetrics(forTextStyle: .caption1).scaledFont(
        for: .systemFont(ofSize: UX.titleFontSize, weight: .regular)
    )
    
    private let blurView: UIVisualEffectView = {
        let view = UIVisualEffectView(effect: nil)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isUserInteractionEnabled = false
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.previewCornerRadius
        view.clipsToBounds = true
        return view
    }()
    
    private let previewView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.previewCornerRadius - UX.previewImageViewPadding
        view.clipsToBounds = true
        return view
    }()
    
    private let previewImageView: UIImageView = {
        let view = UIImageView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        return view
    }()
    
    private let iconView: FrequentlyVisitedIconView = {
        let view = FrequentlyVisitedIconView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    private let titleLabel: FrequentlyVisitedCardLabel = {
        let label = FrequentlyVisitedCardLabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = FrequentlyVisitedSiteCollectionViewCell.titleFont
        label.textColor = .label
        label.numberOfLines = 2
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    private var usesVibrantAppearance = false
    
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue,
                  #available(iOS 14.0, *),
                  blurView.effect == nil else {
                return
            }
            
            let backgroundConfiguration = UIBackgroundConfiguration.listGroupedCell().updated(for: configurationState)
            blurView.contentView.backgroundColor = backgroundConfiguration.backgroundColor
        }
    }
    
    // MARK: - Lifecycle
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureCard()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        updateShadowPath()
    }
    
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else {
            return
        }
        
        updateAppearance()
    }
    
    func setBackdropCaptureView(_ captureView: UIView, groupName: String) {
        blurView.setHomepageIconBackdropCaptureView(captureView, groupName: groupName)
    }
    
    func setUsesVibrantAppearance(_ usesVibrantAppearance: Bool) {
        guard usesVibrantAppearance != self.usesVibrantAppearance else {
            return
        }
        
        self.usesVibrantAppearance = usesVibrantAppearance
        updateBackground()
    }
    
    func configure(site: HistorySiteSnapshot, metadata: SiteMetadataSnapshot?) {
        titleLabel.text = site.title
        iconView.configure(url: site.url)
        
        if let image = metadata?.ogImage,
           Self.isDisplayablePreviewImage(image) {
            previewImageView.image = image
            previewImageView.isHidden = false
            iconView.isHidden = true
        } else {
            previewImageView.image = nil
            previewImageView.isHidden = true
            iconView.isHidden = false
        }
    }
    
    private static func isDisplayablePreviewImage(_ image: UIImage) -> Bool {
        let isTooSmall = image.size.width < UX.minimumPreviewImageSize && image.size.height < UX.minimumPreviewImageSize
        let aspectRatio = min(image.size.width, image.size.height) / max(image.size.width, image.size.height)
        let isTooNarrow = aspectRatio <= UX.minimumPreviewImageAspectRatio
        return !isTooSmall && !isTooNarrow
    }
    
    // MARK: - Configuration
    
    private func configureCard() {
        configureAppearance()
        configureHierarchy()
        configureConstraints()
    }
    
    private func configureAppearance() {
        backgroundColor = .clear
        clipsToBounds = false
        layer.shadowRadius = UX.shadowRadius
        layer.shadowOffset = CGSize(width: UX.shadowOffsetWidth, height: UX.shadowOffsetHeight)
        layer.cornerCurve = .continuous
        layer.cornerRadius = UX.previewCornerRadius
        updateBackground()
        updateAppearance()
    }
    
    private func configureHierarchy() {
        contentView.addSubview(blurView)
        contentView.addSubview(previewView)
        previewView.addSubview(previewImageView)
        previewView.addSubview(iconView)
        contentView.addSubview(titleLabel)
    }
    
    private func configureConstraints() {
        NSLayoutConstraint.activate([
            blurView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            blurView.topAnchor.constraint(equalTo: contentView.topAnchor),
            blurView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            
            previewView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: UX.previewImageViewPadding),
            previewView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -UX.previewImageViewPadding),
            previewView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: UX.previewImageViewPadding),
            previewView.heightAnchor.constraint(equalTo: previewView.widthAnchor, multiplier: UX.previewAspectRatio),
            
            previewImageView.leadingAnchor.constraint(equalTo: previewView.leadingAnchor),
            previewImageView.trailingAnchor.constraint(equalTo: previewView.trailingAnchor),
            previewImageView.topAnchor.constraint(equalTo: previewView.topAnchor),
            previewImageView.bottomAnchor.constraint(equalTo: previewView.bottomAnchor),
            
            iconView.centerXAnchor.constraint(equalTo: previewView.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: previewView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: UX.iconSize),
            iconView.heightAnchor.constraint(equalToConstant: UX.iconSize),
            
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: UX.titleHorizontalInset),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -UX.titleHorizontalInset),
            titleLabel.topAnchor.constraint(equalTo: previewView.bottomAnchor, constant: UX.titleTopSpacing),
            titleLabel.heightAnchor.constraint(equalToConstant: UX.titleHeight),
            titleLabel.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -UX.titleBottomSpacing),
        ])
    }
    
    // MARK: - Layout
    
    private func updateShadowPath() {
        layer.shadowPath = UIBezierPath(
            roundedRect: bounds,
            cornerRadius: UX.previewCornerRadius
        ).cgPath
    }
    
    // MARK: - Appearance
    
    private func updateBackground() {
        guard usesVibrantAppearance else {
            blurView.contentView.backgroundColor = .secondarySystemGroupedBackground
            blurView.effect = nil
            layer.shadowOpacity = UX.shadowOpacity
            return
        }
        
        blurView.contentView.backgroundColor = nil
        blurView.effect = UX.blurEffect
        layer.shadowOpacity = 0
    }
    
    private func updateAppearance() {
        backgroundColor = .clear
        previewView.backgroundColor = UX.previewBackgroundColor
        titleLabel.textColor = .label
        layer.shadowColor = UIColor.black.cgColor
    }
}

private final class FrequentlyVisitedCardLabel: UILabel {
    override func textRect(forBounds bounds: CGRect, limitedToNumberOfLines numberOfLines: Int) -> CGRect {
        var rect = super.textRect(forBounds: bounds, limitedToNumberOfLines: numberOfLines)
        rect.origin.y = bounds.origin.y
        return rect
    }
    
    override func drawText(in rect: CGRect) {
        super.drawText(in: textRect(forBounds: rect, limitedToNumberOfLines: numberOfLines))
    }
}
