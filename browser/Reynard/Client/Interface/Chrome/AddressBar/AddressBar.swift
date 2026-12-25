//
//  AddressBar.swift
//  Reynard
//
//  Created by Minh Ton on 5/3/26.
//

import UIKit

protocol AddressBarDelegate: AnyObject {
    func addressBarDidRequestReloadOrStop(_ addressBar: AddressBar)
    func addressBarDidRequestHardReload(_ addressBar: AddressBar)
    func addressBarAudioMenuState(_ addressBar: AddressBar) -> AddressBarMenu.AudioState?
    func addressBar(
        _ addressBar: AddressBar, didSelectAudioAction action: AddressBarMenu.AudioAction)
    func addressBarAddonItems(_ addressBar: AddressBar) -> [AddressBarMenu.AddonItem]
    func addressBar(_ addressBar: AddressBar, didSelectAddon item: AddonMenuItem)
    func addressBarDidRequestFindInPage(_ addressBar: AddressBar)
    func addressBarDidRequestReader(_ addressBar: AddressBar)
    func addressBarDidRequestPageZoom(_ addressBar: AddressBar)
    func addressBarDidRequestWebsiteModeChange(_ addressBar: AddressBar)
    func addressBarDidRequestHideToolbar(_ addressBar: AddressBar)
    func addressBarDidRequestWebsiteSettings(_ addressBar: AddressBar)
    func addressBar(_ addressBar: AddressBar, didRequestBookmarkInFavorites favorites: Bool)
    func addressBarShareableURL(_ addressBar: AddressBar) -> URL?
    func addressBarTabCount(_ addressBar: AddressBar) -> Int
    func addressBarDidRequestCloseThisTab(_ addressBar: AddressBar)
    func addressBarDidRequestCloseAllTabs(_ addressBar: AddressBar)
    func addressBar(_ addressBar: AddressBar, didRequestShareLink url: URL)
}

final class AddressBar: UIView {
    private enum UX {
        static let addressBarBackgroundCornerRadius: CGFloat = 22
        static let addressBarContentHorizontalInset: CGFloat = 12
        static let addressBarButtonToTextSpacing: CGFloat = 8
        static let addressBarDismissButtonSpacing: CGFloat = 9
        static let addressBarButtonSize: CGFloat = 18
        static let addressBarHeight: CGFloat = 44
        static let addressBarLoadingProgressHeight: CGFloat = 2
        static let addressBarAutocompleteTrailingInset: CGFloat = 30
        static let addressBarTextFontSize: CGFloat = 17
        static let addressBarDismissButtonAnimationDuration: TimeInterval = 0.2
        static let addressBarAudioButtonAnimationDuration: TimeInterval = 0.18
        static let addressBarBackgroundDarkModeShadowAlpha: CGFloat = 0.3
        static let addressBarBackgroundShadowOpacity: Float = 0.18
        static let addressBarBackgroundShadowRadius: CGFloat = 14
        static let addressBarBackgroundShadowOffset = CGSize(width: 0, height: 2)
        static let borderWidth: CGFloat = 0.5
        static let keyCommandHintDuration: TimeInterval = 3
        static let keyCommandHintAnimationDuration: TimeInterval = 0.3
        static let keyCommandHintIconSize = CGSize(width: 18, height: 13)
        static let keyCommandHintIconOffset: CGFloat = -1
        static let inactiveTextMaximumLength = 512
    }

    enum EditingState: Equatable {
        case inactive
        case focused
        case composing
    }

    enum LoadingState {
        case idle
        case loading(progress: Float)
    }

    private enum AutocompleteState {
        case none
        case focusPreview
        case suggestion(committedText: String, submissionText: String)
    }

    private enum ContentState {
        case placeholder
        case page(NSAttributedString)
        case typedText
    }

    private enum LeadingButtonState: Equatable {
        case hidden
        case search
        case menu
        case disabled
    }

    private enum TrailingButtonState: Equatable {
        case hidden
        case reload
        case stop
    }

    private enum SecondaryTrailingButtonState: Equatable {
        case hidden
        case playing
        case muted
    }

    private struct RenderModel {
        let content: ContentState
        let leadingButton: LeadingButtonState
        let trailingButton: TrailingButtonState
        let secondaryTrailingButton: SecondaryTrailingButtonState
    }

    private final class PasteAndGoMenuState {
        var isAvailable = false
        var menuWasReturned = false
    }

