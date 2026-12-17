//
//  DownloadsCoordinator.swift
//  Reynard
//
//  Created by Minh Ton on 16/6/26.
//

import GeckoView
import UIKit

protocol DownloadsCoordinatorDelegate: AnyObject {
    var downloadsShouldRefreshLayoutForStoreChange: Bool { get }
    var downloadsConfirmationWindow: UIWindow? { get }
    
    func downloadsCoordinator(_ coordinator: DownloadsCoordinator, didUpdate summary: DownloadStoreSummary)
    func downloadsCoordinatorDidRequestLayoutRefresh(_ coordinator: DownloadsCoordinator)
    func downloadsCoordinatorDidFinishLastDownload(_ coordinator: DownloadsCoordinator)
}

final class DownloadsCoordinator {
    private struct ConfirmationRequest {
        let fileName: String
        let existingFileURL: URL?
        weak var tab: Tab?
        let pageURL: String?
        let completion: (Bool) -> Void
    }
    
    private weak var delegate: DownloadsCoordinatorDelegate?
    private let initiatorID = UUID()
    private var confirmationQueue: [ConfirmationRequest] = []
    private var confirmationWindow: UIWindow?
    private var storeObserver: NSObjectProtocol?
    private var lastDownloadObserver: NSObjectProtocol?
    
    init(delegate: DownloadsCoordinatorDelegate) {
        self.delegate = delegate
    }
    
    deinit {
        if let storeObserver {
            NotificationCenter.default.removeObserver(storeObserver)
        }
        if let lastDownloadObserver {
            NotificationCenter.default.removeObserver(lastDownloadObserver)
        }
    }
    
    func startObservingStore() {
        guard storeObserver == nil else {
            return
        }
        
        storeObserver = NotificationCenter.default.addObserver(
            forName: .downloadStoreDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncToolbarButtonState()
        }
        
        lastDownloadObserver = NotificationCenter.default.addObserver(
            forName: .downloadStoreDidFinishLastDownload,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else {
                return
            }
            self.delegate?.downloadsCoordinatorDidFinishLastDownload(self)
        }
    }
    
    func syncToolbarButtonState() {
        let summary = DownloadManager.shared.summary(for: initiatorID)
        delegate?.downloadsCoordinator(self, didUpdate: summary)
        if delegate?.downloadsShouldRefreshLayoutForStoreChange == true {
            delegate?.downloadsCoordinatorDidRequestLayoutRefresh(self)
        }
    }
    
    // MARK: - Download Confirmation
    
    func process(_ response: WebResponse, for tab: Tab) {
        guard let sourceURL = URL(string: response.uri) else {
            response.body?.close()
            return
        }
        
        let isPrivate = tab.isPrivate
        let fileName = DownloadStore.shared.resolvedFileName(
            suggestedFileName: response.suggestedFileName,
            sourceURL: sourceURL,
            mimeType: response.mimeType
        )
        guard !response.skipConfirmation else {
            startDownload(response, fileName: fileName, isPrivate: isPrivate)
            return
        }
        
        let existingFileURL = DownloadStore.shared.existingFileURL(for: response.uri, etag: response.header("ETag"))
        queueConfirmation(
            ConfirmationRequest(
                fileName: fileName,
                existingFileURL: existingFileURL,
                tab: tab,
                pageURL: tab.url
            ) { [weak self] shouldStart in
                guard shouldStart else {
                    response.body?.close()
                    return
                }
                self?.startDownload(response, fileName: fileName, isPrivate: isPrivate)
            }
        )
    }
    
