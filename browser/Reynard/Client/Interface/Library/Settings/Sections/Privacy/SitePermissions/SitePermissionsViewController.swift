//
//  SitePermissionsViewController.swift
//  Reynard
//
//  Created by Minh Ton on 18/6/26.
//

import UIKit

final class SitePermissionsViewController: SettingsTableViewController {
    private enum Section {
        case availability
        case media
        case access
        case other
        case websiteActions
        
        var text: SettingsSectionText {
            switch self {
            case .availability:
                return SettingsSectionText()
            case .media:
                return SettingsSectionText(headerTitle: NSLocalizedString("Media", comment: ""))
            case .access:
                return SettingsSectionText(headerTitle: NSLocalizedString("Access", comment: ""))
            case .other:
                return SettingsSectionText(headerTitle: NSLocalizedString("Other", comment: ""))
            case .websiteActions:
                return SettingsSectionText()
            }
        }
    }
    
    private enum AvailabilityRow: CaseIterable {
        case disabledPermissions
        case openSettings
    }
    
    private enum WebsiteActionRow: CaseIterable {
        case resetPermissions
    }
    
    private enum Row {
        case autoplay
        case camera
        case microphone
        case location
        case notification
        case persistentStorage
        case crossOriginStorageAccess
        case localDeviceAccess
        case localNetworkAccess
        case midi
        
        var title: String {
            switch self {
            case .autoplay:
                return NSLocalizedString("Autoplay", comment: "")
            case .camera:
                return NSLocalizedString("Camera", comment: "")
            case .microphone:
                return NSLocalizedString("Microphone", comment: "")
            case .location:
                return NSLocalizedString("Location", comment: "")
            case .notification:
                return NSLocalizedString("Notifications", comment: "")
            case .persistentStorage:
                return NSLocalizedString("Persistent Storage", comment: "")
            case .crossOriginStorageAccess:
                return NSLocalizedString("Cross-Site Cookies", comment: "")
            case .localDeviceAccess:
                return NSLocalizedString("Apps and Services", comment: "")
            case .localNetworkAccess:
                return NSLocalizedString("Local Network", comment: "")
            case .midi:
                return NSLocalizedString("MIDI Devices", comment: "")
            }
        }
        
        var permission: SitePermission {
            switch self {
            case .autoplay:
                return .autoplay
            case .camera:
                return .camera
            case .microphone:
                return .microphone
            case .location:
                return .location
            case .notification:
                return .notification
            case .persistentStorage:
                return .persistentStorage
            case .crossOriginStorageAccess:
                return .crossOriginStorageAccess
            case .localDeviceAccess:
                return .localDeviceAccess
            case .localNetworkAccess:
                return .localNetworkAccess
            case .midi:
                return .midi
            }
        }
    }
    
    private let accessPermissionOptions: [Row] = [
        .camera,
        .microphone,
        .location,
    ]
    private let otherPermissionOptions: [Row] = [
        .notification,
        .persistentStorage,
        .crossOriginStorageAccess,
        .localDeviceAccess,
        .localNetworkAccess,
        .midi,
    ]
    
    private var displayedSections: [Section] {
        var sections: [Section] = []
        
        if !SiteSettingsUtils.disabledPermissionNames().isEmpty {
            sections.append(.availability)
        }
        
        sections.append(.media)
        sections.append(.access)
        sections.append(.other)
        sections.append(.websiteActions)
        return sections
    }
    