    static let placeholderText = NSLocalizedString("Search or enter address", comment: "")
    private static let addressBarFillColor = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark ? .tertiarySystemBackground : .systemBackground
    }

    private weak var delegate: AddressBarDelegate?
    private weak var searchDelegate: AddressBarSearchDelegate?

    private var editingState: EditingState = .inactive
    private var usesAutomaticFocusLayout = false
    private var loadingState: LoadingState = .idle
    private var position: BrowserChromePosition = .bottom
    private var chromeMode: BrowserChromeMode = .phone
    private var autocompleteState: AutocompleteState = .none
    private var autocompleteDeletedText: String?
    private var trailingButtonState: TrailingButtonState = .hidden
    private var audioButtonState: SecondaryTrailingButtonState = .hidden

    private var currentText: String?
    private var currentLocationText: String?
    private var currentLocationTitle: String?
    private var canShowBarMenu = false
    private var isErrorPage = false
    private var keyCommandHint: NSAttributedString?
    private var keyCommandHintTimer: Timer?

    private var preserveAutocompleteAfterResign = false
    private var addonsMenu: UIMenu?
    private var isReaderActive = false
    private var isReaderable = false

    private var lastEditingText = ""
    private var lastEditWasDelete = false
    private(set) var usesCompactFloatingStyle = false
    private var minimizationButtonAlpha: CGFloat = 1
    private var minimizationBackgroundAlpha: CGFloat = 1

    private var textLeadingToButtonConstraint: NSLayoutConstraint!
    private var textLeadingToBackgroundConstraint: NSLayoutConstraint!
    private var textTrailingToButtonConstraint: NSLayoutConstraint!
    private var textTrailingToSecondaryButtonConstraint: NSLayoutConstraint!
    private var secondaryTrailingButtonWidthConstraint: NSLayoutConstraint!
    private var secondaryTrailingButtonToButtonConstraint: NSLayoutConstraint!
    private var secondaryTrailingButtonToBackgroundConstraint: NSLayoutConstraint!
    private var textTrailingToBackgroundConstraint: NSLayoutConstraint!
    private var labelLeadingToButtonConstraint: NSLayoutConstraint!
    private var labelLeadingToBackgroundConstraint: NSLayoutConstraint!
    private var labelTrailingToButtonConstraint: NSLayoutConstraint!
    private var labelTrailingToSecondaryButtonConstraint: NSLayoutConstraint!
    private var labelTrailingToBackgroundConstraint: NSLayoutConstraint!

    private let addressBarBackground: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .clear
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.addressBarBackgroundCornerRadius
        return view
    }()

    private let floatingGlassBackgroundView: UIVisualEffectView = {
        let view: UIVisualEffectView
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect(style: .regular)
            effect.isInteractive = true
            view = UIVisualEffectView(effect: effect)
            view.cornerConfiguration = .capsule()
            view.contentView.backgroundColor = .clear
        } else {
            view = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
            view.contentView.backgroundColor = UIColor { traitCollection in
                let backgroundColor: UIColor = traitCollection.userInterfaceStyle == .dark
                ? UIColor.secondarySystemBackground.withAlphaComponent(0.22)
                : UIColor.systemBackground.withAlphaComponent(0.32)
                return backgroundColor.resolvedColor(with: traitCollection)
            }
            view.layer.cornerCurve = .continuous
            view.layer.cornerRadius = UX.addressBarBackgroundCornerRadius
            view.clipsToBounds = true
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isUserInteractionEnabled = false
        view.isHidden = true
        return view
    }()

    private let addressBarContent: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = AddressBar.addressBarFillColor
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.addressBarBackgroundCornerRadius
        view.clipsToBounds = true
        return view
    }()

    private let addressBarBorder: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = UX.addressBarBackgroundCornerRadius
        view.layer.borderWidth = UX.borderWidth
        view.layer.borderColor = UIColor.separator.withAlphaComponent(0.2).cgColor
        return view
    }()

    private let leadingButton: AddressBarButton = {
        let button = AddressBarButton(type: .system)
        if #available(iOS 13.4, *) {
            button.isPointerInteractionEnabled = true
        }
        button.translatesAutoresizingMaskIntoConstraints = false
        button.tintColor = .secondaryLabel
        button.presentsMenuOnTouchUp = true
        button.isUserInteractionEnabled = false
        return button
    }()

    private let trailingButton: AddressBarButton = {
        let button = AddressBarButton(type: .system)
        if #available(iOS 13.4, *) {
            button.isPointerInteractionEnabled = true
        }
        button.translatesAutoresizingMaskIntoConstraints = false
        button.tintColor = .label
        button.isHidden = true
        button.isUserInteractionEnabled = false
        return button
    }()

    private let secondaryTrailingButton: AddressBarButton = {
        let button = AddressBarButton(type: .system)
        if #available(iOS 13.4, *) {
            button.isPointerInteractionEnabled = true
        }
        button.translatesAutoresizingMaskIntoConstraints = false
        button.tintColor = .systemBlue
        button.alpha = 0
        button.isUserInteractionEnabled = false
        if #available(iOS 14.0, *) {
            button.showsMenuAsPrimaryAction = true
        }
        return button
    }()

    private let textField: AddressBarTextField = {
        let field = AddressBarTextField()
        field.translatesAutoresizingMaskIntoConstraints = false
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.textAlignment = .left
        field.placeholder = AddressBar.placeholderText
        field.keyboardType = .webSearch
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.textContentType = .none
        field.returnKeyType = .go
        field.clearButtonMode = .whileEditing
        return field
    }()

    private let addressLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textAlignment = .left
        label.textColor = .label
        label.font = UIFont.systemFont(ofSize: UX.addressBarTextFontSize)
        label.lineBreakMode = .byTruncatingTail
        label.numberOfLines = 1
        label.isUserInteractionEnabled = false
        return label
    }()

    private let autocompleteLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textAlignment = .left
        label.textColor = .label
        label.font = UIFont.systemFont(ofSize: UX.addressBarTextFontSize)
        label.lineBreakMode = .byTruncatingTail
        label.numberOfLines = 1
        label.isHidden = true
        return label
    }()

    private let autocompleteButton: UIButton = {
        let button = UIButton(type: .custom)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.backgroundColor = .clear
        button.isHidden = true
        return button
    }()

    private let progressView: UIProgressView = {
        let view = UIProgressView(progressViewStyle: .default)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.progressTintColor = .label
        view.trackTintColor = .clear
        view.isHidden = true
        return view
    }()

    private let dismissButton = AddressBarDismissButton(type: .system)
    private var gestures: AddressBarGestures?

    private var backgroundTrailingFullConstraint: NSLayoutConstraint!
    private var backgroundTrailingFocusedConstraint: NSLayoutConstraint!
    private var backgroundHeightConstraint: NSLayoutConstraint!
    private var dismissWidthConstraint: NSLayoutConstraint!
    private var dismissHeightConstraint: NSLayoutConstraint!

    // MARK: - Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureAppearance()
        configureHierarchy()
        configureConstraints()
        configureTargets()
        configureObservers()
        applyState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        keyCommandHintTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    override var canBecomeFirstResponder: Bool {
        return textField.canBecomeFirstResponder
    }

    override func becomeFirstResponder() -> Bool {
        return textField.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        return textField.resignFirstResponder()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle
        else {
            return
        }
        updateBorderColor()
    }

    // MARK: - Configuration

    func configure(
        delegate: AddressBarDelegate, searchDelegate: AddressBarSearchDelegate,
        gestureDelegate: AddressBarGestureDelegate
    ) {
        self.delegate = delegate
        self.searchDelegate = searchDelegate
        textField.delegate = self
        textField.isSuggestionNavigationEnabled = { [weak self] in
            guard let self else {
                return false
            }
            return self.searchDelegate?.addressBarCanNavigateSuggestions(self) == true
        }
        textField.onMoveSuggestionSelection = { [weak self] offset in
            guard let self else {
                return
            }
            self.searchDelegate?.addressBar(self, didMoveSuggestionSelectionBy: offset)
        }
        textField.onSubmit = { [weak self] in
            guard let self else {
                return
            }
            _ = self.submitTextField()
        }
        textField.onMoveCursor = { [weak self] boundary in
            guard let self else {
                return
            }
            self.moveCursor(to: boundary)
        }
        textField.onDismissEditing = { [weak self] in
            guard let self else {
                return
            }
            self.searchDelegate?.addressBarDidTapDismiss(self)
        }
        secondaryTrailingButton.setMenuProvider { [weak self] in
            guard let self,
                let state = self.delegate?.addressBarAudioMenuState(self)
            else {
                return nil
            }
            return AddressBarMenu.makeAudioMenu(state: state) { [weak self] action in
                guard let self else { return }
                self.delegate?.addressBar(self, didSelectAudioAction: action)
            }
        }
        let gestures = AddressBarGestures(addressBar: self, delegate: gestureDelegate)
        self.gestures = gestures
        gestures.configure()
    }

    func setText(
        _ text: String?,
        locationText: String? = nil,
        locationTitle: String? = nil,
        showsBarMenu: Bool = false,
        isErrorPage: Bool = false
    ) {
        currentText = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        currentLocationText = locationText?.trimmingCharacters(in: .whitespacesAndNewlines)
        currentLocationTitle = locationTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        canShowBarMenu = showsBarMenu
        self.isErrorPage = isErrorPage
        guard editingState == .inactive else {
            applyState()
            return
        }

        let text = inactiveText
        let textChanged = (textField.text ?? "") != (text ?? "")
        if textChanged {
            textField.text = text
        }
        clearAutocomplete()
        applyState()
    }

    func updateMenu(
        url: String?,
        bookmarkState: BookmarkState?,
        usesDesktopWebsite: Bool?,
        readerMode: ReaderModeState
    ) {
        isReaderActive = readerMode.isActive
        isReaderable = readerMode.isReaderable
        addonsMenu = AddressBarMenu.makeMenu(
            selectedURL: url,
            isBookmarked: bookmarkState?.isBookmarked ?? false,
            isInFavorites: bookmarkState?.isInFavorites ?? false,
            usesDesktopWebsite: usesDesktopWebsite,
            addonItems: delegate?.addressBarAddonItems(self) ?? [],
            isReaderable: readerMode.isReaderable,
            onShowReader: { [weak self] in
                guard let self else { return }
                self.performAfterMenuDismissal { [weak self] in
                    guard let self else { return }
                    self.delegate?.addressBarDidRequestReader(self)
                }
            },
            onAddonSelected: { [weak self] item in
                guard let self else { return }
                self.delegate?.addressBar(self, didSelectAddon: item)
            },
            onFindInPage: { [weak self] in
                guard let self else { return }
                self.delegate?.addressBarDidRequestFindInPage(self)
            },
            onPageZoom: { [weak self] in
                guard let self else { return }
                self.delegate?.addressBarDidRequestPageZoom(self)
            },
            onChangeWebsiteMode: { [weak self] in
                guard let self else { return }
                self.delegate?.addressBarDidRequestWebsiteModeChange(self)
            },
            onHideToolbar: { [weak self] in
                guard let self else { return }
                self.delegate?.addressBarDidRequestHideToolbar(self)
            },
            onWebsiteSettings: { [weak self] in
                guard let self else { return }
                self.delegate?.addressBarDidRequestWebsiteSettings(self)
            },
            onBookmark: { [weak self] favorites in
                guard let self else { return }
                self.delegate?.addressBar(self, didRequestBookmarkInFavorites: favorites)
            }
        )
        applyState()
    }

    func updateAudioButton(isVisible: Bool, isMuted: Bool) {
        audioButtonState = isVisible ? (isMuted ? .muted : .playing) : .hidden
        applyState()
    }

    func setEditingState(_ state: EditingState) {
        editingState = state
        applyState()
    }

    func setPreservesAutocompleteAfterResign(_ preserve: Bool) {
        preserveAutocompleteAfterResign = preserve
        if !preserve && !textField.isFirstResponder {
            clearAutocomplete()
        }
    }

    func updateLayout(
        position: BrowserChromePosition,
        chromeMode: BrowserChromeMode,
        usesCompactFloatingStyle: Bool = false
    ) {
        self.position = position
        self.chromeMode = chromeMode
        self.usesCompactFloatingStyle = usesCompactFloatingStyle
        backgroundHeightConstraint.constant = UX.addressBarHeight
        dismissWidthConstraint.constant = UX.addressBarHeight
        dismissHeightConstraint.constant = UX.addressBarHeight
        updateBackgroundAppearance()
        applyState()
    }

    func setDismissButtonVisible(_ visible: Bool, animated: Bool) {
        let showsDismissButton = visible && !usesAutomaticFocusLayout

        backgroundTrailingFocusedConstraint.isActive = false
        backgroundTrailingFullConstraint.isActive = !showsDismissButton
        backgroundTrailingFocusedConstraint.isActive = showsDismissButton

        if showsDismissButton {
            dismissButton.isHidden = false
        }

        let animations = {
            self.dismissButton.alpha = showsDismissButton ? 1 : 0
            self.layoutIfNeeded()
        }
        let completion: (Bool) -> Void = { _ in
            if !self.backgroundTrailingFocusedConstraint.isActive {
                self.dismissButton.isHidden = true
            }
        }

        if animated {
            UIView.animate(
                withDuration: UX.addressBarDismissButtonAnimationDuration, animations: animations,
                completion: completion)
        } else {
            animations()
            completion(true)
        }
    }

    // MARK: - Keyboard Focus

    func focusForHardwareKeyboard() {
        usesAutomaticFocusLayout = true
        if textField.becomeFirstResponder() {
            setDismissButtonVisible(false, animated: true)
        } else {
            usesAutomaticFocusLayout = false
        }
    }

    func restoreEditingLayout() {
        guard usesAutomaticFocusLayout else {
            return
        }

        usesAutomaticFocusLayout = false
        setDismissButtonVisible(textField.isFirstResponder, animated: true)
    }

    // MARK: - Text And Autocomplete

    private var editingText: String? {
        return textField.text
    }

    private var inactiveText: String? {
        return currentText.map { String($0.prefix(UX.inactiveTextMaximumLength)) }
    }

    func setAutocomplete(
        displayText: NSAttributedString, committedText: String, submissionText: String
    ) {
        guard textField.isFirstResponder else {
            return
        }

        autocompleteState = .suggestion(
            committedText: committedText, submissionText: submissionText)
        autocompleteLabel.attributedText = displayText
        autocompleteLabel.isHidden = false
        updateAutocompletePresentation()
    }

    func recordEditForAutocomplete(previousText: String, currentText: String, isDelete: Bool) {
        autocompleteDeletedText =
            isDelete && previousText.count > currentText.count ? currentText : nil
    }

    func applySearchAutocomplete(query: String, result: UserDataSearchResult?, topDomain: String?) {
        guard isEditingText else {
            clearAutocomplete()
            return
        }

        let currentText = editingText ?? ""
        guard !query.isEmpty,
            currentText == query,
            autocompleteDeletedText != query
        else {
            clearAutocomplete()
            return
        }

        let autocomplete =
            result.flatMap {
                searchAutocompletePresentation(for: $0, query: query)
            }
            ?? topDomain.flatMap {
                topDomainAutocompletePresentation(for: $0, query: query)
            }
        guard let autocomplete else {
            clearAutocomplete()
            return
        }

        setAutocomplete(
            displayText: autocomplete.displayText,
            committedText: autocomplete.committedText,
            submissionText: autocomplete.submissionText
        )
    }

    func clearAutocomplete() {
        autocompleteState = .none
        autocompleteLabel.attributedText = nil
        autocompleteLabel.isHidden = true
        updateAutocompletePresentation()
    }

    var isShowingAutocomplete: Bool {
        if case .suggestion = autocompleteState { return true }
        return false
    }

    private var isShowingOverlay: Bool {
        if case .none = autocompleteState { return false }
        return true
    }

    // MARK: - Loading And Menu

    func setLoadingProgress(_ progress: Float, isLoading: Bool) {
        loadingState = isLoading ? .loading(progress: progress) : .idle
        applyState()
    }

    func performAfterMenuDismissal(_ action: @escaping () -> Void) {
        leadingButton.performAfterMenuDismissal(action)
    }

    var addressBarButton: AddressBarButton {
        return leadingButton
    }

    // MARK: - Tab Transitions

    func resetHorizontalTransition() {
        gestures?.resetHorizontalTransition()
    }

    func animateAutomaticTabTransition(
        to tab: Tab, returning: Bool = false, completion: @escaping () -> Void
    ) {
        gestures?.animateAutomaticTabTransition(
            to: tab, returning: returning, completion: completion)
    }

    var isEditingText: Bool {
        return textField.isFirstResponder
    }

    // MARK: - View Setup

    private func configureAppearance() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        clipsToBounds = false
        addressBarBackground.layer.shadowColor = UIColor.black.cgColor
        addressBarBackground.layer.shadowOpacity = backgroundShadowOpacity
        addressBarBackground.layer.shadowRadius = UX.addressBarBackgroundShadowRadius
        addressBarBackground.layer.shadowOffset = UX.addressBarBackgroundShadowOffset
        addressBarBackground.layer.masksToBounds = false
    }

    private func configureHierarchy() {
        addSubview(addressBarBackground)
        addSubview(dismissButton)
        addressBarBackground.addSubview(floatingGlassBackgroundView)
        addressBarBackground.addSubview(addressBarContent)
        addressBarContent.addSubview(leadingButton)
        addressBarContent.addSubview(secondaryTrailingButton)
        addressBarContent.addSubview(trailingButton)
        addressBarContent.addSubview(textField)
        addressBarContent.addSubview(autocompleteButton)
        addressBarContent.addSubview(addressLabel)
        addressBarContent.addSubview(autocompleteLabel)
        addressBarContent.addSubview(progressView)
        addressBarContent.addSubview(addressBarBorder)
    }

    private func configureConstraints() {
        backgroundTrailingFullConstraint = addressBarBackground.trailingAnchor.constraint(
            equalTo: trailingAnchor)
        backgroundTrailingFocusedConstraint = addressBarBackground.trailingAnchor.constraint(
            equalTo: dismissButton.leadingAnchor,
            constant: -UX.addressBarDismissButtonSpacing
        )
        backgroundHeightConstraint = addressBarBackground.heightAnchor.constraint(
            equalToConstant: UX.addressBarHeight)
        dismissWidthConstraint = dismissButton.widthAnchor.constraint(
            equalToConstant: UX.addressBarHeight)
        dismissHeightConstraint = dismissButton.heightAnchor.constraint(
            equalToConstant: UX.addressBarHeight)
        secondaryTrailingButtonWidthConstraint = secondaryTrailingButton.widthAnchor.constraint(
            equalToConstant: UX.addressBarButtonSize)
        secondaryTrailingButtonToButtonConstraint = secondaryTrailingButton.trailingAnchor
            .constraint(
                equalTo: trailingButton.leadingAnchor, constant: -UX.addressBarButtonToTextSpacing)
        secondaryTrailingButtonToBackgroundConstraint = secondaryTrailingButton.trailingAnchor
            .constraint(
                equalTo: addressBarContent.trailingAnchor,
                constant: -UX.addressBarContentHorizontalInset)

        NSLayoutConstraint.activate([
            addressBarBackground.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundTrailingFullConstraint,
            addressBarBackground.topAnchor.constraint(equalTo: topAnchor),
            addressBarBackground.bottomAnchor.constraint(equalTo: bottomAnchor),
            backgroundHeightConstraint,

            floatingGlassBackgroundView.leadingAnchor.constraint(equalTo: addressBarBackground.leadingAnchor),
            floatingGlassBackgroundView.trailingAnchor.constraint(equalTo: addressBarBackground.trailingAnchor),
            floatingGlassBackgroundView.topAnchor.constraint(equalTo: addressBarBackground.topAnchor),
            floatingGlassBackgroundView.bottomAnchor.constraint(equalTo: addressBarBackground.bottomAnchor),

            addressBarContent.leadingAnchor.constraint(equalTo: addressBarBackground.leadingAnchor),
            addressBarContent.trailingAnchor.constraint(
                equalTo: addressBarBackground.trailingAnchor),
            addressBarContent.topAnchor.constraint(equalTo: addressBarBackground.topAnchor),
            addressBarContent.bottomAnchor.constraint(equalTo: addressBarBackground.bottomAnchor),

            addressBarBorder.leadingAnchor.constraint(equalTo: addressBarContent.leadingAnchor),
            addressBarBorder.trailingAnchor.constraint(equalTo: addressBarContent.trailingAnchor),
            addressBarBorder.topAnchor.constraint(equalTo: addressBarContent.topAnchor),
            addressBarBorder.bottomAnchor.constraint(equalTo: addressBarContent.bottomAnchor),

            dismissButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            dismissButton.centerYAnchor.constraint(equalTo: addressBarBackground.centerYAnchor),
            dismissWidthConstraint,
            dismissHeightConstraint,

            leadingButton.leadingAnchor.constraint(
                equalTo: addressBarContent.leadingAnchor,
                constant: UX.addressBarContentHorizontalInset),
            leadingButton.centerYAnchor.constraint(equalTo: addressBarContent.centerYAnchor),
            leadingButton.widthAnchor.constraint(equalToConstant: UX.addressBarButtonSize),
            leadingButton.heightAnchor.constraint(equalToConstant: UX.addressBarButtonSize),

            trailingButton.trailingAnchor.constraint(
                equalTo: addressBarContent.trailingAnchor,
                constant: -UX.addressBarContentHorizontalInset),
            trailingButton.centerYAnchor.constraint(equalTo: addressBarContent.centerYAnchor),
            trailingButton.widthAnchor.constraint(equalToConstant: UX.addressBarButtonSize),
            trailingButton.heightAnchor.constraint(equalToConstant: UX.addressBarButtonSize),

            secondaryTrailingButton.centerYAnchor.constraint(
                equalTo: addressBarContent.centerYAnchor),
            secondaryTrailingButtonWidthConstraint,
            secondaryTrailingButton.heightAnchor.constraint(equalTo: trailingButton.heightAnchor),

            textField.topAnchor.constraint(equalTo: addressBarContent.topAnchor),
            textField.bottomAnchor.constraint(equalTo: addressBarContent.bottomAnchor),

            autocompleteButton.leadingAnchor.constraint(equalTo: textField.leadingAnchor),
            autocompleteButton.trailingAnchor.constraint(
                equalTo: textField.trailingAnchor, constant: -UX.addressBarAutocompleteTrailingInset
            ),
            autocompleteButton.topAnchor.constraint(equalTo: textField.topAnchor),
            autocompleteButton.bottomAnchor.constraint(equalTo: textField.bottomAnchor),

            autocompleteLabel.leadingAnchor.constraint(equalTo: textField.leadingAnchor),
            autocompleteLabel.trailingAnchor.constraint(
                equalTo: textField.trailingAnchor, constant: -UX.addressBarAutocompleteTrailingInset
            ),
            autocompleteLabel.topAnchor.constraint(equalTo: textField.topAnchor),
            autocompleteLabel.bottomAnchor.constraint(equalTo: textField.bottomAnchor),

            addressLabel.topAnchor.constraint(equalTo: addressBarContent.topAnchor),
            addressLabel.bottomAnchor.constraint(equalTo: addressBarContent.bottomAnchor),

            progressView.leadingAnchor.constraint(equalTo: addressBarContent.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: addressBarContent.trailingAnchor),
            progressView.bottomAnchor.constraint(equalTo: addressBarContent.bottomAnchor),
            progressView.heightAnchor.constraint(
                equalToConstant: UX.addressBarLoadingProgressHeight),
        ])

        textLeadingToButtonConstraint = textField.leadingAnchor.constraint(
            equalTo: leadingButton.trailingAnchor, constant: UX.addressBarButtonToTextSpacing)
        textLeadingToBackgroundConstraint = textField.leadingAnchor.constraint(
            equalTo: addressBarContent.leadingAnchor, constant: UX.addressBarContentHorizontalInset)
        textTrailingToButtonConstraint = textField.trailingAnchor.constraint(
            equalTo: trailingButton.leadingAnchor, constant: -UX.addressBarButtonToTextSpacing)
        textTrailingToSecondaryButtonConstraint = textField.trailingAnchor.constraint(
            equalTo: secondaryTrailingButton.leadingAnchor,
            constant: -UX.addressBarButtonToTextSpacing)
        textTrailingToBackgroundConstraint = textField.trailingAnchor.constraint(
            equalTo: addressBarContent.trailingAnchor,
            constant: -UX.addressBarContentHorizontalInset)
        labelLeadingToButtonConstraint = addressLabel.leadingAnchor.constraint(
            equalTo: leadingButton.trailingAnchor, constant: UX.addressBarButtonToTextSpacing)
        labelLeadingToBackgroundConstraint = addressLabel.leadingAnchor.constraint(
            equalTo: addressBarContent.leadingAnchor, constant: UX.addressBarContentHorizontalInset)
        labelTrailingToButtonConstraint = addressLabel.trailingAnchor.constraint(
            equalTo: trailingButton.leadingAnchor, constant: -UX.addressBarButtonToTextSpacing)
        labelTrailingToSecondaryButtonConstraint = addressLabel.trailingAnchor.constraint(
            equalTo: secondaryTrailingButton.leadingAnchor,
            constant: -UX.addressBarButtonToTextSpacing)
        labelTrailingToBackgroundConstraint = addressLabel.trailingAnchor.constraint(
            equalTo: addressBarContent.trailingAnchor,
            constant: -UX.addressBarContentHorizontalInset)
    }

    private func configureTargets() {
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleBarTap))
        tapGesture.cancelsTouchesInView = true
        tapGesture.delegate = self
        addGestureRecognizer(tapGesture)
        addressBarContent.addInteraction(UIContextMenuInteraction(delegate: self))
        textField.addTarget(self, action: #selector(textFieldDidChange), for: .editingChanged)
        leadingButton.addTarget(self, action: #selector(handleReaderButtonTap), for: .touchUpInside)
        leadingButton.addGestureRecognizer(
            UILongPressGestureRecognizer(
                target: self, action: #selector(handleLeadingButtonLongPress)))
        trailingButton.addTarget(
            self, action: #selector(handleTrailingButtonTap), for: .touchUpInside)
        trailingButton.addGestureRecognizer(
            UILongPressGestureRecognizer(
                target: self, action: #selector(handleTrailingButtonLongPress)))
        autocompleteButton.addTarget(
            self, action: #selector(handleOverlayButtonTap), for: .touchUpInside)
        dismissButton.addTarget(
            self, action: #selector(handleDismissButtonTap), for: .touchUpInside)
    }

    private func configureObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(showFullWebsiteAddressDidChange),
            name: .showFullWebsiteAddressDidChange,
            object: nil
        )
    }

    // MARK: - State Rendering

    private func applyState() {
        applyRenderModel(resolveRenderModel())
        applyLoadingState()
        updateBackgroundAppearance()
        setNeedsLayout()
    }

    private func applyLoadingState() {
        switch loadingState {
        case .idle:
            progressView.isHidden = true
        case .loading(let progress):
            progressView.progress = progress
            progressView.isHidden = false
        }
    }

    private func resolveRenderModel() -> RenderModel {
        let content = resolveContentState()
        let trailingButton = resolveTrailingButtonState(for: content)
        return RenderModel(
            content: content,
            leadingButton: resolveLeadingButtonState(for: content),
            trailingButton: trailingButton,
            secondaryTrailingButton: audioButtonState
        )
    }

    private func resolveContentState() -> ContentState {
        if editingState != .inactive {
            let typedText = textField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return typedText.isEmpty ? .placeholder : .typedText
        }

        if let keyCommandHint {
            return .page(keyCommandHint)
        }

        guard let displayText = displayAttributedText() else {
            return .placeholder
        }
        return .page(displayText)
    }

    private func resolveLeadingButtonState(for content: ContentState) -> LeadingButtonState {
        guard editingState == .inactive else { return .hidden }
        if isErrorPage { return .disabled }
        if isReaderActive { return .menu }
        if case .loading = loadingState { return .disabled }
        switch content {
        case .placeholder:
            return chromeMode == .phone && position == .bottom ? .search : .hidden
        case .page:
            return canShowBarMenu ? .menu : .hidden
        case .typedText:
            return .hidden
        }
    }

    private func resolveTrailingButtonState(for content: ContentState) -> TrailingButtonState {
        guard editingState == .inactive else { return .hidden }
        if case .loading = loadingState { return .stop }
        if case .page = content { return .reload }
        return .hidden
    }

    private func applyRenderModel(_ model: RenderModel) {
        applyContentState(model.content)
        applyLeadingButtonState(model.leadingButton)
        applyTrailingButtonState(model.trailingButton)
        applySecondaryTrailingButtonState(model.secondaryTrailingButton)

        let showsLeadingButton = model.leadingButton != .hidden
        let showsTrailingButton = model.trailingButton != .hidden
        let showsSecondaryTrailingButton = model.secondaryTrailingButton != .hidden

        let textTrailingConstraint: NSLayoutConstraint
        let labelTrailingConstraint: NSLayoutConstraint
        if showsSecondaryTrailingButton {
            textTrailingConstraint = textTrailingToSecondaryButtonConstraint
            labelTrailingConstraint = labelTrailingToSecondaryButtonConstraint
        } else if showsTrailingButton {
            textTrailingConstraint = textTrailingToButtonConstraint
            labelTrailingConstraint = labelTrailingToButtonConstraint
        } else {
            textTrailingConstraint = textTrailingToBackgroundConstraint
            labelTrailingConstraint = labelTrailingToBackgroundConstraint
        }

        let contentConstraints: [NSLayoutConstraint] = [
            showsTrailingButton
                ? secondaryTrailingButtonToButtonConstraint
                : secondaryTrailingButtonToBackgroundConstraint,
            showsLeadingButton ? textLeadingToButtonConstraint : textLeadingToBackgroundConstraint,
            textTrailingConstraint,
            showsLeadingButton
                ? labelLeadingToButtonConstraint : labelLeadingToBackgroundConstraint,
            labelTrailingConstraint,
        ]
        guard !contentConstraints.allSatisfy(\.isActive) else {
            return
        }

        NSLayoutConstraint.deactivate([
            secondaryTrailingButtonToButtonConstraint,
            secondaryTrailingButtonToBackgroundConstraint,
            textLeadingToButtonConstraint,
            textLeadingToBackgroundConstraint,
            textTrailingToButtonConstraint,
            textTrailingToSecondaryButtonConstraint,
            textTrailingToBackgroundConstraint,
            labelLeadingToButtonConstraint,
            labelLeadingToBackgroundConstraint,
            labelTrailingToButtonConstraint,
            labelTrailingToSecondaryButtonConstraint,
            labelTrailingToBackgroundConstraint,
        ])
        NSLayoutConstraint.activate(contentConstraints)
    }

    private func applyContentState(_ state: ContentState) {
        switch state {
        case .placeholder, .typedText:
            addressLabel.isHidden = true
            textField.isHidden = false
        case .page(let displayText):
            addressLabel.attributedText = displayText
            addressLabel.isHidden = false
            textField.isHidden = true
        }
    }

    @objc private func handleReaderButtonTap() {
        guard isReaderActive else { return }
        delegate?.addressBarDidRequestReader(self)
    }

    @objc private func handleLeadingButtonLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, !isReaderActive else { return }
        Haptics.rigid()
        guard isReaderable else { return }
        delegate?.addressBarDidRequestReader(self)
    }

    private func applyLeadingButtonState(_ state: LeadingButtonState) {
        leadingButton.isEnabled = state != .disabled
        guard state != .hidden else {
            leadingButton.isHidden = true
            leadingButton.setImage(nil, for: .normal)
            leadingButton.setMenuPreservingPresentation(nil)
            leadingButton.isUserInteractionEnabled = false
            return
        }

        leadingButton.isHidden = false
        if state == .search {
            leadingButton.tintColor = .secondaryLabel
            leadingButton.setImage(UIImage(named: "reynard.magnifyingglass"), for: .normal)
            leadingButton.setMenuPreservingPresentation(nil)
            leadingButton.isUserInteractionEnabled = false
            return
        }

        if state == .disabled {
            leadingButton.tintColor = .secondaryLabel
            leadingButton.setImage(
                UIImage(named: "reynard.list.bullet.below.rectangle"), for: .normal)
            leadingButton.setMenuPreservingPresentation(nil)
            leadingButton.isUserInteractionEnabled = false
            return
        }

        leadingButton.tintColor = .label
        leadingButton.setImage(
            UIImage(
                named: isReaderActive ? "reynard.text.page" : "reynard.list.bullet.below.rectangle"),
            for: .normal)
        leadingButton.setMenuPreservingPresentation(isReaderActive ? nil : addonsMenu)
        leadingButton.isUserInteractionEnabled = isReaderActive || addonsMenu != nil
    }

    private func applyTrailingButtonState(_ state: TrailingButtonState) {
        trailingButtonState = state
        let visible = state != .hidden
        trailingButton.isHidden = !visible
        trailingButton.isUserInteractionEnabled = visible
        guard visible else {
            return
        }
        trailingButton.setImage(
            UIImage(named: state == .stop ? "reynard.xmark" : "reynard.arrow.clockwise"),
            for: .normal)
    }

    private func applySecondaryTrailingButtonState(_ state: SecondaryTrailingButtonState) {
        let visible = state != .hidden
        secondaryTrailingButton.isUserInteractionEnabled = visible

        let alpha: CGFloat = visible ? minimizationButtonAlpha : 0
        if secondaryTrailingButton.alpha != alpha {
            UIView.animate(
                withDuration: UX.addressBarAudioButtonAnimationDuration,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.secondaryTrailingButton.alpha = alpha
            }
        }

        // prevent overlapping touch targets
        secondaryTrailingButton.horizontalTouchTargetExpansion =
            UX.addressBarButtonToTextSpacing / 2
        trailingButton.horizontalTouchTargetExpansion =
            visible ? UX.addressBarButtonToTextSpacing / 2 : nil

        guard visible else {
            return
        }
        let imageName =
            state == .muted ? "reynard.speaker.slash.fill" : "reynard.speaker.wave.2.fill"
        let image = UIImage(named: imageName)?.applyingSymbolConfiguration(
            secondaryTrailingButton.preferredSymbolConfigurationForImage(in: .normal)
                ?? UIImage.SymbolConfiguration.unspecified
        )
        if let image {
            secondaryTrailingButtonWidthConstraint.constant = max(
                UX.addressBarButtonSize,
                UX.addressBarButtonSize * image.size.width / image.size.height
            )
        }
        secondaryTrailingButton.setImage(image, for: .normal)
    }

    // MARK: - Display Content

    func toolbarTextPresentation(in view: UIView) -> (
        text: NSAttributedString, font: UIFont, frame: CGRect
    )? {
        guard !addressLabel.isHidden,
            let displayText = addressLabel.attributedText
        else {
            return nil
        }
        let font: UIFont = addressLabel.font
        let textWidth = addressLabel.sizeThatFits(
            CGSize(width: CGFloat.greatestFiniteMagnitude, height: font.lineHeight)
        ).width
        let width = min(textWidth, addressLabel.bounds.width)
        let frame = CGRect(
            x: 0,
            y: (addressLabel.bounds.height - font.lineHeight) / 2,
            width: width,
            height: font.lineHeight
        )
        return (displayText, font, addressLabel.convert(frame, to: view))
    }

    func backgroundFrame(in view: UIView) -> CGRect {
        let transform = addressBarBackground.transform
        addressBarBackground.transform = .identity
        defer { addressBarBackground.transform = transform }
        return addressBarBackground.convert(addressBarBackground.bounds, to: view)
    }

    func setSquish(scale: CGFloat, centerY: CGFloat, in view: UIView) {
        let translationY = centerY - backgroundFrame(in: view).midY
        addressBarBackground.transform = CGAffineTransform(translationX: 0, y: translationY)
            .scaledBy(x: scale, y: scale)
    }

    func setDisplayTextAlpha(_ alpha: CGFloat) {
        addressLabel.alpha = alpha
    }

    func setMinimizationAppearance(buttonAlpha: CGFloat, backgroundAlpha: CGFloat) {
        minimizationButtonAlpha = buttonAlpha
        minimizationBackgroundAlpha = backgroundAlpha

        leadingButton.alpha = buttonAlpha
        trailingButton.alpha = buttonAlpha
        secondaryTrailingButton.alpha =
            secondaryTrailingButton.isUserInteractionEnabled ? buttonAlpha : 0
        progressView.alpha = buttonAlpha

        updateBackgroundAppearance()
    }

    private func updateBackgroundAppearance() {
        if usesCompactFloatingStyle {
            floatingGlassBackgroundView.isHidden = false
            floatingGlassBackgroundView.alpha = minimizationBackgroundAlpha
            addressBarContent.backgroundColor = .clear
            if #available(iOS 26.0, *) {
                addressBarBorder.alpha = 0
            } else {
                addressBarBorder.alpha = minimizationBackgroundAlpha
            }
        } else {
            floatingGlassBackgroundView.isHidden = true
            addressBarContent.backgroundColor = AddressBar.addressBarFillColor.withAlphaComponent(
                minimizationBackgroundAlpha)
            addressBarBorder.alpha = minimizationBackgroundAlpha
        }
        addressBarBackground.layer.shadowOpacity = backgroundShadowOpacity
        updateBorderColor()
    }

    private func updateBorderColor() {
        if usesCompactFloatingStyle {
            if #unavailable(iOS 26.0) {
                let borderColor = UIColor { traitCollection in
                    traitCollection.userInterfaceStyle == .dark
                    ? UIColor.white.withAlphaComponent(0.14)
                    : UIColor.black.withAlphaComponent(0.08)
                }
                addressBarBorder.layer.borderColor = borderColor.resolvedColor(with: traitCollection).cgColor
                return
            }
        }
        addressBarBorder.layer.borderColor = UIColor.separator.withAlphaComponent(0.2).resolvedColor(with: traitCollection).cgColor
    }

    private var backgroundShadowOpacity: Float {
        if usesCompactFloatingStyle {
            if #available(iOS 26.0, *) {
                return 0
            }
        }
        return UX.addressBarBackgroundShadowOpacity * Float(minimizationBackgroundAlpha)
    }

    func showKeyCommandHint(_ command: UIKeyCommand) {
        guard editingState == .inactive else {
            return
        }

        var shortcut = ""
        for (modifier, symbol) in [
            (UIKeyModifierFlags.control, "⌃"), (.alternate, "⌥"),
            (.shift, "⇧"), (.command, "⌘"),
        ] where command.modifierFlags.contains(modifier) {
            shortcut += symbol
        }
        shortcut += command.input == "\t" ? "⇥" : command.input?.uppercased() ?? ""

        let attachment = NSTextAttachment()
        attachment.image = UIImage(named: "reynard.keyboard")?.withTintColor(.secondaryLabel)
        attachment.bounds = CGRect(
            origin: CGPoint(x: 0, y: UX.keyCommandHintIconOffset),
            size: UX.keyCommandHintIconSize
        )
        let hint = NSMutableAttributedString(
            attributedString: NSAttributedString(attachment: attachment)
        )
        hint.append(
            NSAttributedString(
                string: " "
                    + String(
                        format: NSLocalizedString(
                            "%@ again to %@…", comment: "Shortcut hint displayed in the address bar"
                        ),
                        shortcut,
                        command.title
                    ),
                attributes: [.foregroundColor: UIColor.secondaryLabel]
            ))
        keyCommandHintTimer?.invalidate()
        let timer = Timer(timeInterval: UX.keyCommandHintDuration, repeats: false) {
            [weak self] _ in
            self?.clearKeyCommandHint()
        }
        keyCommandHintTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        setKeyCommandHint(hint)
    }

    func clearKeyCommandHint() {
        keyCommandHintTimer?.invalidate()
        keyCommandHintTimer = nil
        guard keyCommandHint != nil else {
            return
        }

        setKeyCommandHint(nil)
    }

    private func setKeyCommandHint(_ hint: NSAttributedString?) {
        keyCommandHint = hint
        UIView.transition(
            with: addressLabel,
            duration: UX.keyCommandHintAnimationDuration,
            options: [.transitionCrossDissolve, .beginFromCurrentState],
            animations: {
                self.applyState()
            }
        )
    }

    private func displayAttributedText() -> NSAttributedString? {
        guard let text = inactiveText, !text.isEmpty else {
            return nil
        }

        guard !Prefs.AppearanceSettings.showsFullWebsiteAddress,
            canShowBarMenu,
            let host = locationHost()
        else {
            return NSAttributedString(
                string: text,
                attributes: [.foregroundColor: UIColor.label]
            )
        }

        let attributedText = NSMutableAttributedString(
            string: host,
            attributes: [.foregroundColor: UIColor.label]
        )
        attributedText.append(
            NSAttributedString(
                string: " / ",
                attributes: [.foregroundColor: UIColor.secondaryLabel]
            )
        )
        if let title = currentLocationTitle,
            !title.isEmpty
        {
            attributedText.append(
                NSAttributedString(
                    string: title,
                    attributes: [.foregroundColor: UIColor.secondaryLabel]
                )
            )
        }
        return attributedText
    }

    private func locationHost() -> String? {
        let sourceText = currentLocationText ?? currentText
        guard let sourceText,
            let host = URL(string: sourceText)?.host,
            !host.isEmpty
        else {
            return nil
        }
        return host
    }

    @objc
    private func showFullWebsiteAddressDidChange() {
        guard editingState == .inactive else {
            return
        }
        applyState()
    }

    // MARK: - Actions

    @objc
    private func handleBarTap() {
        restoreEditingLayout()

        if textField.isFirstResponder {
            if isShowingOverlay {
                handleOverlayTap()
            }
            return
        }

        textField.becomeFirstResponder()
    }

    @objc
    private func textFieldDidChange() {
        let previousText = lastEditingText
        clearAutocomplete()
        let currentText = textField.text ?? ""
        lastEditingText = currentText
        searchDelegate?.addressBar(
            self, didChangeText: currentText, previousText: previousText,
            isDelete: lastEditWasDelete)
        lastEditWasDelete = false
        if textField.isFirstResponder {
            applyState()
        }
    }

    @objc
    private func handleTrailingButtonTap() {
        delegate?.addressBarDidRequestReloadOrStop(self)
    }

    @objc
    private func handleTrailingButtonLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, trailingButtonState == .reload else {
            return
        }

        delegate?.addressBarDidRequestHardReload(self)
        Haptics.rigid()
    }

    @objc
    private func handleDismissButtonTap() {
        searchDelegate?.addressBarDidTapDismiss(self)
    }

    @objc
    private func handleOverlayButtonTap() {
        handleOverlayTap()
    }

    private func handleOverlayTap() {
        if !textField.isFirstResponder {
            _ = textField.becomeFirstResponder()
        }

        if isShowingAutocomplete {
            commitAutocompleteForEditing()
            return
        }

        if case .focusPreview = autocompleteState {
            clearFocusPreview()
            selectAllText()
        }
    }

    private func moveCursor(to boundary: AddressBarTextField.CursorBoundary) {
        switch autocompleteState {
        case .focusPreview:
            clearFocusPreview()
            restoreCaret(to: boundary)
        case .suggestion:
            switch boundary {
            case .start:
                clearAutocomplete()
                restoreCaretToEnd()
            case .end:
                commitAutocompleteForEditing()
            }
        case .none:
            break
        }
    }

    // MARK: - Autocomplete Presentation

    private func commitAutocompleteForEditing() {
        guard case .suggestion(let committedText, _) = autocompleteState else {
            return
        }
        clearAutocomplete()
        textField.text = committedText
        lastEditingText = committedText
        restoreCaretToEnd()
    }

    private func showFocusPreview() {
        guard let text = textField.text?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else {
            return
        }

        let attributedText = NSAttributedString(
            string: text,
            attributes: [
                .foregroundColor: UIColor.label,
                .backgroundColor: UIColor.systemGray4,
            ]
        )
        autocompleteLabel.attributedText = attributedText
        autocompleteLabel.isHidden = false
        autocompleteState = .focusPreview
        updateAutocompletePresentation()
    }

    private func searchAutocompletePresentation(
        for result: UserDataSearchResult,
        query: String
    ) -> (displayText: NSAttributedString, committedText: String, submissionText: String)? {
        let title = result.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let strippedURL = URLUtils.strippedURLString(
            result.url.absoluteString, trimsTrailingSlash: true)
        let queryAttributes: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor.label]
        let completionAttributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.label,
            .backgroundColor: UIColor.systemGray4,
        ]
        let suffixAttributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.systemBlue,
            .backgroundColor: UIColor.systemGray4,
        ]

        if title.hasPrefix(query) {
            let attributed = NSMutableAttributedString(
                string: String(title.prefix(query.count)),
                attributes: queryAttributes
            )
            let completion = String(title.dropFirst(query.count))
            if !completion.isEmpty {
                attributed.append(
                    NSAttributedString(string: completion, attributes: completionAttributes))
            }
            attributed.append(
                NSAttributedString(string: " — \(strippedURL)", attributes: suffixAttributes))
            return (attributed, strippedURL, result.url.absoluteString)
        }

        let strippedQuery = URLUtils.normalizedURLMatchString(from: query)
        let strippedURLMatchValue = URLUtils.normalizedURLMatchString(
            from: result.url.absoluteString)
        guard !strippedQuery.isEmpty else {
            return nil
        }

        let completedURL: String
        if strippedURLMatchValue.hasPrefix(strippedQuery) {
            completedURL =
                URLUtils.autocompleteURLString(for: query, url: result.url) ?? strippedURL
        } else if let matchedDomain = URLUtils.domainCompletion(for: strippedQuery, url: result.url)
        {
            completedURL = matchedDomain
        } else {
            return nil
        }

        let attributed = NSMutableAttributedString(
            string: query,
            attributes: queryAttributes
        )
        let completion = String(completedURL.dropFirst(query.count))
        if !completion.isEmpty {
            attributed.append(
                NSAttributedString(string: completion, attributes: completionAttributes))
        }
        attributed.append(NSAttributedString(string: " — \(title)", attributes: suffixAttributes))
        return (attributed, completedURL, result.url.absoluteString)
    }

    private func topDomainAutocompletePresentation(
        for domain: String,
        query: String
    ) -> (displayText: NSAttributedString, committedText: String, submissionText: String)? {
        guard domain.range(of: query, options: [.anchored, .caseInsensitive]) != nil else {
            return nil
        }

        let attributed = NSMutableAttributedString(
            string: query,
            attributes: [.foregroundColor: UIColor.label]
        )
        attributed.append(
            NSAttributedString(
                string: String(domain.dropFirst(query.count)),
                attributes: [
                    .foregroundColor: UIColor.label,
                    .backgroundColor: UIColor.systemGray4,
                ]
            ))
        return (attributed, domain, domain)
    }

    private func clearFocusPreview() {
        autocompleteState = .none
        autocompleteLabel.attributedText = nil
        autocompleteLabel.isHidden = true
        updateAutocompletePresentation()
    }

    private func updateAutocompletePresentation() {
        textField.isAutocompleteActive = isShowingOverlay
        if case .focusPreview = autocompleteState {
            textField.isFocusPreviewActive = true
        } else {
            textField.isFocusPreviewActive = false
        }
        textField.textColor = isShowingOverlay ? .clear : .label
        textField.tintColor = isShowingOverlay ? .clear : tintColor
        autocompleteButton.isHidden = !isShowingOverlay
    }

    private func restoreCaretToEnd() {
        restoreCaret(to: .end)
    }

    private func restoreCaret(to boundary: AddressBarTextField.CursorBoundary) {
        let position: UITextPosition
        switch boundary {
        case .start:
            position = textField.beginningOfDocument
        case .end:
            position = textField.endOfDocument
        }
        textField.selectedTextRange = textField.textRange(from: position, to: position)
    }

    private func selectAllText() {
        let start = textField.beginningOfDocument
        let end = textField.endOfDocument
        textField.selectedTextRange = textField.textRange(from: start, to: end)
    }
}

