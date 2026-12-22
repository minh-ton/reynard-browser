//
//  TabOverviewItemView.swift
//  Reynard
//
//  Created by Minh Ton on 12/12/26.
//

import UIKit

final class TabOverviewItemView: UIView {
    private enum UX {
        static let titlePadding = UIEdgeInsets(top: 4, left: 0, bottom: 10, right: 0)
        static let shadowRadius: CGFloat = 8
        static let shadowOffset = CGSize(width: 0, height: 1)
        static let cornerButtonInset: CGFloat = 15
        static let closeButtonSideLength: CGFloat = 22
        static let closeButtonMinimumTouchLength: CGFloat = 60
        static let closeButtonSymbolPointSize: CGFloat = 12
        static let closeButtonBackgroundAlpha: CGFloat = 0.85
        static let controlsFadeStart: CGFloat = 0.8
        static let titleItemSpacing: CGFloat = 4
        static let faviconSideLength: CGFloat = 16
        static let faviconCornerRadius: CGFloat = 3
        static let placeholderIconSideLength: CGFloat = 40
        static let placeholderIconCornerRadius: CGFloat = 9
        static let placeholderItemSpacing: CGFloat = 10
        static let placeholderHorizontalInset: CGFloat = 16
        static let placeholderMaximumHeightRatio: CGFloat = 0.5
    }
    