    init() {
        super.init(style: .insetGrouped)
        title = NSLocalizedString("Website Permissions", comment: "")
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        displayedSections.count
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard displayedSections.indices.contains(section) else {
            return 0
        }
        
        switch displayedSections[section] {
        case .availability:
            return AvailabilityRow.allCases.count
        case .media:
            return 1
        case .access:
            return accessPermissionOptions.count
        case .other:
            return otherPermissionOptions.count
        case .websiteActions:
            return WebsiteActionRow.allCases.count
        }
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard displayedSections.indices.contains(indexPath.section) else {
            return UITableViewCell()
        }
        
        let section = displayedSections[indexPath.section]
        
        switch section {
        case .availability:
            guard AvailabilityRow.allCases.indices.contains(indexPath.row) else {
                return UITableViewCell()
            }
            switch AvailabilityRow.allCases[indexPath.row] {
            case .disabledPermissions:
                return disabledPermissionMessageCell()
            case .openSettings:
                let cell = SettingsTableViewCell(style: .default, reuseIdentifier: nil)
                cell.textLabel?.text = NSLocalizedString("Open Settings", comment: "")
                cell.textLabel?.textColor = view.tintColor
                cell.accessoryType = .none
                return cell
            }
        case .media, .access, .other:
            guard let row = permissionOption(at: indexPath) else {
                return UITableViewCell()
            }
            
            let cell = SettingsTableViewCell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = row.title
            cell.detailTextLabel?.text = SiteSettingsUtils.actionTitle(
                for: SiteSettingsUtils.defaultAction(for: row.permission),
                permission: row.permission
            )
            if SiteSettingsUtils.isSystemDisabled(row.permission) {
                cell.textLabel?.textColor = .secondaryLabel
                cell.detailTextLabel?.textColor = .tertiaryLabel
                cell.accessoryType = .none
                cell.selectionStyle = .none
                cell.isUserInteractionEnabled = false
            } else {
                cell.textLabel?.textColor = .label
                cell.detailTextLabel?.textColor = .secondaryLabel
                cell.accessoryType = .disclosureIndicator
                cell.selectionStyle = .default
                cell.isUserInteractionEnabled = true
            }
            return cell
        case .websiteActions:
            guard WebsiteActionRow.allCases.indices.contains(indexPath.row) else {
                return UITableViewCell()
            }
            let cell = SettingsTableViewCell(style: .default, reuseIdentifier: nil)
            switch WebsiteActionRow.allCases[indexPath.row] {
            case .resetPermissions:
                cell.textLabel?.text = NSLocalizedString("Reset Permissions for All Websites", comment: "")
                cell.textLabel?.textColor = .systemRed
                cell.textLabel?.textAlignment = .center
                cell.accessoryType = .none
                return cell
            }
        }
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        defer { tableView.deselectRow(at: indexPath, animated: true) }
        guard displayedSections.indices.contains(indexPath.section) else {
            return
        }
        
        let section = displayedSections[indexPath.section]
        
        switch section {
        case .availability:
            guard AvailabilityRow.allCases.indices.contains(indexPath.row) else {
                return
            }
            if AvailabilityRow.allCases[indexPath.row] == .openSettings {
                SiteSettingsUtils.openAppSettings()
            }
        case .media, .access, .other:
            guard let row = permissionOption(at: indexPath) else {
                return
            }
            guard !SiteSettingsUtils.isSystemDisabled(row.permission) else {
                return
            }
            
            navigationController?.pushViewController(
                SitePermissionDetailsViewController(permission: row.permission, title: row.title),
                animated: true
            )
        case .websiteActions:
            guard WebsiteActionRow.allCases.indices.contains(indexPath.row) else {
                return
            }
            switch WebsiteActionRow.allCases[indexPath.row] {
            case .resetPermissions:
                confirmResetSitePermissions()
            }
        }
    }
    
    override func sectionText(for section: Int) -> SettingsSectionText {
        guard displayedSections.indices.contains(section) else {
            return SettingsSectionText()
        }
        return displayedSections[section].text
    }
    
    private func disabledPermissionMessageCell() -> UITableViewCell {
        let cell = SettingsTableViewCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.text = SiteSettingsUtils.disabledPermissionMessage()
        cell.textLabel?.textColor = .secondaryLabel
        cell.textLabel?.numberOfLines = 0
        cell.selectionStyle = .none
        return cell
    }
    
    private func permissionOption(at indexPath: IndexPath) -> Row? {
        guard displayedSections.indices.contains(indexPath.section),
              displayedSections[indexPath.section] == .media
                || displayedSections[indexPath.section] == .access
                || displayedSections[indexPath.section] == .other else {
            return nil
        }
        
        switch displayedSections[indexPath.section] {
        case .availability, .websiteActions:
            return nil
        case .media:
            return indexPath.row == 0 ? .autoplay : nil
        case .access:
            return accessPermissionOptions[safe: indexPath.row]
        case .other:
            return otherPermissionOptions[safe: indexPath.row]
        }
    }
    
    private func confirmResetSitePermissions() {
        AlertPresenter.show(
            title: nil,
            message: NSLocalizedString("This will reset permissions for all websites. This action cannot be undone.", comment: ""),
            in: view.window,
            buttons: [
                AlertPresenter.Button(title: NSLocalizedString("Reset", comment: "Destructive button"), style: .destructive) {
                    SiteSettingsUtils.resetStoredSitePermissions()
                },
                AlertPresenter.Button(title: NSLocalizedString("Cancel", comment: "")),
            ]
        )
    }
}