    func confirmWebExtensionDownload(_ options: [String: Any?]) async -> DownloadManager.WebExtensionDownloadItem? {
        guard let urlString = options["url"] as? String,
              let sourceURL = URL(string: urlString) else {
            return nil
        }
        
        let mimeType = options["mimeType"] as? String
        let fileName = DownloadStore.shared.resolvedFileName(
            suggestedFileName: options["filename"] as? String,
            sourceURL: sourceURL,
            mimeType: mimeType
        )
        return await withCheckedContinuation { continuation in
            queueConfirmation(
                ConfirmationRequest(
                    fileName: fileName,
                    existingFileURL: nil,
                    tab: nil,
                    pageURL: nil
                ) { [initiatorID] shouldStart in
                    guard shouldStart else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: DownloadManager.shared.beginWebExtensionDownload(
                        initiatorID: initiatorID,
                        sourceURL: sourceURL,
                        fileName: fileName,
                        mimeType: mimeType
                    ))
                }
            )
        }
    }
    
    func cancelConfirmations(for tab: Tab) {
        let tabOrigin = tab.url.flatMap { URL(string: $0) }.flatMap { URLUtils.httpOriginString(for: $0) }
        let isStale: (ConfirmationRequest) -> Bool = { request in
            guard request.tab === tab,
                  let pageURL = request.pageURL else {
                return false
            }
            
            let pageOrigin = URL(string: pageURL).flatMap { URLUtils.httpOriginString(for: $0) }
            return pageOrigin == nil || pageOrigin != tabOrigin
        }
        
        let staleRequests = confirmationQueue.filter(isStale)
        guard !staleRequests.isEmpty else {
            return
        }
        
        if let presentedRequest = confirmationQueue.first,
           confirmationWindow != nil,
           isStale(presentedRequest) {
            confirmationWindow?.isHidden = true
            confirmationWindow = nil
        }
        
        confirmationQueue.removeAll(where: isStale)
        staleRequests.forEach { $0.completion(false) }
        presentNextConfirmationAlertIfNeeded()
    }
    
    private func startDownload(_ response: WebResponse, fileName: String, isPrivate: Bool) {
        guard let contentLength = response.contentLength,
              let availableCapacity = DownloadStore.shared.availableCapacity,
              contentLength > availableCapacity else {
            DownloadManager.shared.startDownload(response, fileName: fileName, isPrivate: isPrivate, initiatorID: initiatorID)
            return
        }
        
        response.body?.close()
        AlertPresenter.show(
            title: NSLocalizedString("Not Enough Storage", comment: ""),
            message: String(format: NSLocalizedString("\"%@\" can’t be downloaded because there isn’t enough storage available.", comment: "File name"), fileName),
            in: delegate?.downloadsConfirmationWindow
        )
    }
    
    private func queueConfirmation(_ request: ConfirmationRequest) {
        confirmationQueue.append(request)
        presentNextConfirmationAlertIfNeeded()
    }
    
    private func presentNextConfirmationAlertIfNeeded() {
        guard confirmationWindow == nil,
              let request = confirmationQueue.first,
              let window = makeConfirmationWindow() else {
            return
        }
        
        confirmationWindow = window
        guard let existingFileURL = request.existingFileURL else {
            AlertPresenter.show(
                title: String(format: NSLocalizedString("Do you want to download \"%@\"?", comment: "File name"), request.fileName),
                message: nil,
                in: window,
                buttons: [
                    AlertPresenter.Button(title: NSLocalizedString("Cancel", comment: ""), style: .cancel) { [weak self] in
                        self?.resolveConfirmation(shouldStartDownload: false)
                    },
                    AlertPresenter.Button(title: NSLocalizedString("Download", comment: "")) { [weak self] in
                        Haptics.success()
                        self?.resolveConfirmation(shouldStartDownload: true)
                    },
                ]
            )
            return
        }
        
        AlertPresenter.show(
            title: NSLocalizedString("Download Again?", comment: ""),
            message: String(format: NSLocalizedString("\"%@\" has already been downloaded.", comment: "File name"), existingFileURL.lastPathComponent),
            in: window,
            buttons: [
                AlertPresenter.Button(title: NSLocalizedString("Download Again", comment: "")) { [weak self] in
                    Haptics.success()
                    self?.resolveConfirmation(shouldStartDownload: true)
                },
                AlertPresenter.Button(title: NSLocalizedString("Show in Files", comment: "")) { [weak self] in
                    LibrarySharedUtils.revealInFiles(existingFileURL)
                    self?.resolveConfirmation(shouldStartDownload: false)
                },
                AlertPresenter.Button(title: NSLocalizedString("Cancel", comment: ""), style: .cancel) { [weak self] in
                    self?.resolveConfirmation(shouldStartDownload: false)
                },
            ]
        )
    }
    
    private func makeConfirmationWindow() -> UIWindow? {
        guard let browserWindow = delegate?.downloadsConfirmationWindow,
              let windowScene = browserWindow.windowScene else {
            return nil
        }
        
        let window = UIWindow(windowScene: windowScene)
        window.windowLevel = .alert
        window.overrideUserInterfaceStyle = browserWindow.overrideUserInterfaceStyle
        window.tintColor = browserWindow.tintColor
        window.rootViewController = UIViewController()
        window.isHidden = false
        return window
    }
    
    private func resolveConfirmation(shouldStartDownload: Bool) {
        confirmationWindow?.isHidden = true
        confirmationWindow = nil
        
        guard !confirmationQueue.isEmpty else {
            return
        }
        
        let request = confirmationQueue.removeFirst()
        request.completion(shouldStartDownload)
        
        DispatchQueue.main.async { [weak self] in
            self?.presentNextConfirmationAlertIfNeeded()
        }
    }
}
