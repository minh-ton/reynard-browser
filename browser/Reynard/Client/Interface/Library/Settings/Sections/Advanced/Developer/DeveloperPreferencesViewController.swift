//
//  DeveloperPreferencesViewController.swift
//  Reynard
//
//  Created by Minh Ton on 8/9/26.
//

import UIKit

final class DeveloperPreferencesViewController: SettingsTableViewController, UITextFieldDelegate, UITextViewDelegate {
    private enum UX {
        static let lineSpacing: CGFloat = 2
        static let portFieldWidth: CGFloat = 80
        static let portFieldHeight: CGFloat = 34
        static let restartDelay = 1
    }
    
    private enum Section: CaseIterable {
        case remoteDebugging
        case jit
        
        var text: SettingsSectionText {
            switch self {
            case .remoteDebugging:
                return SettingsSectionText(headerTitle: NSLocalizedString("Remote Debugging", comment: ""))
            case .jit:
                return SettingsSectionText(headerTitle: NSLocalizedString("JIT", comment: ""))
            }
        }
    }
    
    private enum Row {
        case remoteDebugging
        case remoteDebuggingPort
        case jitWithLoopbackVPN
    }
    
    private var isDebuggingEnabled = Prefs.DeveloperSettings.remoteDebuggingEnabled
    private let debugSwitch = UISwitch()
    private let loopbackVPNSwitch = UISwitch()
    private weak var footerTextView: UITextView?
    private let portTextField: UITextField = {
        let textField = UITextField(
            frame: CGRect(
                x: 0,
                y: 0,
                width: UX.portFieldWidth,
                height: UX.portFieldHeight
            )
        )
        textField.keyboardType = .numberPad
        textField.returnKeyType = .done
        textField.textAlignment = .right
        textField.clearButtonMode = .whileEditing
        return textField
    }()
    
    private var displayedSections: [Section] {
        let unsandboxed = getEntitlementValue("com.apple.private.security.no-sandbox")
        return Section.allCases.filter { !unsandboxed || $0 != .jit }
    }
    
    private func displayedRows(in section: Section) -> [Row] {
        switch section {
        case .remoteDebugging:
            return isDebuggingEnabled
            ? [.remoteDebugging, .remoteDebuggingPort]
            : [.remoteDebugging]
        case .jit:
            return [.jitWithLoopbackVPN]
        }
    }
    
    private func row(at indexPath: IndexPath) -> Row? {
        guard displayedSections.indices.contains(indexPath.section) else {
            return nil
        }
        
        let rows = displayedRows(in: displayedSections[indexPath.section])
        return rows.indices.contains(indexPath.row) ? rows[indexPath.row] : nil
    }
    
    private func showsInstructions(in section: Int) -> Bool {
        return displayedSections.indices.contains(section) &&
        displayedSections[section] == .remoteDebugging &&
        isDebuggingEnabled
    }
    
