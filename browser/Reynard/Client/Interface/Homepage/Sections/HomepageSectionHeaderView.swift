//
//  HomepageSectionHeaderView.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

final class HomepageSectionHeaderView: UICollectionReusableView {
    private enum UX {
        static let horizontalInset: CGFloat = 2
        static let titleFontSize: CGFloat = 22
    }
    
    static let reuseIdentifier = "HomepageSectionHeaderView"
    
    private static let titleFont = UIFontMetrics(forTextStyle: .title2).scaledFont(
        for: .systemFont(ofSize: UX.titleFontSize, weight: .bold)
    )
    
    private var buttonAction: (() -> Void)?
    private var titleTopConstraint: NSLayoutConstraint?
    private var titleBottomConstraint: NSLayoutConstraint?
    
    private let titleLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = HomepageSectionHeaderView.titleFont
        label.adjustsFontForContentSizeCategory = true
        return label
    }()
    
    private lazy var button: UIButton = {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.addTarget(self, action: #selector(buttonTapped), for: .touchUpInside)
        return button
    }()
    
    // MARK: - Lifecycle
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureHierarchy()
        configureConstraints()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func configure(
        title: String,
        topSpacing: CGFloat,
        bottomSpacing: CGFloat,
        foregroundColor: UIColor,
        buttonTitle: String? = nil,
        buttonAction: (() -> Void)? = nil
    ) {
        titleLabel.text = title
        titleLabel.textColor = foregroundColor
        titleTopConstraint?.constant = topSpacing
        titleBottomConstraint?.constant = -bottomSpacing
        button.tintColor = foregroundColor
        UIView.performWithoutAnimation {
            button.isHidden = buttonTitle == nil
            button.setTitle(buttonTitle, for: .normal)
            button.layoutIfNeeded()
        }
        self.buttonAction = buttonAction
    }
    
    // MARK: - Configuration
    
    private func configureHierarchy() {
        addSubview(titleLabel)
        addSubview(button)
    }
    
    private func configureConstraints() {
        let titleTopConstraint = titleLabel.topAnchor.constraint(equalTo: topAnchor)
        let titleBottomConstraint = titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor)
        self.titleTopConstraint = titleTopConstraint
        self.titleBottomConstraint = titleBottomConstraint
        
        NSLayoutConstraint.activate([
            titleTopConstraint,
            titleBottomConstraint,
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: UX.horizontalInset),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: button.leadingAnchor, constant: -UX.horizontalInset),
            
            button.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -UX.horizontalInset),
        ])
    }
    
    // MARK: - Actions
    
    @objc private func buttonTapped() {
        buttonAction?()
    }
}