// MARK: - UIContextMenuInteractionDelegate

extension AddressBar: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard editingState == .inactive else {
            return nil
        }

        let trailingButtonLocation = trailingButton.convert(location, from: interaction.view)
        if trailingButtonState == .reload,
            trailingButton.point(inside: trailingButtonLocation, with: nil)
        {
            return nil
        }

        let leadingButtonLocation = leadingButton.convert(location, from: interaction.view)
        if leadingButton.point(inside: leadingButtonLocation, with: nil) {
            return nil
        }

        let url = delegate?.addressBarShareableURL(self)
        let menuState = PasteAndGoMenuState()
        if #available(iOS 14.0, *) {
            detectPasteAndGoAvailability { [weak self, weak interaction] isAvailable in
                menuState.isAvailable = isAvailable
                guard isAvailable, menuState.menuWasReturned else {
                    return
                }

                interaction?.updateVisibleMenu { [weak self] visibleMenu in
                    self?.makeContextMenu(
                        for: url,
                        includesPasteAndGo: true
                    ) ?? visibleMenu
                }
            }
        }

        return UIContextMenuConfiguration(identifier: url.map { $0 as NSURL }, previewProvider: nil)
        { [weak self] _ in
            menuState.menuWasReturned = true
            guard let self else {
                return nil
            }
            return self.makeContextMenu(
                for: url,
                includesPasteAndGo: menuState.isAvailable
            )
        }
    }

    private func makeContextMenu(
        for url: URL?,
        includesPasteAndGo: Bool
    ) -> UIMenu {
        var children: [UIMenuElement] = []
        if includesPasteAndGo {
            children.append(
                UIAction(
                    title: NSLocalizedString("Paste and Go", comment: ""),
                    image: UIImage(named: "reynard.document.on.clipboard")
                ) { [weak self] _ in
                    guard let text = UIPasteboard.general.string else {
                        return
                    }
                    self?.searchDelegate?.addressBarDidSubmit(text)
                })
        }

        if let url {
            children.append(
                UIAction(
                    title: NSLocalizedString("Copy Link", comment: ""),
                    image: UIImage(named: "reynard.document.on.document")
                ) { _ in
                    UIPasteboard.general.string = url.absoluteString
                })
            children.append(
                UIAction(
                    title: NSLocalizedString("Share Link", comment: ""),
                    image: UIImage(named: "reynard.square.and.arrow.up")
                ) { [weak self] _ in
                    guard let self else {
                        return
                    }
                    self.delegate?.addressBar(
                        self,
                        didRequestShareLink: url
                    )
                })
        }

        let tabCount = delegate?.addressBarTabCount(self) ?? 0
        let closeTabAction = UIAction(
            title: NSLocalizedString("Close This Tab", comment: ""),
            image: UIImage(named: "reynard.xmark"),
            attributes: .destructive
        ) { [weak self] _ in
            guard let self else {
                return
            }
            self.delegate?.addressBarDidRequestCloseThisTab(self)
        }
        var closeTabActions: [UIMenuElement] = [closeTabAction]
        if tabCount > 1 {
            closeTabActions.insert(
                UIAction(
                    title: String.localizedStringWithFormat(
                        NSLocalizedString("Close %d Tabs", comment: "Tab count"),
                        tabCount
                    ),
                    image: UIImage(named: "reynard.xmark"),
                    attributes: .destructive
                ) { [weak self] _ in
                    guard let self else {
                        return
                    }
                    self.delegate?.addressBarDidRequestCloseAllTabs(self)
                }, at: 0)
        }

        if children.isEmpty {
            children.append(contentsOf: closeTabActions)
        } else {
            children.append(UIMenu(title: "", options: .displayInline, children: closeTabActions))
        }
        return UIMenu(title: "", children: children)
    }

    @available(iOS 14.0, *)
    private func detectPasteAndGoAvailability(completion: @escaping (Bool) -> Void) {
        UIPasteboard.general.detectPatterns(for: [.probableWebURL, .probableWebSearch]) { result in
            let isAvailable: Bool
            switch result {
            case .success(let patterns):
                isAvailable = !patterns.isEmpty
            case .failure:
                isAvailable = false
            }
            DispatchQueue.main.async {
                completion(isAvailable)
            }
        }
    }
}

