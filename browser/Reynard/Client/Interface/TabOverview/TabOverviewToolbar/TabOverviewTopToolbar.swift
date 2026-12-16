//
//  TabOverviewTopToolbar.swift
//  Reynard
//
//  Created by Minh Ton on 10/6/26.
//

import UIKit

final class TabOverviewTopToolbar: UIView {
    private enum UX {
        static let toolbarContentHorizontalInset: CGFloat = 32
        static let actionControlsWidth: CGFloat = 146
        static let actionButtonSpacing: CGFloat = 10
        static let actionControlsTopOffset: CGFloat = 38
        static let tabModeControlHeight: CGFloat = 32
        static let tabModeControlMaximumWidth: CGFloat = 375
        static let modeControlToActionControlsSpacing: CGFloat = 16
    }
    
    var onClearTabs: (() -> Void)?
    var onClearTabsOlderThan: ((TabOverviewClearTabsMenu.Age) -> Void)?
    var onAddTab: (() -> Void)?
    var onDone: (() -> Void)?
    var onTabModeChange: ((TabOverview.Mode) -> Void)?
    
    private let clearTabsButton = TabOverviewToolbarButton(action: .clear)
    private let addTabButton = TabOverviewToolbarButton(action: .add)
    private let doneButton = TabOverviewToolbarButton(action: .done)
    private lazy var actionButtonStackView = UIStackView(arrangedSubviews: [clearTabsButton, addTabButton, doneButton])
    private lazy var liquidGlassActionToolbar = makeLiquidGlassActionToolbar()
    private let tabModeControl = UISegmentedControl(items: [NSLocalizedString("Private", comment: ""), NSLocalizedString("0 Tabs", comment: "")])
    private var clearTabsMenuTabCount: Int?
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureAppearance()
        configureHierarchy()
        configureConstraints()
        configureActions()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func setMode(_ mode: TabOverview.Mode) {
        tabModeControl.selectedSegmentIndex = mode.rawValue
    }
    
    func apply(tabCount: Int, visibleTabCount: Int, hasVisibleTab: Bool) {
        tabModeControl.setTitle(
            String.localizedStringWithFormat(NSLocalizedString("%d Tabs", comment: "Tab count"), tabCount),
            forSegmentAt: TabOverview.Mode.regularTabs.rawValue
        )
        if visibleTabCount != clearTabsMenuTabCount {
            clearTabsMenuTabCount = visibleTabCount
            let clearTabsMenu = TabOverviewClearTabsMenu.make(
                tabCount: visibleTabCount,
                onClearTabs: { [weak self] in self?.onClearTabs?() },
                onClearTabsOlderThan: { [weak self] age in self?.onClearTabsOlderThan?(age) }
            )
            clearTabsButton.installMenu(clearTabsMenu)
            if #available(iOS 26.0, *) {
                liquidGlassActionToolbar.items?.first?.menu = clearTabsMenu
            }
        }
        
        doneButton.setActionEnabled(hasVisibleTab)
        if #available(iOS 26.0, *) {
            liquidGlassActionToolbar.items?.last?.isEnabled = hasVisibleTab
        }
    }
    
    private func configureAppearance() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .systemGray6
        actionButtonStackView.translatesAutoresizingMaskIntoConstraints = false
        actionButtonStackView.axis = .horizontal
        actionButtonStackView.alignment = .center
        actionButtonStackView.distribution = .fill
        actionButtonStackView.spacing = UX.actionButtonSpacing
        tabModeControl.translatesAutoresizingMaskIntoConstraints = false
        tabModeControl.selectedSegmentIndex = TabOverview.Mode.regularTabs.rawValue
    }
    
    private func configureHierarchy() {
        if #available(iOS 26.0, *) {
            addSubview(liquidGlassActionToolbar)
        } else {
            addSubview(actionButtonStackView)
        }
        addSubview(tabModeControl)
    }
    
    private func configureConstraints() {
        let actionControlsView: UIView
        if #available(iOS 26.0, *) {
            actionControlsView = liquidGlassActionToolbar
        } else {
            actionControlsView = actionButtonStackView
        }
        let tabModeMaximumWidthConstraint = tabModeControl.widthAnchor.constraint(equalToConstant: UX.tabModeControlMaximumWidth)
        tabModeMaximumWidthConstraint.priority = .defaultHigh
        NSLayoutConstraint.activate([
            actionControlsView.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -UX.toolbarContentHorizontalInset),
            actionControlsView.widthAnchor.constraint(equalToConstant: UX.actionControlsWidth),
            actionControlsView.centerYAnchor.constraint(equalTo: topAnchor, constant: UX.actionControlsTopOffset),
            tabModeControl.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: UX.toolbarContentHorizontalInset),
            tabModeControl.trailingAnchor.constraint(lessThanOrEqualTo: actionControlsView.leadingAnchor, constant: -UX.modeControlToActionControlsSpacing),
            tabModeControl.centerYAnchor.constraint(equalTo: actionControlsView.centerYAnchor),
            tabModeControl.heightAnchor.constraint(equalToConstant: UX.tabModeControlHeight),
            tabModeMaximumWidthConstraint,
        ])
    }
    
    private func configureActions() {
        addTabButton.addTarget(self, action: #selector(addTabButtonTapped), for: .touchUpInside)
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        tabModeControl.addTarget(self, action: #selector(tabModeControlChanged), for: .valueChanged)
    }
    
    private func makeLiquidGlassActionToolbar() -> UIToolbar {
        let toolbar = UIToolbar()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        let clearTabsItem = UIBarButtonItem(barButtonSystemItem: .trash, target: nil, action: nil)
        let addTabItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addTabButtonTapped))
        let doneItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(doneTapped))
        clearTabsItem.tintColor = .label
        addTabItem.tintColor = .label
        doneItem.tintColor = .label
        toolbar.items = [
            clearTabsItem,
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            addTabItem,
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            doneItem,
        ]
        return toolbar
    }
    
    @objc private func addTabButtonTapped() { onAddTab?() }
    @objc private func doneTapped() { onDone?() }
    @objc private func tabModeControlChanged() {
        onTabModeChange?(TabOverview.Mode(rawValue: tabModeControl.selectedSegmentIndex) ?? .regularTabs)
    }
}