    private static let titleFont: UIFont = {
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .caption1)
        return UIFont(
            descriptor: descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitBold))
            ?? descriptor, size: 0)
    }()
    
    static let titleHeight: CGFloat = {
        let label = UILabel()
        label.font = titleFont
        label.text = "M"
        return label.sizeThatFits(.zero).height
    }()
    
    private static let fallbackFaviconImage = UIImage(named: "reynard.globe")
    private static let homepageFaviconImage = UIImage(named: "reynard.app.grid.2x2")
    
    let closeButton = TabOverviewCardCloseTabButton(type: .custom)
    
    var transitionProgress: CGFloat = 0 {
        didSet {
            if transitionProgress != oldValue {
                setNeedsLayout()
            }
        }
    }
    
    var usesRowLayout = false {
        didSet {
            setNeedsLayout()
        }
    }
    
    var topBackdropHeight: CGFloat = 0 {
        didSet {
            setNeedsLayout()
        }
    }
    
    var windowSize: CGSize = .zero {
        didSet {
            setNeedsLayout()
        }
    }
    
    var showsCloseButton = true {
        didSet {
            setNeedsLayout()
        }
    }
    
    var cornerRadius: CGFloat = 0 {
        didSet {
            guard cornerRadius != oldValue else {
                return
            }
            
            snapshotClipperView.layer.cornerRadius = cornerRadius
            shadowView.layer.cornerRadius = cornerRadius
            updateShadowPath()
        }
    }
    
    var shadowOpacity: CGFloat {
        get {
            return CGFloat(shadowView.layer.shadowOpacity)
        }
        set {
            shadowView.layer.shadowOpacity = Float(newValue)
        }
    }
    
    var previewView: UIView {
        return snapshotClipperView
    }
    
    let snapshotView = UIImageView()
    let dimmingView = UIView()
    private(set) var borrowedContentView: UIView?
    private let shadowView = UIView()
    private let snapshotClipperView = UIView()
    private let snapshotImageContentView = UIImageView()
    private let placeholderView = UIView()
    private let placeholderContentView = UIView()
    private let placeholderIconView = UIImageView()
    private let placeholderHostLabel = UILabel()
    private var placeholderHostSize = CGSize.zero
    private let titleView = UIView()
    private let faviconImageView = UIImageView()
    private let titleLabel = UILabel()
    
    // MARK: - Lifecycle
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureHierarchy()
        configureAppearance()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        let progress = usesRowLayout ? 0 : min(max(transitionProgress, 0), 1)
        let titlePadding = UX.titlePadding
        
        let windowScale = windowSize.width > 0 ? bounds.width / windowSize.width : 1
        let titleSpace = progress * (Self.titleHeight + titlePadding.top + titlePadding.bottom)
        let aspectHeight =
        windowSize.height > 0
        ? bounds.width / (windowSize.width / windowSize.height) : bounds.height
        let availableContentHeight = roundToPixels(min(bounds.maxY - titleSpace, aspectHeight))
        let pageHeight = roundToPixels(aspectHeight - windowScale * topBackdropHeight)
        let contentHeight = min(availableContentHeight, pageHeight)
        let titleRaise = availableContentHeight - contentHeight
        
        titleView.frame = CGRect(
            x: titlePadding.left,
            y: bounds.maxY - titleRaise - Self.titleHeight + titlePadding.top - titlePadding.bottom,
            width: bounds.width - titlePadding.left - titlePadding.right,
            height: Self.titleHeight
        )
        titleView.alpha = pow(progress, 3)
        layoutTitle()
        
        let topInset = roundToPixels((1 - progress) * windowScale * topBackdropHeight)
        let clipperFrame = CGRect(
            x: 0, y: -topInset, width: bounds.width, height: topInset + contentHeight)
        snapshotClipperView.frame = clipperFrame
        shadowView.frame = clipperFrame
        updateShadowPath()
        
        let contentFrame = CGRect(
            x: 0, y: topInset, width: clipperFrame.width, height: contentHeight)
        snapshotView.frame = contentFrame
        placeholderView.frame = contentFrame
        layoutPlaceholder()
        borrowedContentView?.frame = contentFrame
        dimmingView.frame = snapshotClipperView.bounds
        layoutSnapshotImage(topBackdropHeight: roundToPixels(windowScale * topBackdropHeight))
        
        let controlsScale = TabOverviewMath.clampPercent(progress, UX.controlsFadeStart, 1)
        placeholderView.alpha = controlsScale
        closeButton.transform = CGAffineTransform(scaleX: controlsScale, y: controlsScale)
        closeButton.alpha = showsCloseButton ? progress : 0
        
        let isLeftToRight = effectiveUserInterfaceLayoutDirection == .leftToRight
        closeButton.center = CGPoint(
            x: isLeftToRight
            ? bounds.maxX - UX.cornerButtonInset : bounds.minX + UX.cornerButtonInset,
            y: bounds.minY + UX.cornerButtonInset
        )
    }
    
    // MARK: - Content
    
    func configure(with tab: Tab) {
        let isHomepage = tab.showsHomepage
        titleLabel.text = isHomepage
        ? NSLocalizedString("Homepage", comment: "") : URLUtils.titleDisplayString(for: tab.title, url: tab.url)
        faviconImageView.image =
        tab.favicon ?? (isHomepage ? Self.homepageFaviconImage : Self.fallbackFaviconImage)
        faviconImageView.tintColor = .secondaryLabel
        placeholderIconView.image = tab.favicon ?? Self.fallbackFaviconImage
        placeholderHostLabel.text = tab.isBlank ? nil : tab.displayedHost
        placeholderHostLabel.isHidden = placeholderHostLabel.text?.isEmpty ?? true
        placeholderHostSize =
        placeholderHostLabel.isHidden
        ? .zero
        : placeholderHostLabel.sizeThatFits(
            CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        updateSnapshot(with: tab.thumbnail)
        setNeedsLayout()
    }
    
    func updateSnapshot(with image: UIImage?) {
        guard snapshotImageContentView.image !== image else {
            return
        }
        
        snapshotImageContentView.image = image
        placeholderView.isHidden = image != nil
        setNeedsLayout()
    }
    
    func insertBorrowedContentView(_ view: UIView) {
        borrowedContentView = view
        snapshotClipperView.insertSubview(view, aboveSubview: snapshotView)
        snapshotClipperView.backgroundColor = .clear
        shadowView.isHidden = true
        setNeedsLayout()
    }
    
    func removeBorrowedContentView() {
        borrowedContentView?.removeFromSuperview()
        borrowedContentView = nil
        snapshotClipperView.backgroundColor = .systemBackground
        shadowView.isHidden = false
        setNeedsLayout()
    }
    
    func renderedCornerRadius(in view: UIView) -> CGFloat {
        guard snapshotClipperView.bounds.width > 0 else {
            return 0
        }
        
        let renderedWidth = snapshotClipperView.convert(snapshotClipperView.bounds, to: view).width
        return cornerRadius * renderedWidth / snapshotClipperView.bounds.width
    }
    
    // MARK: - Layout
    
    private func updateShadowPath() {
        shadowView.layer.shadowPath =
        UIBezierPath(roundedRect: shadowView.bounds, cornerRadius: cornerRadius).cgPath
    }
    
    private func layoutTitle() {
        let bounds = titleView.bounds
        let iconOffset = UX.faviconSideLength + UX.titleItemSpacing
        let titleSize = titleLabel.sizeThatFits(
            CGSize(width: bounds.width - iconOffset, height: bounds.height))
        let leadingInset = max((bounds.width - iconOffset - titleSize.width) / 2, 0)
        let isLeftToRight = effectiveUserInterfaceLayoutDirection == .leftToRight
        titleLabel.frame = CGRect(
            x: roundToPixels((isLeftToRight ? iconOffset : 0) + leadingInset),
            y: 0,
            width: min(titleSize.width, bounds.width - iconOffset),
            height: min(bounds.height, titleSize.height)
        )
        faviconImageView.frame = CGRect(
            x: roundToPixels(
                isLeftToRight ? leadingInset : titleLabel.frame.maxX + UX.titleItemSpacing),
            y: roundToPixels((bounds.height - UX.faviconSideLength) / 2),
            width: UX.faviconSideLength,
            height: UX.faviconSideLength
        )
    }
    
    private func layoutPlaceholder() {
        let bounds = placeholderView.bounds
        let hasBounds = bounds.width > 0 && bounds.height > 0
        guard !placeholderView.isHidden, hasBounds else {
            return
        }
        
        let iconSideLength = UX.placeholderIconSideLength
        var hostSize = placeholderHostSize
        let hostOffset =
        placeholderHostLabel.isHidden ? 0 : UX.placeholderItemSpacing + hostSize.height
        let contentHeight = iconSideLength + hostOffset
        let scale = min(bounds.height * UX.placeholderMaximumHeightRatio / contentHeight, 1)
        let maximumHostWidth = max(bounds.width - 2 * UX.placeholderHorizontalInset, 0) / scale
        hostSize.width = min(hostSize.width, maximumHostWidth)
        let contentWidth = max(iconSideLength, hostSize.width)
        
        placeholderContentView.bounds = CGRect(
            x: 0, y: 0, width: contentWidth, height: contentHeight)
        placeholderContentView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        placeholderContentView.transform = CGAffineTransform(scaleX: scale, y: scale)
        placeholderIconView.frame = CGRect(
            x: (contentWidth - iconSideLength) / 2,
            y: 0,
            width: iconSideLength,
            height: iconSideLength
        )
        placeholderHostLabel.frame = CGRect(
            x: (contentWidth - hostSize.width) / 2,
            y: iconSideLength + UX.placeholderItemSpacing,
            width: hostSize.width,
            height: hostSize.height
        )
    }
    
    private func layoutSnapshotImage(topBackdropHeight: CGFloat) {
        let bounds = snapshotView.bounds
        guard let image = snapshotImageContentView.image else {
            snapshotImageContentView.frame = bounds
            return
        }
        
        let canvasSize = image.size
        let hasCanvas = canvasSize.width > 0 && canvasSize.height > 0
        let hasBounds = bounds.width > 0 && bounds.height > 0
        guard hasCanvas, hasBounds else {
            snapshotImageContentView.frame = bounds
            return
        }
        
        let fittedHeight = bounds.width * canvasSize.height / canvasSize.width
        let offsetY = (bounds.height - fittedHeight) / 2
        let scale = max(bounds.width / canvasSize.width, bounds.height / canvasSize.height)
        let canvasTop =
        (bounds.height - canvasSize.height * scale) / 2 - offsetY * canvasSize.width
        / bounds.width * scale
        let width = canvasSize.width * scale
        snapshotImageContentView.frame = CGRect(
            x: (bounds.width - width) / 2,
            y: canvasTop - topBackdropHeight,
            width: width,
            height: canvasSize.height * scale
        )
    }
    
    private func roundToPixels(_ value: CGFloat) -> CGFloat {
        let scale = window?.screen.scale ?? UIScreen.main.scale
        return (value * scale).rounded() / scale
    }
    
    // MARK: - View Setup
    
    private func configureHierarchy() {
        addSubview(shadowView)
        addSubview(snapshotClipperView)
        snapshotClipperView.addSubview(snapshotView)
        snapshotView.addSubview(snapshotImageContentView)
        snapshotClipperView.addSubview(placeholderView)
        placeholderView.addSubview(placeholderContentView)
        placeholderContentView.addSubview(placeholderIconView)
        placeholderContentView.addSubview(placeholderHostLabel)
        snapshotClipperView.addSubview(dimmingView)
        addSubview(closeButton)
        addSubview(titleView)
        titleView.addSubview(faviconImageView)
        titleView.addSubview(titleLabel)
    }
    
    private func configureAppearance() {
        layer.anchorPoint = .zero
        
        shadowView.backgroundColor = .systemBackground
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowOffset = UX.shadowOffset
        shadowView.layer.shadowRadius = UX.shadowRadius
        shadowView.layer.cornerCurve = .continuous
        
        snapshotClipperView.clipsToBounds = true
        snapshotClipperView.backgroundColor = .systemBackground
        snapshotClipperView.layer.cornerCurve = .continuous
        
        placeholderIconView.contentMode = .scaleAspectFit
        placeholderIconView.tintColor = .tertiaryLabel
        placeholderIconView.layer.cornerRadius = UX.placeholderIconCornerRadius
        placeholderIconView.layer.cornerCurve = .continuous
        placeholderIconView.clipsToBounds = true
        placeholderHostLabel.font = .preferredFont(forTextStyle: .subheadline)
        placeholderHostLabel.textColor = .secondaryLabel
        placeholderHostLabel.lineBreakMode = .byTruncatingHead
        dimmingView.backgroundColor = .black
        dimmingView.alpha = 0
        dimmingView.isUserInteractionEnabled = false
        
        titleView.alpha = 0
        faviconImageView.contentMode = .scaleAspectFit
        faviconImageView.layer.cornerRadius = UX.faviconCornerRadius
        faviconImageView.clipsToBounds = true
        titleLabel.font = Self.titleFont
        titleLabel.textColor = .label
        
        closeButton.bounds = CGRect(
            x: 0, y: 0, width: UX.closeButtonSideLength, height: UX.closeButtonSideLength)
        closeButton.touchTargetScale = UX.closeButtonMinimumTouchLength / UX.closeButtonSideLength
        closeButton.layer.cornerRadius = UX.closeButtonSideLength / 2
        closeButton.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(
            UX.closeButtonBackgroundAlpha)
        closeButton.tintColor = .secondaryLabel
        closeButton.setImage(
            UIImage(
                systemName: "xmark",
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: UX.closeButtonSymbolPointSize, weight: .semibold)
            ),
            for: .normal
        )
        closeButton.alpha = 0
    }
}
