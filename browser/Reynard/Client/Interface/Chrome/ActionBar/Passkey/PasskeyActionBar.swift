//
//  PasskeyActionBar.swift
//  Reynard
//
//  Created by Minh Ton on 10/12/26.
//

import UIKit

final class PasskeyActionBar: UIView {
    private enum UX {
        static let modernHeight: CGFloat = 48
        static let modernInset: CGFloat = 16
        static let horizontalInset: CGFloat = 20
        static let dismissButtonWidth: CGFloat = 48
        static let dismissSymbolPointSize: CGFloat = 12
        static let fontSize: CGFloat = 17
        static let buttonImageSpacing: CGFloat = 8
        static let backgroundAlpha: CGFloat = 0.34
    }
    
    var onSignIn: (() -> Void)?
    var onDismiss: (() -> Void)?
    
    private let backgroundView: UIVisualEffectView = {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        view.translatesAutoresizingMaskIntoConstraints = false
        view.contentView.backgroundColor = UIColor.systemBackground.withAlphaComponent(UX.backgroundAlpha)
        return view
    }()
    
    private lazy var signInButton: UIButton = {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle(NSLocalizedString("Sign In with a Passkey", comment: "Passkey sign-in button"), for: .normal)
        button.setTitleColor(.systemBlue, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: UX.fontSize)
        button.setImage(UIImage(systemName: "person.badge.key.fill"), for: .normal)
        button.titleEdgeInsets = UIEdgeInsets(top: 0, left: UX.buttonImageSpacing, bottom: 0, right: -UX.buttonImageSpacing)
        button.contentHorizontalAlignment = .leading
        button.addTarget(self, action: #selector(signInTapped), for: .touchUpInside)
        return button
    }()
    
    private lazy var dismissButton: UIButton = {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        let configuration = UIImage.SymbolConfiguration(pointSize: UX.dismissSymbolPointSize, weight: .regular)
        button.setImage(UIImage(named: "reynard.xmark", in: .main, with: configuration), for: .normal)
        button.tintColor = .secondaryLabel
        button.accessibilityLabel = NSLocalizedString("Close", comment: "Dismiss passkey sign-in button")
        button.addTarget(self, action: #selector(dismissTapped), for: .touchUpInside)
        return button
    }()
    
    // MARK: - Lifecycle
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureAppearance()
        configureHierarchy()
        configureConstraints()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Actions
    
    @objc private func signInTapped() {
        onSignIn?()
    }
    
    @objc private func dismissTapped() {
        onDismiss?()
    }
    
    // MARK: - View Setup
    
    private func configureAppearance() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect(style: .regular)
            effect.isInteractive = true
            backgroundView.effect = effect
            backgroundView.contentView.backgroundColor = .clear
            backgroundView.cornerConfiguration = .capsule()
            signInButton.setTitleColor(.label, for: .normal)
            signInButton.tintColor = .label
            dismissButton.tintColor = .label
        }
    }
    
    private func configureHierarchy() {
        addSubview(backgroundView)
        backgroundView.contentView.addSubview(signInButton)
        backgroundView.contentView.addSubview(dismissButton)
    }
    
    private func configureConstraints() {
        if #available(iOS 26.0, *) {
            NSLayoutConstraint.activate([
                backgroundView.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: UX.modernInset),
                backgroundView.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -UX.modernInset),
                backgroundView.centerYAnchor.constraint(equalTo: centerYAnchor),
                backgroundView.heightAnchor.constraint(equalToConstant: UX.modernHeight),
            ])
        } else {
            NSLayoutConstraint.activate([
                backgroundView.topAnchor.constraint(equalTo: topAnchor),
                backgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
                backgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),
                backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }
        
        let contentView = backgroundView.contentView
        NSLayoutConstraint.activate([
            signInButton.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: UX.horizontalInset),
            signInButton.topAnchor.constraint(equalTo: contentView.topAnchor),
            signInButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            signInButton.trailingAnchor.constraint(equalTo: dismissButton.leadingAnchor),
            
            dismissButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            dismissButton.topAnchor.constraint(equalTo: contentView.topAnchor),
            dismissButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            dismissButton.widthAnchor.constraint(equalToConstant: UX.dismissButtonWidth),
        ])
    }
}
