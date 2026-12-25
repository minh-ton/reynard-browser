//
//  GeneralSettingsSection.swift
//  Reynard
//
//  Created by Minh Ton on 18/6/26.
//

import UIKit

struct GeneralSettingsSection {
    enum Row: CaseIterable {
        case addons
        case browsing
        case search
        case newTab
        case homepage
        case languages
        case appearance
        case defaultBrowser
    }
    
    // "Set as Default Browser" only exists on TrollStore builds, which can fix up
    // their own registration. Other builds pick the default in iOS Settings.
    private var rows: [Row] {
        return Row.allCases.filter { $0 != .defaultBrowser || webBrowserRegistrationAvailable() }
    }
    
    var rowCount: Int {
        return rows.count
    }
    
    func cell(at index: Int) -> UITableViewCell {
        guard rows.indices.contains(index) else {
            return UITableViewCell()
        }
        
        switch rows[index] {
        case .addons:
            return SettingsViewUtils.disclosureCell(title: NSLocalizedString("Add-ons", comment: ""))
        case .browsing:
            return SettingsViewUtils.disclosureCell(title: NSLocalizedString("Browsing", comment: ""))
        case .search:
            return SettingsViewUtils.disclosureCell(title: NSLocalizedString("Search", comment: ""))
        case .newTab:
            return SettingsViewUtils.disclosureCell(title: NSLocalizedString("New Tab", comment: ""))
        case .homepage:
            return SettingsViewUtils.disclosureCell(title: NSLocalizedString("Homepage", comment: ""))
        case .languages:
            return SettingsViewUtils.disclosureCell(title: NSLocalizedString("Languages", comment: ""))
        case .appearance:
            return SettingsViewUtils.disclosureCell(title: NSLocalizedString("Appearance", comment: ""))
        case .defaultBrowser:
            return SettingsViewUtils.actionCell(title: NSLocalizedString("Set as Default Browser", comment: ""), tintColor: nil)
        }
    }
    
    func selectRow(at index: Int, from viewController: UIViewController) {
        guard rows.indices.contains(index) else {
            return
        }
        
        let destination: UIViewController
        switch rows[index] {
        case .addons:
            destination = AddonsPreferencesViewController()
        case .browsing:
            destination = BrowsingPreferencesViewController()
        case .search:
            destination = SearchPreferencesViewController()
        case .newTab:
            destination = NewTabPreferencesViewController()
        case .homepage:
            destination = HomepagePreferencesViewController()
        case .languages:
            destination = LanguagesPreferencesViewController()
        case .appearance:
            destination = AppearancePreferencesViewController()
        case .defaultBrowser:
            setAsDefaultBrowser(from: viewController)
            return
        }
        viewController.navigationController?.pushViewController(destination, animated: true)
    }
    
    // MARK: - Default browser
    
    private func setAsDefaultBrowser(from viewController: UIViewController) {
        DispatchQueue.global(qos: .userInitiated).async {
            let status = registerAsWebBrowser()
            let registered = status == 0 && isRegisteredAsWebBrowser()
            
            guard registered else {
                DispatchQueue.main.async {
                    Self.presentRegistrationFailed(status: status, from: viewController)
                }
                return
            }
            
            // Builds with the changedefaulthandlers entitlement can switch the default
            // browser right away. Others hand over to iOS Settings.
            guard canSetDefaultWebBrowserDirectly() else {
                DispatchQueue.main.async {
                    Self.presentRegistrationSucceeded(from: viewController)
                }
                return
            }
            
            setAsDefaultWebBrowser { success in
                DispatchQueue.main.async {
                    if success {
                        Self.presentDefaultBrowserSet(from: viewController)
                    } else {
                        Self.presentRegistrationSucceeded(from: viewController)
                    }
                }
            }
        }
    }
    
    private static func presentDefaultBrowserSet(from viewController: UIViewController) {
        let alert = UIAlertController(
            title: NSLocalizedString("Default Browser Updated", comment: ""),
            message: NSLocalizedString("Reynard is now your default browser.", comment: ""),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .cancel))
        viewController.present(alert, animated: true)
    }
    
    private static func presentRegistrationSucceeded(from viewController: UIViewController) {
        let alert = UIAlertController(
            title: NSLocalizedString("Ready to Set as Default", comment: ""),
            message: NSLocalizedString("Reynard can now be chosen as your default browser. Open Settings and select Default Browser App.", comment: ""),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("Not Now", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Open Settings", comment: ""), style: .default) { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        })
        viewController.present(alert, animated: true)
    }
    
    private static func presentRegistrationFailed(status: Int32, from viewController: UIViewController) {
        let alert = UIAlertController(
            title: NSLocalizedString("Couldn't Update Registration", comment: ""),
            message: String(format: NSLocalizedString("Reynard could not register itself as a web browser (error %d). TrollStore may need to be updated.", comment: ""), status),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .cancel))
        viewController.present(alert, animated: true)
    }
}
