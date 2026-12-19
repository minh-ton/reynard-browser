//
//  TabBarItemView.swift
//  Reynard
//
//  Created by Minh Ton on 5/3/26.
//

import UIKit

final class TabBarItemView: UIView {
    private enum UX {
        static let tabTitleFontSize: CGFloat = 12
        static let tabTitleSpacing: CGFloat = 6
        static let tabFaviconSideLength: CGFloat = 16
        static let tabFaviconCornerRadius: CGFloat = 3
        static let tabCloseButtonSideLength: CGFloat = 22
        static let tabCloseButtonTrailingInset: CGFloat = 6
        static let tabCloseButtonSymbolPointSize: CGFloat = 14
        static let tabCloseButtonPointerHighlightDiameter: CGFloat = 26
        static let tabContentLeadingInset: CGFloat = 10
        static let tabContentTrailingInset: CGFloat = 34
        static let contentCornerRadius: CGFloat = 16
        static let contentInsets = UIEdgeInsets(top: 2, left: 4, bottom: 2, right: 4)
        static let borderWidth: CGFloat = 0.5
        static let separatorHeight: CGFloat = 20
        static let closeButtonAlphaAnimationDuration: TimeInterval = 0.2
        static let hoverAnimationDuration: TimeInterval = 0.2
        static let hoverHighlightAlpha: CGFloat = 0.1
        static let selectedBackgroundAlpha: CGFloat = 0.8
        static let borderAlpha: CGFloat = 0.2
        static let separatorPixelWidth: CGFloat = 2
        static let titleOverflowTolerance: CGFloat = 1
    }
    
    enum Edge {
        case none
        case leading
        case trailing
    }
    
    static var contentCornerRadius: CGFloat {
        return UX.contentCornerRadius
    }
    
    static var contentInsets: UIEdgeInsets {
        return UX.contentInsets
    }
    
    private static let fallbackFavicon = UIImage(named: "reynard.globe")
    private static let homepageFavicon = UIImage(named: "reynard.app.grid.2x2")
    private static let nonAlphanumericCharacters = CharacterSet.alphanumerics.inverted
    private static let selectedTabBackgroundColor = UIColor { traitCollection in
        let backgroundColor: UIColor = traitCollection.userInterfaceStyle == .dark
        ? .tertiarySystemBackground.withAlphaComponent(UX.selectedBackgroundAlpha)
        : .systemBackground.withAlphaComponent(UX.selectedBackgroundAlpha)
        return backgroundColor.resolvedColor(with: traitCollection)
    }
    
    weak var tabBar: TabBar?
    var closeHandler: (() -> Void)?
    
    private(set) var isActive = false
    private var showsSelectedBackground = true
    private var visibleEdge = Edge.none
    private var titleLayoutWidth: CGFloat = 0
    private var titleText: String?
    private var titleTruncationWidth: CGFloat?
    
