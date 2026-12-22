//
//  HomepageViewController.swift
//  Reynard
//
//  Created by Minh Ton on 21/6/26.
//

import UIKit

final class HomepageViewController: UINavigationController {
    private enum UX {
        static let toolbarNavigationBarSpacing: CGFloat = 8
    }
    
    private weak var homepageDelegate: HomepageSectionDelegate?
    private let rootViewController: HomepageRootViewController
    private let bookmarkStore: BookmarkStore
    private(set) var isPrivateBrowsing: Bool
    private(set) var contentMode: HomepageContentMode = .embeddedNarrow
    private var visibleContentInsets: UIEdgeInsets = .zero
    private var showsBackground = false
    private(set) var showsCardsOnly = false
    
    private static let backgroundColor = UIColor { traitCollection in
        if traitCollection.userInterfaceStyle == .dark {
            return UIColor(red: 18 / 255, green: 18 / 255, blue: 20 / 255, alpha: 1)
        }
        return UIColor(red: 248 / 255, green: 248 / 255, blue: 251 / 255, alpha: 1)
    }
    
    private let wallpaperImageView: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        return imageView
    }()
    
    private var usesVibrantAppearance: Bool {
        return wallpaperImageView.image != nil
    }
    
    // MARK: - Lifecycle
    
    override var preferredStatusBarStyle: UIStatusBarStyle {
        if #available(iOS 26.0, *) {
            return .default
        }
        return super.preferredStatusBarStyle
    }
    
    init(
        homepageDelegate: HomepageSectionDelegate?,
        bookmarkStore: BookmarkStore = .shared,
        isPrivateBrowsing: Bool = false
    ) {
        self.homepageDelegate = homepageDelegate
        self.bookmarkStore = bookmarkStore
        self.isPrivateBrowsing = isPrivateBrowsing
        rootViewController = HomepageRootViewController(
            delegate: homepageDelegate,
            bookmarkStore: bookmarkStore,
            isPrivateBrowsing: isPrivateBrowsing
        )
        super.init(rootViewController: rootViewController)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        configureAppearance()
        configureWallpaper()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateAdditionalSafeAreaInsets()
    }
    
    override func setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        super.setViewControllers(viewControllers, animated: animated)
        viewControllers.forEach { viewController in
            guard let viewController = viewController as? HomepageRootViewController else {
                return
            }
            viewController.setVisibleContentInsets(visibleContentInsets)
            viewController.setUsesVibrantAppearance(usesVibrantAppearance)
        }
    }
    
    // MARK: - Public API
    
    func setContentMode(_ contentMode: HomepageContentMode) {
        self.contentMode = contentMode
        viewControllers.forEach { viewController in
            (viewController as? HomepageRootViewController)?.setContentMode(contentMode)
        }
        if isViewLoaded {
            updateNavigationBarAppearance()
            updateWallpaper()
        }
    }
    
    func setShowsBackground(_ showsBackground: Bool) {
        self.showsBackground = showsBackground
        updateBackgroundColor()
    }
    
    func setShowsCardsOnly(_ showsCardsOnly: Bool) {
        self.showsCardsOnly = showsCardsOnly
        rootViewController.setShowsCardsOnly(showsCardsOnly)
        if showsCardsOnly {
            popToRootViewController(animated: false)
        }
        if isViewLoaded {
            updateWallpaper()
        }
    }
    
    func setVisibleContentInsets(_ visibleContentInsets: UIEdgeInsets) {
        guard self.visibleContentInsets != visibleContentInsets else {
            return
        }
        
        self.visibleContentInsets = visibleContentInsets
        if isViewLoaded {
            updateAdditionalSafeAreaInsets()
        }
        viewControllers.forEach { viewController in
            (viewController as? HomepageRootViewController)?.setVisibleContentInsets(visibleContentInsets)
        }
    }
    
    func setPrivateBrowsing(_ isPrivateBrowsing: Bool) {
        guard self.isPrivateBrowsing != isPrivateBrowsing else {
            return
        }
        
        self.isPrivateBrowsing = isPrivateBrowsing
        viewControllers.forEach { viewController in
            (viewController as? HomepageRootViewController)?.setPrivateBrowsing(isPrivateBrowsing)
        }
    }
    
    func prepareForPresentation(resetNavigation: Bool) {
        loadViewIfNeeded()
        if resetNavigation {
            popToRootViewController(animated: false)
        }
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }
    
    func showFolder(_ folder: BookmarkFolderSnapshot) {
        let viewController = HomepageRootViewController(
            delegate: homepageDelegate,
            bookmarkStore: bookmarkStore,
            folder: folder,
            sections: [.favorites],
            isPrivateBrowsing: isPrivateBrowsing
        )
        viewController.setContentMode(contentMode)
        viewController.setVisibleContentInsets(visibleContentInsets)
        viewController.setUsesVibrantAppearance(usesVibrantAppearance)
        setNavigationBarHidden(false, animated: false)
        pushViewController(viewController, animated: true)
    }
    
    // MARK: - Configuration
    
    private func configureAppearance() {
        updateBackgroundColor()
        delegate = self
        updateNavigationBarAppearance()
        navigationBar.isTranslucent = true
        setNavigationBarHidden(true, animated: false)
    }
    
    private func configureWallpaper() {
        wallpaperImageView.frame = view.bounds
        view.insertSubview(wallpaperImageView, at: 0)
        updateWallpaper()
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updateWallpaper),
            name: .homepageSettingsDidChange,
            object: nil
        )
    }
    
    private func updateNavigationBarAppearance() {
        let foregroundColor = HomepageWallpaper.foregroundColor(for: contentMode)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.titleTextAttributes = [.foregroundColor: foregroundColor]
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.tintColor = foregroundColor
    }
    
    private func updateAdditionalSafeAreaInsets() {
        guard let parentView = parent?.view else {
            return
        }
        
        let parentSafeAreaFrame = parentView.convert(parentView.safeAreaLayoutGuide.layoutFrame, to: view)
        let systemTopInset = max(0, parentSafeAreaFrame.minY - view.bounds.minY)
        let toolbarOverlap = visibleContentInsets.top - systemTopInset
        let additionalTopInset = toolbarOverlap > 0 ? toolbarOverlap + UX.toolbarNavigationBarSpacing : 0
        guard additionalSafeAreaInsets.top != additionalTopInset else {
            return
        }
        
        additionalSafeAreaInsets.top = additionalTopInset
    }
    
    private func updateBackgroundColor() {
        view.backgroundColor = showsBackground ? Self.backgroundColor : .clear
    }
    
    @objc private func updateWallpaper() {
        let showsWallpaper = Prefs.HomepageSettings.showsWallpaper && !contentMode.isDetached && !showsCardsOnly
        wallpaperImageView.image = showsWallpaper ? HomepageWallpaper.image : nil
        
        viewControllers.forEach { viewController in
            (viewController as? HomepageRootViewController)?.setUsesVibrantAppearance(usesVibrantAppearance)
        }
    }
}

extension HomepageViewController: UINavigationControllerDelegate {
    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        updateNavigationBarAppearance()
        setNavigationBarHidden(viewController === rootViewController, animated: false)
    }
}