// MARK: - UITextFieldDelegate

extension AddressBar: UITextFieldDelegate {
    func textField(
        _ textField: UITextField,
        shouldChangeCharactersIn range: NSRange,
        replacementString string: String
    ) -> Bool {
        restoreEditingLayout()

        if case .focusPreview = autocompleteState {
            clearFocusPreview()
            let previousText = lastEditingText
            if string.isEmpty {
                self.textField.text = ""
                lastEditWasDelete = true
            } else {
                self.textField.text = string
                lastEditWasDelete = false
            }
            let currentText = self.textField.text ?? ""
            lastEditingText = currentText
            searchDelegate?.addressBar(
                self, didChangeText: currentText, previousText: previousText,
                isDelete: lastEditWasDelete)
            lastEditWasDelete = false
            if self.textField.isFirstResponder {
                applyState()
            }
            return false
        }

        guard isShowingAutocomplete,
            string.isEmpty,
            range.length > 0
        else {
            lastEditWasDelete = string.isEmpty && range.length > 0
            return true
        }

        clearAutocomplete()
        restoreCaretToEnd()
        lastEditWasDelete = true
        return false
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        return submitTextField()
    }

    private func submitTextField() -> Bool {
        if searchDelegate?.addressBarDidRequestSubmitSelectedSuggestion(self) == true {
            return true
        }
        let searchText: String?
        if case .suggestion(_, let submissionText) = autocompleteState {
            searchText = submissionText
        } else {
            searchText = textField.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let searchText, !searchText.isEmpty else {
            return false
        }

        searchDelegate?.addressBarDidSubmit(searchText)
        return true
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        clearKeyCommandHint()
        editingState = .focused
        if let currentText,
            !currentText.isEmpty
        {
            textField.text = currentText
        }
        lastEditingText = textField.text ?? ""
        let preservesAutocomplete = preserveAutocompleteAfterResign && isShowingAutocomplete
        preserveAutocompleteAfterResign = false
        if !preservesAutocomplete {
            clearAutocomplete()
        } else {
            updateAutocompletePresentation()
        }
        applyState()
        searchDelegate?.addressBarDidBeginEditing(self)
        if !preservesAutocomplete {
            showFocusPreview()
        }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        usesAutomaticFocusLayout = false

        if editingState != .composing {
            editingState = .inactive
        }
        if !preserveAutocompleteAfterResign {
            clearAutocomplete()
        } else {
            updateAutocompletePresentation()
        }
        currentText = textField.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        currentLocationText = nil
        currentLocationTitle = nil
        canShowBarMenu = false
        applyState()
        searchDelegate?.addressBarDidEndEditing(self)
    }
}

// MARK: - UIGestureRecognizerDelegate

extension AddressBar: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch)
        -> Bool
    {
        if touch.view?.isDescendant(of: leadingButton) == true {
            return false
        }

        if touch.view?.isDescendant(of: trailingButton) == true {
            return false
        }

        if touch.view?.isDescendant(of: secondaryTrailingButton) == true {
            return false
        }

        if touch.view?.isDescendant(of: textField) == true {
            restoreEditingLayout()
            return false
        }

        return true
    }
}