    private let tabContentView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    private let highlightView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = UIColor.black.withAlphaComponent(UX.hoverHighlightAlpha)
        view.alpha = 0
        view.isUserInteractionEnabled = false
        return view
    }()
    
    private let separatorView: UIView = {
        let view = UIView()
        view.backgroundColor = .separator
        view.isHidden = true
        return view
    }()
    
    private let faviconView: UIImageView = {
        let imageView = UIImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFit
        imageView.tintColor = .secondaryLabel
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = UX.tabFaviconCornerRadius
        return imageView
    }()
    
    private let titleLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = UIFont.boldSystemFont(ofSize: UX.tabTitleFontSize)
        label.textColor = .secondaryLabel
        label.numberOfLines = 1
        label.textAlignment = .center
        return label
    }()
    
    private let closeButton: UIButton = {
        let button = UIButton(type: .system)
        if #available(iOS 13.4, *) {
            button.isPointerInteractionEnabled = true
            button.pointerStyleProvider = { button, _, _ in
                let diameter = UX.tabCloseButtonPointerHighlightDiameter
                let frame = CGRect(
                    x: button.center.x - diameter / 2,
                    y: button.center.y - diameter / 2,
                    width: diameter,
                    height: diameter
                )
                return UIPointerStyle(
                    effect: .highlight(UITargetedPreview(view: button)),
                    shape: .roundedRect(frame, radius: diameter / 2)
                )
            }
        }
        
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setImage(UIImage(named: "reynard.xmark.circle.fill"), for: .normal)
        button.setPreferredSymbolConfiguration(
            UIImage.SymbolConfiguration(pointSize: UX.tabCloseButtonSymbolPointSize, weight: .regular),
            forImageIn: .normal
        )
        button.tintColor = .secondaryLabel
        button.alpha = 0
        return button
    }()
    
    private let titleStack: UIStackView = {
        let stackView = UIStackView()
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.distribution = .fill
        stackView.spacing = UX.tabTitleSpacing
        return stackView
    }()
    
    private lazy var hoverRecognizer = UIHoverGestureRecognizer(target: self, action: #selector(handleHover))
    private let titleLayoutGuide = UILayoutGuide()
    private var titleLeadingConstraint: NSLayoutConstraint!
    private var titleTrailingConstraint: NSLayoutConstraint!
    private var titleWidthConstraint: NSLayoutConstraint!
    private var titleStackTrailingConstraint: NSLayoutConstraint!
    
    // MARK: - Lifecycle
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureAppearance()
        configureHierarchy()
        configureContentPriorities()
        configureActions()
        configureConstraints()
        updateBorderColor()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var frame: CGRect {
        get {
            return super.frame
        }
        set {
            let previousSize = bounds.size
            super.frame = newValue
            if bounds.size != previousSize {
                layoutIfNeeded()
            }
        }
    }
    
    override func layoutSubviews() {
        updateTitleTruncation()
        super.layoutSubviews()
        layOutSeparator()
        updateCloseButtonAlpha()
    }
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hitView = super.hitTest(point, with: event)
        return hitView === self ? nil : hitView
    }
    
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else {
            return
        }
        
        updateBorderColor()
    }
    
    // MARK: - Configuration
    
    static func title(for tab: Tab) -> String {
        return tab.showsHomepage
            ? NSLocalizedString("Homepage", comment: "") : URLUtils.titleDisplayString(for: tab.title, url: tab.url)
    }
    
    func configure(tab: Tab?) {
        let isHomepage = tab?.showsHomepage ?? false
        titleText = tab.map { Self.title(for: $0) }
        titleTruncationWidth = nil
        faviconView.image = tab?.favicon ?? (isHomepage ? Self.homepageFavicon : Self.fallbackFavicon)
        setNeedsLayout()
    }
    
    func setActive(_ isActive: Bool) {
        guard self.isActive != isActive else {
            return
        }
        
        self.isActive = isActive
        UIView.performWithoutAnimation {
            updateSelectedBackground()
            titleLabel.textColor = isActive ? .label : .secondaryLabel
            faviconView.tintColor = isActive ? .label : .secondaryLabel
            updateHighlightAlpha()
            updateTitleTrailingInset()
        }
        
        updateCloseButtonAlpha()
    }
    
    func setShowsSelectedBackground(_ showsSelectedBackground: Bool) {
        guard self.showsSelectedBackground != showsSelectedBackground else {
            return
        }
        
        self.showsSelectedBackground = showsSelectedBackground
        UIView.performWithoutAnimation {
            updateSelectedBackground()
        }
    }
    
    func setPlaceholder(_ isPlaceholder: Bool) {
        hoverRecognizer.isEnabled = !isPlaceholder
    }
    
    func setHidesTitleText(_ hidesTitleText: Bool) {
        titleLabel.isHidden = hidesTitleText
        faviconView.isHidden = hidesTitleText
    }
    
    func setVisibleEdge(_ visibleEdge: Edge) {
        guard self.visibleEdge != visibleEdge else {
            return
        }
        
        self.visibleEdge = visibleEdge
        layOutSeparator()
    }
    
    func setTitleLayout(anchorEdge: Edge, width: CGFloat, offset: CGFloat) {
        titleLayoutWidth = width
        let horizontalInsets = UX.contentInsets.left + UX.contentInsets.right
        titleWidthConstraint.constant = width - horizontalInsets
        titleLeadingConstraint.constant = anchorEdge == .leading ? offset : 0
        titleTrailingConstraint.constant = anchorEdge == .trailing ? -offset : 0
        NSLayoutConstraint.deactivate([titleLeadingConstraint, titleTrailingConstraint, titleWidthConstraint])
        titleLeadingConstraint.isActive = anchorEdge != .trailing
        titleTrailingConstraint.isActive = anchorEdge != .leading
        titleWidthConstraint.isActive = anchorEdge != .none
        setNeedsLayout()
    }
    
    // MARK: - Layout
    
    private func layOutSeparator() {
        guard visibleEdge != .none else {
            separatorView.isHidden = true
            return
        }
        
        let width = UX.separatorPixelWidth / max(traitCollection.displayScale, 1)
        let frame = CGRect(
            x: visibleEdge == .leading ? 0 : bounds.maxX - width,
            y: bounds.midY - UX.separatorHeight / 2,
            width: width,
            height: UX.separatorHeight
        )
        let currentMinX = separatorView.frame.minX
        let isMovingTrailingEdge = currentMinX != 0 && frame.minX != 0 && currentMinX != frame.minX
        let isDraggingItem = tabBar?.isDraggingItem ?? false
        let animatesMove = isMovingTrailingEdge && !isDraggingItem && !separatorView.isHidden
        let applyFrame = {
            self.separatorView.isHidden = false
            self.separatorView.frame = frame
        }
        
        if animatesMove {
            applyFrame()
        } else {
            UIView.performWithoutAnimation(applyFrame)
        }
    }
    
    private func updateCloseButtonAlpha() {
        let titleFrame = titleStack.convert(titleStack.bounds, to: self)
        let isTitleInsideTab = titleFrame.minX + UX.titleOverflowTolerance - bounds.width <= 0
        let targetAlpha: CGFloat = showsCloseButton && isTitleInsideTab ? 1 : 0
        guard closeButton.alpha != targetAlpha else {
            return
        }
        
        UIView.animate(withDuration: UX.closeButtonAlphaAnimationDuration) {
            self.closeButton.alpha = targetAlpha
        }
    }
    
    private func updateTitleTrailingInset() {
        let inset = showsCloseButton ? UX.tabContentTrailingInset : UX.tabContentLeadingInset
        titleStackTrailingConstraint.constant = -inset
    }
    
    private func updateSelectedBackground() {
        let showsBackground = isActive && showsSelectedBackground
        tabContentView.backgroundColor = showsBackground ? Self.selectedTabBackgroundColor : .clear
        tabContentView.layer.borderWidth = showsBackground ? UX.borderWidth : 0
    }
    
    // MARK: - Title Truncation
    
    private var availableTitleWidth: CGFloat {
        let contentWidth = titleWidthConstraint.isActive
        ? titleWidthConstraint.constant
        : bounds.width - UX.contentInsets.left - UX.contentInsets.right
        let faviconWidth = UX.tabFaviconSideLength + UX.tabTitleSpacing
        return contentWidth - UX.tabContentLeadingInset + titleStackTrailingConstraint.constant - faviconWidth
    }
    
    private func updateTitleTruncation() {
        let availableWidth = availableTitleWidth
        guard availableWidth != titleTruncationWidth else {
            return
        }
        
        titleTruncationWidth = availableWidth
        titleLabel.text = titleText.map { truncatedTitle(of: $0, desiredWidth: availableWidth) }
    }
    
    private func truncatedTitle(of titleText: String, desiredWidth: CGFloat) -> String {
        guard width(of: titleText) > desiredWidth,
              let sharedPrefixLength = tabBar?.sharedPrefixLength(withTitle: titleText),
              sharedPrefixLength != 0 else {
            return titleText
        }
        
        let text = NSMutableString(string: titleText)
        var deletedLength = 0
        repeat {
            let length = Self.deleteFirstWord(in: text, before: sharedPrefixLength - deletedLength, allowedCharacters: nil)
            guard length != 0 else {
                break
            }
            
            deletedLength += length
        } while width(of: text as String) > desiredWidth && sharedPrefixLength > deletedLength
        
        if deletedLength != 0 {
            while Self.deleteFirstWord(in: text, before: text.length, allowedCharacters: Self.nonAlphanumericCharacters) != 0 {}
        }
        
        return text as String
    }
    
    private func width(of text: String) -> CGFloat {
        return ceil((text as NSString).size(withAttributes: [.font: titleLabel.font as Any]).width)
    }
    
    private static func deleteFirstWord(in text: NSMutableString, before limit: Int, allowedCharacters: CharacterSet?) -> Int {
        let whitespaces = CharacterSet.whitespaces as NSCharacterSet
        var index = 0
        while index < limit {
            let character = text.character(at: index)
            if whitespaces.characterIsMember(character) {
                break
            }
            
            if let allowedCharacters, !(allowedCharacters as NSCharacterSet).characterIsMember(character) {
                break
            }
            
            index += 1
        }
        
        guard index != text.length, whitespaces.characterIsMember(text.character(at: index)) else {
            return 0
        }
        
        text.deleteCharacters(in: NSRange(location: 0, length: index + 1))
        return index + 1
    }
    
    // MARK: - Hover
    
    private var showsCloseButton: Bool {
        return isHovering || isActive
    }
    
    private var isHovering: Bool {
        let isTracking = hoverRecognizer.state == .began || hoverRecognizer.state == .changed
        return isTracking && bounds.width >= titleLayoutWidth
    }
    
    @objc private func handleHover() {
        UIView.animate(withDuration: UX.hoverAnimationDuration, delay: 0, options: .allowUserInteraction) {
            self.updateHighlightAlpha()
            self.updateTitleTrailingInset()
            self.layoutIfNeeded()
            self.updateCloseButtonAlpha()
        }
    }
    
    private func updateHighlightAlpha() {
        highlightView.alpha = !isActive && isHovering ? 1 : 0
    }
    
    // MARK: - View Setup
    
    private func configureAppearance() {
        backgroundColor = .clear
        tabContentView.layer.cornerRadius = UX.contentCornerRadius
        tabContentView.layer.cornerCurve = .continuous
        tabContentView.layer.masksToBounds = true
        tabContentView.layer.borderWidth = 0
    }
    
    private func configureHierarchy() {
        addSubview(tabContentView)
        addSubview(separatorView)
        tabContentView.addSubview(highlightView)
        tabContentView.addLayoutGuide(titleLayoutGuide)
        tabContentView.addSubview(titleStack)
        titleStack.addArrangedSubview(faviconView)
        titleStack.addArrangedSubview(titleLabel)
        tabContentView.addSubview(closeButton)
    }
    
    private func configureContentPriorities() {
        faviconView.setContentCompressionResistancePriority(.required, for: .horizontal)
        faviconView.setContentCompressionResistancePriority(.required, for: .vertical)
        faviconView.setContentHuggingPriority(.required, for: .horizontal)
    }
    
    private func configureActions() {
        closeButton.addTarget(self, action: #selector(handleCloseTap), for: .touchUpInside)
        addGestureRecognizer(hoverRecognizer)
    }
    
    private func configureConstraints() {
        titleLeadingConstraint = titleLayoutGuide.leadingAnchor.constraint(equalTo: tabContentView.leadingAnchor)
        titleTrailingConstraint = titleLayoutGuide.trailingAnchor.constraint(equalTo: tabContentView.trailingAnchor)
        titleWidthConstraint = titleLayoutGuide.widthAnchor.constraint(equalToConstant: 0)
        
        let titleCenterConstraint = titleStack.centerXAnchor.constraint(equalTo: titleLayoutGuide.centerXAnchor)
        titleCenterConstraint.priority = .defaultLow
        titleStackTrailingConstraint = titleStack.trailingAnchor.constraint(
            lessThanOrEqualTo: titleLayoutGuide.trailingAnchor,
            constant: -UX.tabContentLeadingInset
        )
        
        NSLayoutConstraint.activate([
            tabContentView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: UX.contentInsets.left),
            tabContentView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -UX.contentInsets.right),
            tabContentView.topAnchor.constraint(equalTo: topAnchor, constant: UX.contentInsets.top),
            tabContentView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -UX.contentInsets.bottom),
            
            highlightView.leadingAnchor.constraint(equalTo: tabContentView.leadingAnchor),
            highlightView.trailingAnchor.constraint(equalTo: tabContentView.trailingAnchor),
            highlightView.topAnchor.constraint(equalTo: tabContentView.topAnchor),
            highlightView.bottomAnchor.constraint(equalTo: tabContentView.bottomAnchor),
            
            titleLeadingConstraint,
            titleTrailingConstraint,
            titleLayoutGuide.topAnchor.constraint(equalTo: tabContentView.topAnchor),
            titleLayoutGuide.bottomAnchor.constraint(equalTo: tabContentView.bottomAnchor),
            
            titleCenterConstraint,
            titleStack.centerYAnchor.constraint(equalTo: titleLayoutGuide.centerYAnchor),
            titleStack.leadingAnchor.constraint(greaterThanOrEqualTo: titleLayoutGuide.leadingAnchor, constant: UX.tabContentLeadingInset),
            titleStackTrailingConstraint,
            
            faviconView.widthAnchor.constraint(equalToConstant: UX.tabFaviconSideLength),
            faviconView.heightAnchor.constraint(equalToConstant: UX.tabFaviconSideLength),
            
            closeButton.trailingAnchor.constraint(equalTo: tabContentView.trailingAnchor, constant: -UX.tabCloseButtonTrailingInset),
            closeButton.centerYAnchor.constraint(equalTo: tabContentView.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: UX.tabCloseButtonSideLength),
            closeButton.heightAnchor.constraint(equalToConstant: UX.tabCloseButtonSideLength),
        ])
    }
    
    private func updateBorderColor() {
        tabContentView.layer.borderColor = UIColor.separator.withAlphaComponent(UX.borderAlpha).cgColor
    }
    
    // MARK: - Actions
    
    @objc private func handleCloseTap() {
        closeHandler?()
    }
}
