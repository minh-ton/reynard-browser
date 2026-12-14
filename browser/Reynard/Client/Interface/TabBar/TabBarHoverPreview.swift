//
//  TabBarHoverPreview.swift
//  Reynard
//
//  Created by Minh Ton on 14/12/26.
//

import UIKit

final class TabBarHoverPreview: UIView {
    private enum UX {
        static let width: CGFloat = 240
        static let cornerRadius: CGFloat = 10
        static let shadowRadius: CGFloat = 8
        static let shadowOffset = CGSize(width: 0, height: 4)
        static let shadowOpacity: Float = 0.12
        static let titleFontSize: CGFloat = 14
        static let titleMaximumLines = 5
        static let secondaryTitleFontSize: CGFloat = 12
        static let secondaryTitleMaximumLines = 2
        static let textMargins = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
        static let tabBarEdgeInset: CGFloat = 5
        static let tabBarSpacing: CGFloat = 10
        static let snapshotHeightReduction: CGFloat = 100
        static let animationDuration: TimeInterval = 0.25
        static let centerXPriority: Float = 500
    }
    
    private weak var tabBar: TabBar?
    
    private let contentView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.layer.cornerRadius = UX.cornerRadius
        view.layer.cornerCurve = .continuous
        view.layer.masksToBounds = true
        return view
    }()
    
    private let backgroundView: UIVisualEffectView = {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    private let snapshotView: UIImageView = {
        let imageView = UIImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleToFill
        imageView.clipsToBounds = true
        return imageView
    }()
    
    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = UIFont.boldSystemFont(ofSize: UX.titleFontSize)
        label.textColor = .label
        label.numberOfLines = UX.titleMaximumLines
        return label
    }()
    
    private let secondaryTitleLabel: UILabel = {
        let label = UILabel()
        label.font = UIFont.boldSystemFont(ofSize: UX.secondaryTitleFontSize)
        label.textColor = .secondaryLabel
        label.numberOfLines = UX.secondaryTitleMaximumLines
        return label
    }()
    
    private lazy var textStack: UIStackView = {
        let stackView = UIStackView(arrangedSubviews: [titleLabel, secondaryTitleLabel])
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.isLayoutMarginsRelativeArrangement = true
        stackView.directionalLayoutMargins = UX.textMargins
        stackView.setContentCompressionResistancePriority(.defaultHigh, for: .vertical)
        return stackView
    }()
    
    private var leadingConstraint: NSLayoutConstraint?
    private var centerXConstraint: NSLayoutConstraint?
    private var tabBarConstraints: [NSLayoutConstraint] = []
    private var snapshotHeightConstraint: NSLayoutConstraint?
    
    // MARK: - Lifecycle
    
    init(tabBar: TabBar) {
        self.tabBar = tabBar
        super.init(frame: .zero)
        configureAppearance()
        configureHierarchy()
        configureConstraints()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
    }
    
    // MARK: - Content
    
    func setSnapshotImage(_ image: UIImage?) {
        guard snapshotView.image !== image else {
            return
        }
        
        snapshotView.image = image
        let screenBounds = UIScreen.main.bounds
        let ratio = image == nil ? 0 : min((screenBounds.height - UX.snapshotHeightReduction) / screenBounds.width, 1)
        snapshotHeightConstraint?.isActive = false
        snapshotHeightConstraint = snapshotView.heightAnchor.constraint(equalTo: snapshotView.widthAnchor, multiplier: ratio)
        snapshotHeightConstraint?.isActive = true
        snapshotView.layer.contentsRect = snapshotContentsRect(for: image, heightRatio: ratio)
        setNeedsLayout()
    }
    
    private func snapshotContentsRect(for image: UIImage?, heightRatio: CGFloat) -> CGRect {
        guard let image, let tabBar, image.size.height > 0, tabBar.bounds.width > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        
        let headerHeight = tabBar.frame.maxY * image.size.width / tabBar.bounds.width
        return CGRect(
            x: 0,
            y: headerHeight / image.size.height,
            width: 1,
            height: heightRatio * image.size.width / image.size.height
        )
    }
    
    func setTitle(_ title: String?, secondaryTitle: String?) {
        titleLabel.text = title
        secondaryTitleLabel.text = secondaryTitle
        setNeedsLayout()
    }
    
    // MARK: - Presentation
    
    func show(for itemView: UIView) {
        translatesAutoresizingMaskIntoConstraints = false
        updatePositionConstraints(for: itemView)
        UIView.animate(withDuration: UX.animationDuration) {
            self.alpha = 1
        }
    }
    
    func dismiss() {
        guard leadingConstraint != nil else {
            return
        }
        
        translatesAutoresizingMaskIntoConstraints = true
        setPositionalConstraintsActive(false)
        UIView.animate(withDuration: UX.animationDuration) {
            self.alpha = 0
        }
    }
    
    private func updatePositionConstraints(for itemView: UIView) {
        leadingConstraint?.isActive = false
        leadingConstraint = leadingAnchor.constraint(greaterThanOrEqualTo: itemView.leadingAnchor)
        leadingConstraint?.priority = .defaultHigh
        centerXConstraint?.isActive = false
        centerXConstraint = centerXAnchor.constraint(equalTo: itemView.centerXAnchor)
        centerXConstraint?.priority = UILayoutPriority(UX.centerXPriority)
        
        if tabBarConstraints.isEmpty, let tabBar {
            tabBarConstraints = [
                leadingAnchor.constraint(greaterThanOrEqualTo: tabBar.leadingAnchor, constant: UX.tabBarEdgeInset),
                trailingAnchor.constraint(lessThanOrEqualTo: tabBar.trailingAnchor, constant: -UX.tabBarEdgeInset),
            ]
            topAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: UX.tabBarSpacing).isActive = true
        }
        
        setPositionalConstraintsActive(true)
    }
    
    private func setPositionalConstraintsActive(_ isActive: Bool) {
        let constraints = [leadingConstraint, centerXConstraint].compactMap { $0 } + tabBarConstraints
        if isActive {
            NSLayoutConstraint.activate(constraints)
        } else {
            NSLayoutConstraint.deactivate(constraints)
        }
    }
    
    // MARK: - View Setup
    
    private func configureAppearance() {
        isUserInteractionEnabled = false
        alpha = 0
        layer.shadowRadius = UX.shadowRadius
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = UX.shadowOffset
        layer.shadowOpacity = UX.shadowOpacity
    }
    
    private func configureHierarchy() {
        addSubview(contentView)
        contentView.addSubview(backgroundView)
        contentView.addSubview(snapshotView)
        contentView.addSubview(textStack)
    }
    
    private func configureConstraints() {
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: UX.width),
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.topAnchor.constraint(equalTo: topAnchor),
            contentView.widthAnchor.constraint(equalTo: widthAnchor),
            contentView.heightAnchor.constraint(equalTo: heightAnchor),
            
            backgroundView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            backgroundView.topAnchor.constraint(equalTo: contentView.topAnchor),
            backgroundView.widthAnchor.constraint(equalTo: contentView.widthAnchor),
            backgroundView.heightAnchor.constraint(equalTo: contentView.heightAnchor),
            
            snapshotView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            snapshotView.topAnchor.constraint(equalTo: contentView.topAnchor),
            snapshotView.widthAnchor.constraint(equalTo: contentView.widthAnchor),
            
            textStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            textStack.topAnchor.constraint(equalTo: snapshotView.bottomAnchor),
            textStack.widthAnchor.constraint(equalTo: contentView.widthAnchor),
            textStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }
}
