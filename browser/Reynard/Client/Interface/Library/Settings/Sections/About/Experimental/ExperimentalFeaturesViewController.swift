//
//  ExperimentalFeaturesViewController.swift
//  Reynard
//
//  Created by Minh Ton on 19/7/26.
//

import UIKit

final class ExperimentalFeaturesViewController: SettingsTableViewController {
    private enum UX {
        static let restartDelay = 1
    }
    
    private enum Section: CaseIterable {
        case jit
        
        var text: SettingsSectionText {
            switch self {
            case .jit:
                return SettingsSectionText(
                    headerTitle: "JIT",
                    footerTitle: "Use JIT on any network (including cellular), without a loopback VPN! A future iOS update may stop this from working btw."
                )
            }
        }
    }
    
    private enum Row: CaseIterable {
        case vpnFreeJIT
    }
    
    private let vpnFreeJITSwitch = UISwitch()
    
    private var supportsVPNFreeJIT: Bool {
        if #available(iOS 17.4, *) {
            return !getEntitlementValue("com.apple.private.security.no-sandbox")
        }
        return false
    }
    
    init() {
        super.init(style: .insetGrouped)
        title = "Experimental Features"
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        configureSwitch()
    }
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        return Section.allCases.count
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section.allCases[section] {
        case .jit:
            return Row.allCases.count
        }
    }
    
    override func sectionText(for section: Int) -> SettingsSectionText {
        return Section.allCases[section].text
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Row.allCases[indexPath.row] {
        case .vpnFreeJIT:
            let cell = SettingsTableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            cell.textLabel?.text = "Enable JIT Without VPN"
            cell.accessoryView = vpnFreeJITSwitch
            return cell
        }
    }
    
    private func configureSwitch() {
        vpnFreeJITSwitch.isEnabled = supportsVPNFreeJIT
        vpnFreeJITSwitch.isOn = supportsVPNFreeJIT && Prefs.ExperimentalSettings.isVPNFreeJITEnabled
        vpnFreeJITSwitch.addTarget(self, action: #selector(vpnFreeJITSwitchDidChange(_:)), for: .valueChanged)
    }
    
    @objc private func vpnFreeJITSwitchDidChange(_ sender: UISwitch) {
        Prefs.ExperimentalSettings.isVPNFreeJITEnabled = sender.isOn
        showRestartAlert()
    }
    
    private func showRestartAlert() {
        let alert = UIAlertController(
            title: "Restart Required",
            message: "The app will now close for the experimental setting to take effect.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            UIApplication.shared.perform(#selector(NSXPCConnection.suspend))
            DispatchQueue.main.asyncAfter(
                deadline: .now() + .seconds(UX.restartDelay)
            ) {
                exit(EXIT_SUCCESS)
            }
        })
        present(alert, animated: true)
    }
}