    init() {
        super.init(style: .insetGrouped)
        title = NSLocalizedString("Developer", comment: "")
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - View Lifecycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        debugSwitch.addTarget(
            self,
            action: #selector(debugSwitchDidChange),
            for: .valueChanged
        )
        loopbackVPNSwitch.addTarget(
            self,
            action: #selector(loopbackVPNSwitchDidChange),
            for: .valueChanged
        )
        if #unavailable(iOS 17.4) {
            loopbackVPNSwitch.isEnabled = false
        }
        portTextField.delegate = self
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isDebuggingEnabled = Prefs.DeveloperSettings.remoteDebuggingEnabled
        debugSwitch.isOn = isDebuggingEnabled
        loopbackVPNSwitch.isOn = Prefs.DeveloperSettings.jitWithLoopbackVPNEnabled
        portTextField.text = String(Prefs.DeveloperSettings.remoteDebuggingPort)
        tableView.reloadData()
    }
    
    // MARK: - Table View
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        return displayedSections.count
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard displayedSections.indices.contains(section) else {
            return 0
        }
        return displayedRows(in: displayedSections[section]).count
    }
    
    override func sectionText(for section: Int) -> SettingsSectionText {
        guard displayedSections.indices.contains(section) else {
            return SettingsSectionText()
        }
        return displayedSections[section].text
    }
    
    override func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        guard showsInstructions(in: section) else {
            return nil
        }
        
        let footerView = UITableViewHeaderFooterView(reuseIdentifier: nil)
        footerView.contentView.preservesSuperviewLayoutMargins = true
        let textView = UITextView()
        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.font = .preferredFont(forTextStyle: .footnote)
        textView.textColor = .secondaryLabel
        textView.adjustsFontForContentSizeCategory = true
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.linkTextAttributes = [
            .foregroundColor: view.tintColor as UIColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]
        textView.attributedText = instructions()
        textView.delegate = self
        footerTextView = textView
        footerView.contentView.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: footerView.contentView.layoutMarginsGuide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: footerView.contentView.layoutMarginsGuide.trailingAnchor),
            textView.topAnchor.constraint(equalTo: footerView.contentView.layoutMarginsGuide.topAnchor),
            textView.bottomAnchor.constraint(equalTo: footerView.contentView.layoutMarginsGuide.bottomAnchor),
        ])
        return footerView
    }
    
    override func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        guard showsInstructions(in: section) else {
            return .leastNormalMagnitude
        }
        return UITableView.automaticDimension
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let row = self.row(at: indexPath) else {
            return UITableViewCell()
        }
        
        let cell = SettingsTableViewCell(style: .default, reuseIdentifier: nil)
        switch row {
        case .remoteDebugging:
            cell.textLabel?.text = NSLocalizedString("Remote Debugging via USB", comment: "")
            cell.accessoryView = debugSwitch
        case .remoteDebuggingPort:
            cell.textLabel?.text = NSLocalizedString("Remote Debugging Port", comment: "")
            cell.accessoryView = portTextField
            portTextField.text = String(Prefs.DeveloperSettings.remoteDebuggingPort)
        case .jitWithLoopbackVPN:
            cell.textLabel?.text = NSLocalizedString("JIT with Loopback VPN", comment: "")
            cell.accessoryView = loopbackVPNSwitch
        }
        cell.selectionStyle = .none
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        defer { tableView.deselectRow(at: indexPath, animated: true) }
        guard let row = self.row(at: indexPath) else {
            return
        }
        
        switch row {
        case .remoteDebugging, .jitWithLoopbackVPN:
            break
        case .remoteDebuggingPort:
            portTextField.becomeFirstResponder()
        }
    }
    
    // MARK: - Text Field Delegate
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        savePort()
        textField.resignFirstResponder()
        return true
    }
    
    func textFieldDidEndEditing(_ textField: UITextField) {
        savePort()
    }
    
    func textField(
        _ textField: UITextField,
        shouldChangeCharactersIn range: NSRange,
        replacementString string: String
    ) -> Bool {
        guard string.unicodeScalars.allSatisfy({ CharacterSet.decimalDigits.contains($0) }),
              let currentText = textField.text,
              let textRange = Range(range, in: currentText) else {
            return false
        }
        
        let updatedText = currentText.replacingCharacters(in: textRange, with: string)
        guard updatedText.isEmpty else {
            return Int(updatedText).map { (1...65_535).contains($0) } ?? false
        }
        return true
    }
    
    // MARK: - Preference Updates
    
    @objc private func debugSwitchDidChange(_ sender: UISwitch) {
        Prefs.DeveloperSettings.remoteDebuggingEnabled = sender.isOn
        RemoteDebuggingSettingController.applyRemoteDebugging()
        
        if !sender.isOn {
            portTextField.resignFirstResponder()
        }
        isDebuggingEnabled = sender.isOn
        tableView.reloadData()
    }
    
    private func savePort() {
        guard let text = portTextField.text,
              let port = Int(text),
              (1...65_535).contains(port) else {
            portTextField.text = String(Prefs.DeveloperSettings.remoteDebuggingPort)
            return
        }
        
        Prefs.DeveloperSettings.remoteDebuggingPort = port
        RemoteDebuggingSettingController.applyRemoteDebugging()
        portTextField.text = String(port)
        footerTextView?.attributedText = instructions()
    }
    
    @objc private func loopbackVPNSwitchDidChange(_ sender: UISwitch) {
        Prefs.DeveloperSettings.jitWithLoopbackVPNEnabled = sender.isOn
        showRestartAlert()
    }
    
    private func showRestartAlert() {
        let alert = UIAlertController(
            title: NSLocalizedString("Restart Required", comment: ""),
            message: NSLocalizedString("The app will now close for the JIT setting to take effect.", comment: ""),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default) { _ in
            UIApplication.shared.perform(#selector(NSXPCConnection.suspend))
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(UX.restartDelay)) {
                exit(EXIT_SUCCESS)
            }
        })
        present(alert, animated: true)
    }
    
    // MARK: - Footer
    
    private func instructions() -> NSAttributedString {
        let port = Prefs.DeveloperSettings.remoteDebuggingPort
        let urlString = "libimobiledevice.org"
        let linkText = urlString
            .map { String($0) }
            .joined(separator: "\u{2060}")
        let format = NSLocalizedString(
            """
            1. Install libimobiledevice by following the instructions at %@.
            2. Connect this device to your computer using USB, then tap Trust when prompted.
            3. In Terminal, run iproxy %d:%d and leave it running.
            4. In Firefox on your computer, open about:debugging and select Setup.
            5. Under Network Location, add localhost:%d, then select Connect.
            """,
            comment: "Remote debugging setup instructions; port placeholders"
        )
        let text = String(
            format: format,
            linkText,
            port,
            port,
            port
        )
        let font = UIFont.preferredFont(forTextStyle: .footnote)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = UX.lineSpacing
        let attributedText = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: UIColor.secondaryLabel,
                .paragraphStyle: paragraphStyle,
            ]
        )
        let codeFont = UIFont.monospacedSystemFont(
            ofSize: font.pointSize,
            weight: .regular
        )
        let codeStrings = [
            String(format: "iproxy %d:%d", port, port),
            "about:debugging",
            String(format: "localhost:%d", port),
        ]
        for codeString in codeStrings {
            let codeRange = (text as NSString).range(of: codeString)
            attributedText.addAttribute(.font, value: codeFont, range: codeRange)
        }
        let linkRange = (text as NSString).range(of: linkText)
        attributedText.addAttribute(
            .link,
            value: URL(string: urlString)!,
            range: linkRange
        )
        return attributedText
    }
    
    func textView(
        _ textView: UITextView,
        shouldInteractWith url: URL,
        in characterRange: NSRange,
        interaction: UITextItemInteraction
    ) -> Bool {
        LibrarySharedUtils.openLinkInBrowser(url.absoluteString, from: self)
        return false
    }
}
