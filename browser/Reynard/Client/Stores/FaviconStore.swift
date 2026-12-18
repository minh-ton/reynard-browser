//
//  FaviconStore.swift
//  Reynard
//
//  Created by Minh Ton on 23/4/26.
//

import CryptoKit
import Darwin
import Foundation
import ObjectiveC.runtime
import SQLite3
import UIKit

final class FaviconStore {
    private typealias TransparencyAnalysisFunction = @convention(c) (AnyObject, Selector) -> Int
    
    struct FaviconPresentation {
        let image: UIImage
        let shouldInset: Bool
    }
    
    static let shared = FaviconStore()
    static let siteIconSize: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 76 : 60
    
    private static let databaseName = "Favicons"
    private static let imageFilePrefix = "img-"
    private static let maxHTMLBytes = 768 * 1024
    private static let maxImageBytes = 2 * 1024 * 1024
    private static let maxRedirectDepth = 3
    private static let minimumTouchIconSideLength = 57
    private static let defaultMaximumIconSize: CGFloat = 72
    private static let successfulRequestInterval: TimeInterval = 4 * 24 * 60 * 60
    private static let failedResponseRequestInterval: TimeInterval = 7 * 24 * 60 * 60
    private static let interruptedRequestInterval: TimeInterval = 60 * 60
    private static let safariSharedUIFramework = dlopen(
        "/System/Library/PrivateFrameworks/SafariSharedUI.framework/SafariSharedUI",
        RTLD_LAZY
    )
    private static let transparencyAnalysisSelector = NSSelectorFromString("safari_transparencyAnalysisResult")
    
    private struct StorageURLs {
        let directoryURL: URL
        let databaseURL: URL
    }
    
    private struct SiteAssociation {
        let scopeKey: String
        let imageKey: String
    }
    
    private struct HTMLDocument {
        let html: String
        let url: URL
    }
    
    private enum IconKind {
        case favicon
        case touch
        case touchPrecomposed
        
        var isTouchIcon: Bool {
            return self != .favicon
        }
    }
    
    private struct IconCandidate {
        let url: URL
        let kind: IconKind
        let declaredSize: Int
        let documentOrder: Int
    }
    
    private struct FetchCandidate {
        let url: URL
        let requiresTouchIconSize: Bool
    }
    
    private struct ManifestIcon {
        let url: URL
        let declaredSize: Int
        let purposes: Set<String>
        let documentOrder: Int
    }
    
    private struct RemoteImage {
        let image: UIImage
        let data: Data
        let url: URL
    }
    
    private struct CachedIcon {
        let image: UIImage
        let transparencyAnalysisResult: Int
    }
    
    private struct FetchRecord {
        let lastRequestDate: Date
        let lastRequestWasInUserLoadedWebpage: Bool
        let requestDidSucceed: Bool
        let lastResponseStatusCode: Int
        let higherPriorityIconDownloadFailedDueToNetworkError: Bool
    }
    
    private struct FetchResult {
        let icon: CachedIcon?
        let requestDidSucceed: Bool
        let statusCode: Int
        let higherPriorityIconDownloadFailedDueToNetworkError: Bool
    }
    
    private struct CandidateFetchResult {
        let icon: CachedIcon?
        let lastStatusCode: Int
        let higherPriorityIconDownloadFailedDueToNetworkError: Bool
    }
    
    private enum NetworkResponse {
        case success(Data, URLResponse)
        case failure(statusCode: Int)
        case networkError
    }
    
    private enum RemoteImageResult {
        case success(RemoteImage, statusCode: Int)
        case failure(statusCode: Int)
        case networkError
    }
    
    private let fileManager: FileManager
    private let storage: StorageURLs
    private let stateQueue = DispatchQueue(label: "com.minh-ton.Reynard.FaviconStore.Queue", qos: .userInitiated)
    private let diskQueue = DispatchQueue(label: "com.minh-ton.Reynard.FaviconStore.DiskQueue", qos: .utility)
    private var database: OpaquePointer?
    private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private let maximumScreenScale: CGFloat
    
    private let memoryLock = NSLock()
    private var isMemoryCacheLoaded = false
    private var associations: [String: String] = [:]
    private var storedTransparencyAnalysisResults: [String: Int] = [:]
    private var icons: [String: CachedIcon] = [:]
    private var missingImageKeys: Set<String> = []
    private var fetchRecords: [String: FetchRecord] = [:]
    private var pendingIconLoads: [String: [(CachedIcon?) -> Void]] = [:]
    
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 10
        return URLSession(configuration: configuration)
    }()
    private lazy var metadataUserAgent: String = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let operatingSystemVersion = "\(version.majorVersion)_\(version.minorVersion)"
        let safariVersion = "\(version.majorVersion).\(version.minorVersion)"
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad; CPU OS" : "iPhone; CPU iPhone OS"
        return "Mozilla/5.0 (\(device) \(operatingSystemVersion) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safariVersion) Mobile/15E148 Safari/604.1"
    }()
    
    private lazy var linkTagExpression = try! NSRegularExpression(
        pattern: "(?is)<link\\b[^>]*>",
        options: []
    )
    private lazy var metaTagExpression = try! NSRegularExpression(
        pattern: "(?is)<meta\\b[^>]*>",
        options: []
    )
    private lazy var attributeExpression = try! NSRegularExpression(
        pattern: "(?is)([A-Za-z_:][-A-Za-z0-9_:.]*)\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s>]+))",
        options: []
    )
    
    private var activeRequests: [String: Task<CachedIcon?, Never>] = [:]
    private var requestedIconSizes: [String: CGFloat] = [:]
    private var hostsWithActiveUserLoadedWebpageFetches: Set<String> = []
    
    // MARK: - Lifecycle
    
    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        maximumScreenScale = UIScreen.main.scale
        
        guard let applicationSupportDirectoryURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            fatalError("Application Support directory is unavailable")
        }
        
        let directoryURL = applicationSupportDirectoryURL
            .appendingPathComponent("AppData", isDirectory: true)
            .appendingPathComponent("Favicons", isDirectory: true)
        
        self.storage = StorageURLs(
            directoryURL: directoryURL,
            databaseURL: directoryURL.appendingPathComponent(Self.databaseName, isDirectory: false)
        )
        
        stateQueue.async {
            self.prepareStorageLocked()
            self.openDatabaseLocked()
            self.configureDatabaseLocked()
            self.createSchemaLocked()
            self.deleteUnassociatedImagesLocked()
            self.loadMemoryCacheLocked()
        }
    }
    
    deinit {
        stateQueue.sync {
            guard let database else {
                return
            }
            
            sqlite3_close(database)
            self.database = nil
        }
    }
    
    // MARK: - Favicons
    
    func cachedFavicon(for pageURL: URL) -> UIImage? {
        return cachedIcon(for: pageURL)?.image
    }
    
    func cachedFavicon(for pageURLString: String?) -> UIImage? {
        guard let pageURL = URLUtils.webURL(from: pageURLString) else {
            return nil
        }
        
        return cachedFavicon(for: pageURL)
    }
    
    func loadCachedFavicon(for pageURLString: String?, completion: @escaping (UIImage?) -> Void) {
        guard let pageURL = URLUtils.webURL(from: pageURLString) else {
            completion(nil)
            return
        }
        
        Task {
            completion(await self.storedIcon(for: pageURL)?.image)
        }
    }
    
    func cachedFaviconPresentation(for pageURL: URL) -> FaviconPresentation? {
        return cachedIcon(for: pageURL).map { Self.presentation(for: $0) }
    }
    
    func faviconPresentation(for pageURL: URL, maximumIconSize: CGFloat) async -> FaviconPresentation? {
        return await icon(for: pageURL, inUserLoadedWebpage: false, maximumIconSize: maximumIconSize)
            .map { Self.presentation(for: $0) }
    }
    
    func favicon(for pageURL: URL) async -> UIImage? {
        return await icon(for: pageURL, inUserLoadedWebpage: false)?.image
    }
    
    func favicon(forLoadedPageURL pageURL: URL) async -> UIImage? {
        return await icon(for: pageURL, inUserLoadedWebpage: true)?.image
    }
    
    func favicon(forLoadedPageURL pageURL: URL, webAppManifest: Any) async -> UIImage? {
        let manifestCandidates = manifestIconURLs(from: webAppManifest, baseURL: pageURL).map {
            FetchCandidate(url: $0, requiresTouchIconSize: true)
        }
        return await icon(for: pageURL, inUserLoadedWebpage: true, manifestCandidates: manifestCandidates)?.image
    }
    
    func preloadFavicons(for pageURLs: [URL]) {
        for pageURL in pageURLs {
            Task(priority: .background) {
                _ = await self.icon(
                    for: pageURL,
                    inUserLoadedWebpage: false,
                    maximumIconSize: Self.siteIconSize,
                    priority: .background
                )
            }
        }
    }
    
    func clearCache() {
        activeRequests.values.forEach { $0.cancel() }
        activeRequests.removeAll()
        requestedIconSizes.removeAll()
        hostsWithActiveUserLoadedWebpageFetches.removeAll()
        
        memoryLock.lock()
        associations.removeAll()
        storedTransparencyAnalysisResults.removeAll()
        icons.removeAll()
        missingImageKeys.removeAll()
        fetchRecords.removeAll()
        memoryLock.unlock()
        
        stateQueue.async {
            let imageKeys = self.fetchImageKeysLocked()
            _ = self.executeLocked(
                """
                DELETE FROM favicon_associations;
                DELETE FROM favicon_sources;
                DELETE FROM favicon_images;
                DELETE FROM favicon_fetch_records;
                """
            )
            
            for imageKey in imageKeys {
                let imageURL = self.imageFileURL(for: imageKey)
                if self.fileManager.fileExists(atPath: imageURL.path) {
                    try? self.fileManager.removeItem(at: imageURL)
                }
            }
        }
    }
    
    private func icon(
        for pageURL: URL,
        inUserLoadedWebpage: Bool,
        maximumIconSize: CGFloat? = nil,
        manifestCandidates: [FetchCandidate] = [],
        priority: TaskPriority = .utility
    ) async -> CachedIcon? {
        guard URLUtils.isWebURL(pageURL),
              let host = URLUtils.normalizedHost(pageURL.host) else {
            return nil
        }
        
        let storedIcon = await storedIcon(for: pageURL)
        let requestKey = requestScopeKey(for: pageURL)
        if let activeRequest = activeRequests[requestKey] {
            addRequestedIconSize(maximumIconSize, for: requestKey)
            return await activeRequest.value ?? storedIcon
        }
        
        let hasActiveUserLoadedWebpageFetch = !inUserLoadedWebpage && hostsWithActiveUserLoadedWebpageFetches.contains(host)
        guard !hasActiveUserLoadedWebpageFetch,
              shouldRequestIcon(forHost: host, inUserLoadedWebpage: inUserLoadedWebpage, hasStoredIcon: storedIcon != nil) else {
            return storedIcon
        }
        
        addRequestedIconSize(maximumIconSize, for: requestKey)
        if inUserLoadedWebpage {
            hostsWithActiveUserLoadedWebpageFetches.insert(host)
        }
        
        let task = Task<CachedIcon?, Never>(priority: priority) { [weak self] in
            guard let self else {
                return nil
            }
            
            let result = await self.fetchAndCacheFavicon(
                for: pageURL,
                inUserLoadedWebpage: inUserLoadedWebpage,
                manifestCandidates: manifestCandidates,
                requestKey: requestKey
            )
            self.recordFetch(result, forHost: host, inUserLoadedWebpage: inUserLoadedWebpage)
            self.activeRequests[requestKey] = nil
            self.requestedIconSizes[requestKey] = nil
            if inUserLoadedWebpage {
                self.hostsWithActiveUserLoadedWebpageFetches.remove(host)
            }
            return result.icon
        }
        
        activeRequests[requestKey] = task
        return await task.value ?? storedIcon
    }
    
    private func addRequestedIconSize(_ maximumIconSize: CGFloat?, for requestKey: String) {
        guard let maximumIconSize else {
            return
        }
        
        requestedIconSizes[requestKey] = max(requestedIconSizes[requestKey] ?? 0, maximumIconSize)
    }
    
    private static func presentation(for icon: CachedIcon) -> FaviconPresentation {
        return FaviconPresentation(
            image: icon.image,
            shouldInset: shouldInsetIcon(forTransparencyAnalysisResult: icon.transparencyAnalysisResult)
        )
    }
    
    // MARK: - Memory Cache
    
    private func cachedIcon(for pageURL: URL) -> CachedIcon? {
        guard let association = memoryAssociation(for: pageURL) else {
            return nil
        }
        
        memoryLock.lock()
        let icon = icons[association.imageKey]
        memoryLock.unlock()
        
        if icon == nil {
            loadIcon(forImageKey: association.imageKey, host: URLUtils.normalizedHost(pageURL.host)) { _ in }
        }
        
        return icon
    }
    
    private func storedIcon(for pageURL: URL) async -> CachedIcon? {
        if !hasLoadedMemoryCache() {
            await performLocked {}
        }
        
        guard let association = memoryAssociation(for: pageURL) else {
            return nil
        }
        
        return await withCheckedContinuation { continuation in
            loadIcon(forImageKey: association.imageKey, host: URLUtils.normalizedHost(pageURL.host)) { icon in
                continuation.resume(returning: icon)
            }
        }
    }
    
    private func hasLoadedMemoryCache() -> Bool {
        memoryLock.lock()
        defer {
            memoryLock.unlock()
        }
        
        return isMemoryCacheLoaded
    }
    
    private func memoryAssociation(for pageURL: URL) -> SiteAssociation? {
        let lookupKeys = faviconLookupKeys(for: pageURL)
        memoryLock.lock()
        defer {
            memoryLock.unlock()
        }
        
        for scopeKey in lookupKeys {
            if let imageKey = associations[scopeKey] {
                return SiteAssociation(scopeKey: scopeKey, imageKey: imageKey)
            }
        }
        
        return nil
    }
    
    private func loadIcon(forImageKey imageKey: String, host: String?, completion: @escaping (CachedIcon?) -> Void) {
        memoryLock.lock()
        if let icon = icons[imageKey] {
            memoryLock.unlock()
            completion(icon)
            return
        }
        
        if missingImageKeys.contains(imageKey) {
            memoryLock.unlock()
            completion(nil)
            return
        }
        
        if pendingIconLoads[imageKey] != nil {
            pendingIconLoads[imageKey]?.append(completion)
            memoryLock.unlock()
            return
        }
        
        pendingIconLoads[imageKey] = [completion]
        let storedTransparencyAnalysisResult = storedTransparencyAnalysisResults[imageKey] ?? 0
        memoryLock.unlock()
        
        let imageURL = imageFileURL(for: imageKey)
        diskQueue.async {
            let image = UIImage(contentsOfFile: imageURL.path)
            self.stateQueue.async {
                guard let image else {
                    self.removeImageLocked(imageKey)
                    if let host {
                        self.removeFetchRecordLocked(forHost: host)
                    }
                    self.finishIconLoad(nil, forImageKey: imageKey)
                    return
                }
                
                let transparencyAnalysisResult = self.transparencyAnalysisResultLocked(
                    for: image,
                    imageKey: imageKey,
                    storedResult: storedTransparencyAnalysisResult
                )
                self.finishIconLoad(
                    CachedIcon(image: image, transparencyAnalysisResult: transparencyAnalysisResult),
                    forImageKey: imageKey
                )
            }
        }
    }
    
    private func finishIconLoad(_ icon: CachedIcon?, forImageKey imageKey: String) {
        memoryLock.lock()
        if let icon {
            icons[imageKey] = icon
            storedTransparencyAnalysisResults[imageKey] = icon.transparencyAnalysisResult
        }
        let completions = pendingIconLoads.removeValue(forKey: imageKey) ?? []
        memoryLock.unlock()
        
        completions.forEach { $0(icon) }
    }
    
    private func cacheIconInMemory(_ icon: CachedIcon, imageKey: String, scopeKey: String) {
        memoryLock.lock()
        associations[scopeKey] = imageKey
        icons[imageKey] = icon
        storedTransparencyAnalysisResults[imageKey] = icon.transparencyAnalysisResult
        missingImageKeys.remove(imageKey)
        memoryLock.unlock()
    }
    
    private func shouldRequestIcon(forHost host: String, inUserLoadedWebpage: Bool, hasStoredIcon: Bool) -> Bool {
        memoryLock.lock()
        let record = fetchRecords[host]
        memoryLock.unlock()
        
        guard let record else {
            return !hasStoredIcon
        }
        
        guard inUserLoadedWebpage else {
            return false
        }
        
        guard record.lastRequestWasInUserLoadedWebpage else {
            return true
        }
        
        let timeSinceLastRequest = Date().timeIntervalSince(record.lastRequestDate)
        let didSucceedWithoutNetworkError = record.requestDidSucceed && !record.higherPriorityIconDownloadFailedDueToNetworkError
        if didSucceedWithoutNetworkError {
            return timeSinceLastRequest > Self.successfulRequestInterval
        }
        
        let statusCode = record.lastResponseStatusCode
        let isFailedResponse = statusCode > 399 || statusCode == 204 || statusCode == 205
        if isFailedResponse {
            return timeSinceLastRequest > Self.failedResponseRequestInterval
        }
        
        guard record.requestDidSucceed else {
            return true
        }
        
        return timeSinceLastRequest > Self.interruptedRequestInterval
    }
    
    private func recordFetch(_ result: FetchResult, forHost host: String, inUserLoadedWebpage: Bool) {
        let record = FetchRecord(
            lastRequestDate: Date(),
            lastRequestWasInUserLoadedWebpage: inUserLoadedWebpage,
            requestDidSucceed: result.requestDidSucceed,
            lastResponseStatusCode: result.statusCode,
            higherPriorityIconDownloadFailedDueToNetworkError: result.higherPriorityIconDownloadFailedDueToNetworkError
        )
        
        memoryLock.lock()
        fetchRecords[host] = record
        memoryLock.unlock()
        
        stateQueue.async {
            self.saveFetchRecordLocked(record, forHost: host)
        }
    }
    
    private func performLocked<Value>(_ work: @escaping () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            stateQueue.async {
                continuation.resume(returning: work())
            }
        }
    }
    
    // MARK: - Storage
    
    private func prepareStorageLocked() {
        try? fileManager.createDirectory(at: storage.directoryURL, withIntermediateDirectories: true)
    }
    
    private func openDatabaseLocked() {
        guard database == nil else {
            return
        }
        
        var database: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(storage.databaseURL.path, &database, flags, nil) == SQLITE_OK else {
            if let database {
                sqlite3_close(database)
            }
            assertionFailure("Failed to open Favicons database")
            return
        }
        
        self.database = database
    }
    
    private func configureDatabaseLocked() {
        guard database != nil else {
            return
        }
        
        _ = executeLocked("PRAGMA foreign_keys = ON;")
        _ = executeLocked("PRAGMA journal_mode = WAL;")
        _ = executeLocked("PRAGMA synchronous = NORMAL;")
        _ = executeLocked("PRAGMA temp_store = MEMORY;")
        sqlite3_busy_timeout(database, 2_500)
    }
    
    private func createSchemaLocked() {
        let sql = """
        CREATE TABLE IF NOT EXISTS favicon_images (
            image_key TEXT PRIMARY KEY,
            updated_at REAL NOT NULL,
            transparency_analysis_result INTEGER
        );
        
        CREATE TABLE IF NOT EXISTS favicon_sources (
            source_url TEXT PRIMARY KEY,
            image_key TEXT NOT NULL REFERENCES favicon_images(image_key) ON DELETE CASCADE
        );
        
        CREATE TABLE IF NOT EXISTS favicon_associations (
            scope_key TEXT PRIMARY KEY,
            image_key TEXT NOT NULL REFERENCES favicon_images(image_key) ON DELETE CASCADE,
            icon_url TEXT NOT NULL,
            updated_at REAL NOT NULL
        );
        
        CREATE TABLE IF NOT EXISTS favicon_fetch_records (
            host TEXT PRIMARY KEY,
            last_request_date REAL NOT NULL,
            last_request_was_in_user_loaded_webpage INTEGER NOT NULL,
            request_did_succeed INTEGER NOT NULL,
            last_response_status_code INTEGER NOT NULL,
            higher_priority_icon_download_failed INTEGER NOT NULL
        );
        
        CREATE INDEX IF NOT EXISTS idx_favicon_images_updated_at ON favicon_images(updated_at);
        CREATE INDEX IF NOT EXISTS idx_favicon_sources_image_key ON favicon_sources(image_key);
        CREATE INDEX IF NOT EXISTS idx_favicon_associations_image_key ON favicon_associations(image_key);
        CREATE INDEX IF NOT EXISTS idx_favicon_associations_updated_at ON favicon_associations(updated_at);
        """
        
        _ = executeLocked(sql)
        ensureColumnLocked(name: "transparency_analysis_result", table: "favicon_images", definition: "INTEGER")
    }
    
    // MARK: - Schema Migration
    
    private func ensureColumnLocked(name: String, table: String, definition: String) {
        guard let statement = prepareStatementLocked("PRAGMA table_info(\(table));") else {
            return
        }
        
        var hasColumn = false
        while sqlite3_step(statement) == SQLITE_ROW {
            if string(from: statement, at: 1) == name {
                hasColumn = true
                break
            }
        }
        sqlite3_finalize(statement)
        
        guard !hasColumn else {
            return
        }
        
        _ = executeLocked("ALTER TABLE \(table) ADD COLUMN \(name) \(definition);")
    }
    
    // MARK: - Cache Lookup
    
    private func loadMemoryCacheLocked() {
        let associations = fetchAssociationsLocked()
        let transparencyAnalysisResults = fetchTransparencyAnalysisResultsLocked()
        let fetchRecords = fetchFetchRecordsLocked()
        
        memoryLock.lock()
        self.associations = associations
        storedTransparencyAnalysisResults = transparencyAnalysisResults
        self.fetchRecords = fetchRecords
        isMemoryCacheLoaded = true
        memoryLock.unlock()
    }
    
    private func transparencyAnalysisResultLocked(for image: UIImage, imageKey: String, storedResult: Int) -> Int {
        if (1...5).contains(storedResult) {
            return storedResult
        }
        
        let analysisResult = Self.transparencyAnalysisResult(for: image)
        guard analysisResult != storedResult,
              let statement = prepareStatementLocked(
                "UPDATE favicon_images SET transparency_analysis_result = ? WHERE image_key = ?;"
              ) else {
            return analysisResult
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        sqlite3_bind_int64(statement, 1, sqlite3_int64(analysisResult))
        bind(imageKey, to: statement, at: 2)
        _ = sqlite3_step(statement)
        return analysisResult
    }
    
    private static func transparencyAnalysisResult(for image: UIImage) -> Int {
        _ = safariSharedUIFramework
        let selector = transparencyAnalysisSelector
        guard image.responds(to: selector),
              let method = class_getInstanceMethod(UIImage.self, selector) else {
            assertionFailure("SafariSharedUI transparency analysis is unavailable")
            return 1
        }
        
        let function = unsafeBitCast(method_getImplementation(method), to: TransparencyAnalysisFunction.self)
        return function(image, selector)
    }
    
    private static func shouldInsetIcon(forTransparencyAnalysisResult result: Int) -> Bool {
        return result == 0 || result == 2 || result >= 5
    }
    
    private func fetchAndCacheFavicon(
        for pageURL: URL,
        inUserLoadedWebpage: Bool,
        manifestCandidates: [FetchCandidate],
        requestKey: String
    ) async -> FetchResult {
        var candidates = manifestCandidates
        var fallbackPageURL = pageURL
        var declaredCandidates: [IconCandidate] = []
        
        let (document, pageStatusCode) = await fetchHTMLDocument(for: pageURL, redirectDepth: 0)
        if let document {
            declaredCandidates = iconCandidates(in: document.html, baseURL: document.url)
            fallbackPageURL = document.url
            
            if let manifestURL = manifestURL(in: document.html, baseURL: document.url) {
                candidates.append(contentsOf: await manifestIconURLs(from: manifestURL).map {
                    FetchCandidate(url: $0, requiresTouchIconSize: true)
                })
            }
        }
        
        candidates.append(contentsOf: declaredCandidates.filter(\.kind.isTouchIcon).map {
            FetchCandidate(url: $0.url, requiresTouchIconSize: true)
        })
        candidates.append(contentsOf: deviceTouchIconURLs(for: fallbackPageURL).map {
            FetchCandidate(url: $0, requiresTouchIconSize: true)
        })
        candidates.append(contentsOf: defaultTouchIconURLs(for: fallbackPageURL).map {
            FetchCandidate(url: $0, requiresTouchIconSize: true)
        })
        candidates.append(contentsOf: declaredCandidates.filter { !$0.kind.isTouchIcon }.map {
            FetchCandidate(url: $0.url, requiresTouchIconSize: false)
        })
        
        if let fallbackURL = defaultIconURL(path: "/favicon.ico", for: fallbackPageURL) {
            candidates.append(FetchCandidate(url: fallbackURL, requiresTouchIconSize: false))
        }
        
        let candidateResult = await fetchAndCacheFirstCandidate(candidates, for: pageURL, requestKey: requestKey)
        guard inUserLoadedWebpage else {
            return FetchResult(
                icon: candidateResult.icon,
                requestDidSucceed: document != nil,
                statusCode: pageStatusCode,
                higherPriorityIconDownloadFailedDueToNetworkError: candidateResult.higherPriorityIconDownloadFailedDueToNetworkError
            )
        }
        
        return FetchResult(
            icon: candidateResult.icon,
            requestDidSucceed: candidateResult.icon != nil,
            statusCode: candidateResult.lastStatusCode,
            higherPriorityIconDownloadFailedDueToNetworkError: candidateResult.higherPriorityIconDownloadFailedDueToNetworkError
        )
    }
    
    private func fetchAndCacheFirstCandidate(
        _ candidates: [FetchCandidate],
        for pageURL: URL,
        requestKey: String
    ) async -> CandidateFetchResult {
        var seenCandidateURLs = Set<String>()
        var lastStatusCode = 0
        var higherPriorityIconDownloadFailedDueToNetworkError = false
        for candidate in candidates {
            guard !Task.isCancelled else {
                break
            }
            
            let candidateURL = candidate.url
            let normalizedCandidateURL = candidateURL.absoluteString.lowercased()
            guard seenCandidateURLs.insert(normalizedCandidateURL).inserted else {
                continue
            }
            
            let cachedIcon = await performLocked {
                self.associateExistingIconLocked(
                    candidateURL,
                    with: pageURL,
                    requiringTouchIconSize: candidate.requiresTouchIconSize
                )
            }
            if let cachedIcon {
                return CandidateFetchResult(
                    icon: cachedIcon,
                    lastStatusCode: lastStatusCode,
                    higherPriorityIconDownloadFailedDueToNetworkError: higherPriorityIconDownloadFailedDueToNetworkError
                )
            }
            
            let remoteImage: RemoteImage
            switch await fetchRemoteImage(from: candidateURL) {
            case let .success(image, statusCode):
                lastStatusCode = statusCode
                remoteImage = image
            case let .failure(statusCode):
                lastStatusCode = statusCode
                continue
            case .networkError:
                lastStatusCode = 0
                higherPriorityIconDownloadFailedDueToNetworkError = true
                continue
            }
            
            let hasAcceptableSize = !candidate.requiresTouchIconSize || isAcceptableTouchIcon(remoteImage.image)
            guard hasAcceptableSize,
                  !Task.isCancelled else {
                continue
            }
            
            let maximumIconSize = requestedIconSizes[requestKey] ?? Self.defaultMaximumIconSize
            let icon = await performLocked {
                self.storeLocked(remoteImage: remoteImage, for: pageURL, maximumIconSize: maximumIconSize, now: Date())
            }
            return CandidateFetchResult(
                icon: icon,
                lastStatusCode: lastStatusCode,
                higherPriorityIconDownloadFailedDueToNetworkError: higherPriorityIconDownloadFailedDueToNetworkError
            )
        }
        
        return CandidateFetchResult(
            icon: nil,
            lastStatusCode: lastStatusCode,
            higherPriorityIconDownloadFailedDueToNetworkError: higherPriorityIconDownloadFailedDueToNetworkError
        )
    }
    
    private func associateExistingIconLocked(
        _ iconURL: URL,
        with pageURL: URL,
        requiringTouchIconSize: Bool
    ) -> CachedIcon? {
        let now = Date()
        guard let imageKey = imageKeyLocked(forSourceURL: iconURL.absoluteString),
              let image = loadImageLocked(for: imageKey),
              !requiringTouchIconSize || isAcceptableTouchIcon(image) else {
            return nil
        }
        
        let scopeKey = faviconScopeKey(for: pageURL, iconURL: iconURL)
        guard upsertAssociationLocked(scopeKey: scopeKey, imageKey: imageKey, iconURL: iconURL.absoluteString, now: now) else {
            return nil
        }
        
        memoryLock.lock()
        let storedTransparencyAnalysisResult = storedTransparencyAnalysisResults[imageKey] ?? 0
        memoryLock.unlock()
        
        let icon = CachedIcon(
            image: image,
            transparencyAnalysisResult: transparencyAnalysisResultLocked(
                for: image,
                imageKey: imageKey,
                storedResult: storedTransparencyAnalysisResult
            )
        )
        cacheIconInMemory(icon, imageKey: imageKey, scopeKey: scopeKey)
        return icon
    }
    
    // MARK: - Cache Persistence
    
    private func storeLocked(remoteImage: RemoteImage, for pageURL: URL, maximumIconSize: CGFloat, now: Date) -> CachedIcon {
        let imageKey = Self.sha256(remoteImage.data)
        let imageURL = imageFileURL(for: imageKey)
        let image = resizedImage(remoteImage.image, maximumIconSize: maximumIconSize)
        let icon = CachedIcon(image: image, transparencyAnalysisResult: Self.transparencyAnalysisResult(for: image))
        
        if !fileManager.fileExists(atPath: imageURL.path) {
            try? image.pngData()?.write(to: imageURL, options: .atomic)
        }
        
        let scopeKey = faviconScopeKey(for: pageURL, iconURL: remoteImage.url)
        guard executeLocked("BEGIN IMMEDIATE TRANSACTION;") else {
            return icon
        }
        
        guard upsertImageLocked(imageKey: imageKey, transparencyAnalysisResult: icon.transparencyAnalysisResult, now: now),
              upsertSourceURLLocked(remoteImage.url.absoluteString, imageKey: imageKey),
              upsertAssociationLocked(scopeKey: scopeKey, imageKey: imageKey, iconURL: remoteImage.url.absoluteString, now: now) else {
            _ = executeLocked("ROLLBACK TRANSACTION;")
            return icon
        }
        
        guard executeLocked("COMMIT TRANSACTION;") else {
            _ = executeLocked("ROLLBACK TRANSACTION;")
            return icon
        }
        
        cacheIconInMemory(icon, imageKey: imageKey, scopeKey: scopeKey)
        return icon
    }
    
    private func resizedImage(_ image: UIImage, maximumIconSize: CGFloat) -> UIImage {
        let maximumSideLength = maximumScreenScale * maximumIconSize
        let exceedsMaximumSideLength = image.size.width > maximumSideLength || image.size.height > maximumSideLength
        guard exceedsMaximumSideLength else {
            return image
        }
        
        let ratio = min(maximumSideLength / image.size.width, maximumSideLength / image.size.height)
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = maximumScreenScale
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
    
    // MARK: - Cache Maintenance
    
    private func deleteUnassociatedImagesLocked() {
        let imageKeysBeforePruning = Set(fetchImageKeysLocked())
        _ = executeLocked(
            """
            DELETE FROM favicon_images
            WHERE image_key NOT IN (
                SELECT image_key
                FROM favicon_associations
            );
            """
        )
        
        let imageKeysAfterPruning = Set(fetchImageKeysLocked())
        for imageKey in imageKeysBeforePruning where !imageKeysAfterPruning.contains(imageKey) {
            let imageURL = imageFileURL(for: imageKey)
            if fileManager.fileExists(atPath: imageURL.path) {
                try? fileManager.removeItem(at: imageURL)
            }
        }
    }
    
    private func fetchAssociationsLocked() -> [String: String] {
        guard let statement = prepareStatementLocked(
            "SELECT scope_key, image_key FROM favicon_associations;"
        ) else {
            return [:]
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        var associations: [String: String] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            associations[string(from: statement, at: 0)] = string(from: statement, at: 1)
        }
        return associations
    }
    
    private func fetchTransparencyAnalysisResultsLocked() -> [String: Int] {
        guard let statement = prepareStatementLocked(
            "SELECT image_key, transparency_analysis_result FROM favicon_images WHERE transparency_analysis_result IS NOT NULL;"
        ) else {
            return [:]
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        var results: [String: Int] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            results[string(from: statement, at: 0)] = Int(sqlite3_column_int64(statement, 1))
        }
        return results
    }
    
    private func imageKeyLocked(forSourceURL sourceURL: String) -> String? {
        guard let statement = prepareStatementLocked(
            """
            SELECT image_key
            FROM favicon_sources
            WHERE source_url = ?
            LIMIT 1;
            """
        ) else {
            return nil
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        bind(sourceURL, to: statement, at: 1)
        guard sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }
        
        return string(from: statement, at: 0)
    }
    
    private func loadImageLocked(for imageKey: String) -> UIImage? {
        let imageURL = imageFileURL(for: imageKey)
        guard let data = try? Data(contentsOf: imageURL),
              let image = UIImage(data: data) else {
            removeImageLocked(imageKey)
            return nil
        }
        return image
    }
    
    private func removeImageLocked(_ imageKey: String) {
        memoryLock.lock()
        icons[imageKey] = nil
        storedTransparencyAnalysisResults[imageKey] = nil
        missingImageKeys.insert(imageKey)
        memoryLock.unlock()
        
        guard let statement = prepareStatementLocked(
            "DELETE FROM favicon_images WHERE image_key = ?;"
        ) else {
            let imageURL = imageFileURL(for: imageKey)
            if fileManager.fileExists(atPath: imageURL.path) {
                try? fileManager.removeItem(at: imageURL)
            }
            return
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        bind(imageKey, to: statement, at: 1)
        _ = sqlite3_step(statement)
        
        let imageURL = imageFileURL(for: imageKey)
        if fileManager.fileExists(atPath: imageURL.path) {
            try? fileManager.removeItem(at: imageURL)
        }
    }
    
    private func upsertImageLocked(imageKey: String, transparencyAnalysisResult: Int, now: Date) -> Bool {
        guard let statement = prepareStatementLocked(
            """
            INSERT INTO favicon_images (image_key, updated_at, transparency_analysis_result)
            VALUES (?, ?, ?)
            ON CONFLICT(image_key) DO UPDATE SET
                updated_at = excluded.updated_at,
                transparency_analysis_result = excluded.transparency_analysis_result;
            """
        ) else {
            return false
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        bind(imageKey, to: statement, at: 1)
        sqlite3_bind_double(statement, 2, now.timeIntervalSince1970)
        sqlite3_bind_int64(statement, 3, sqlite3_int64(transparencyAnalysisResult))
        return sqlite3_step(statement) == SQLITE_DONE
    }
    
    private func upsertSourceURLLocked(_ sourceURL: String, imageKey: String) -> Bool {
        guard let statement = prepareStatementLocked(
            """
            INSERT INTO favicon_sources (source_url, image_key)
            VALUES (?, ?)
            ON CONFLICT(source_url) DO UPDATE SET
                image_key = excluded.image_key;
            """
        ) else {
            return false
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        bind(sourceURL, to: statement, at: 1)
        bind(imageKey, to: statement, at: 2)
        return sqlite3_step(statement) == SQLITE_DONE
    }
    
    private func upsertAssociationLocked(scopeKey: String, imageKey: String, iconURL: String, now: Date) -> Bool {
        guard let statement = prepareStatementLocked(
            """
            INSERT INTO favicon_associations (scope_key, image_key, icon_url, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(scope_key) DO UPDATE SET
                image_key = excluded.image_key,
                icon_url = excluded.icon_url,
                updated_at = excluded.updated_at;
            """
        ) else {
            return false
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        bind(scopeKey, to: statement, at: 1)
        bind(imageKey, to: statement, at: 2)
        bind(iconURL, to: statement, at: 3)
        sqlite3_bind_double(statement, 4, now.timeIntervalSince1970)
        return sqlite3_step(statement) == SQLITE_DONE
    }
    
    private func fetchFetchRecordsLocked() -> [String: FetchRecord] {
        guard let statement = prepareStatementLocked(
            """
            SELECT host, last_request_date, last_request_was_in_user_loaded_webpage, request_did_succeed,
                last_response_status_code, higher_priority_icon_download_failed
            FROM favicon_fetch_records;
            """
        ) else {
            return [:]
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        var records: [String: FetchRecord] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            records[string(from: statement, at: 0)] = FetchRecord(
                lastRequestDate: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                lastRequestWasInUserLoadedWebpage: sqlite3_column_int(statement, 2) != 0,
                requestDidSucceed: sqlite3_column_int(statement, 3) != 0,
                lastResponseStatusCode: Int(sqlite3_column_int64(statement, 4)),
                higherPriorityIconDownloadFailedDueToNetworkError: sqlite3_column_int(statement, 5) != 0
            )
        }
        return records
    }
    
    private func saveFetchRecordLocked(_ record: FetchRecord, forHost host: String) {
        guard let statement = prepareStatementLocked(
            """
            INSERT INTO favicon_fetch_records (
                host, last_request_date, last_request_was_in_user_loaded_webpage, request_did_succeed,
                last_response_status_code, higher_priority_icon_download_failed
            )
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(host) DO UPDATE SET
                last_request_date = excluded.last_request_date,
                last_request_was_in_user_loaded_webpage = excluded.last_request_was_in_user_loaded_webpage,
                request_did_succeed = excluded.request_did_succeed,
                last_response_status_code = excluded.last_response_status_code,
                higher_priority_icon_download_failed = excluded.higher_priority_icon_download_failed;
            """
        ) else {
            return
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        bind(host, to: statement, at: 1)
        sqlite3_bind_double(statement, 2, record.lastRequestDate.timeIntervalSince1970)
        sqlite3_bind_int(statement, 3, record.lastRequestWasInUserLoadedWebpage ? 1 : 0)
        sqlite3_bind_int(statement, 4, record.requestDidSucceed ? 1 : 0)
        sqlite3_bind_int64(statement, 5, sqlite3_int64(record.lastResponseStatusCode))
        sqlite3_bind_int(statement, 6, record.higherPriorityIconDownloadFailedDueToNetworkError ? 1 : 0)
        _ = sqlite3_step(statement)
    }
    
    private func removeFetchRecordLocked(forHost host: String) {
        memoryLock.lock()
        fetchRecords[host] = nil
        memoryLock.unlock()
        
        guard let statement = prepareStatementLocked(
            "DELETE FROM favicon_fetch_records WHERE host = ?;"
        ) else {
            return
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        bind(host, to: statement, at: 1)
        _ = sqlite3_step(statement)
    }
    
    private func fetchImageKeysLocked() -> [String] {
        guard let statement = prepareStatementLocked(
            "SELECT image_key FROM favicon_images;"
        ) else {
            return []
        }
        
        defer {
            sqlite3_finalize(statement)
        }
        
        var imageKeys: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            imageKeys.append(string(from: statement, at: 0))
        }
        return imageKeys
    }
    
    // MARK: - Cache Keys And URLs
    
    private func imageFileURL(for imageKey: String) -> URL {
        storage.directoryURL.appendingPathComponent(Self.imageFilePrefix + imageKey, isDirectory: false)
    }
    
    private func requestScopeKey(for pageURL: URL) -> String {
        faviconLookupKeys(for: pageURL).first ?? pageURL.absoluteString.lowercased()
    }
    
    private func faviconLookupKeys(for pageURL: URL) -> [String] {
        guard let origin = URLUtils.httpOriginString(for: pageURL) else {
            return []
        }
        
        let pathComponents = pageURL.path.split(separator: "/").map(String.init)
        guard !pathComponents.isEmpty else {
            return [origin]
        }
        
        var keys = stride(from: pathComponents.count, through: 1, by: -1).map {
            origin + "/" + pathComponents.prefix($0).joined(separator: "/")
        }
        keys.append(origin)
        return keys
    }
    
    private func faviconScopeKey(for pageURL: URL, iconURL: URL) -> String {
        guard let origin = URLUtils.httpOriginString(for: pageURL),
              let pageHost = URLUtils.normalizedHost(pageURL.host) else {
            return pageURL.absoluteString
        }
        
        guard URLUtils.normalizedHost(iconURL.host) == pageHost else {
            return origin
        }
        
        let pagePath = pageURL.path.split(separator: "/").map(String.init)
        var iconDirectory = iconURL.path.split(separator: "/").map(String.init)
        if !iconURL.path.hasSuffix("/"), !iconDirectory.isEmpty {
            iconDirectory.removeLast()
        }
        
        var sharedPath: [String] = []
        for (pageComponent, iconComponent) in zip(pagePath, iconDirectory) {
            guard pageComponent == iconComponent else {
                break
            }
            sharedPath.append(pageComponent)
        }
        return sharedPath.isEmpty ? origin : origin + "/" + sharedPath.joined(separator: "/")
    }
    
    private func defaultTouchIconURLs(for pageURL: URL) -> [URL] {
        [
            defaultIconURL(path: "/apple-touch-icon-precomposed.png", for: pageURL),
            defaultIconURL(path: "/apple-touch-icon.png", for: pageURL),
        ].compactMap { $0 }
    }
    
    private func deviceTouchIconURLs(for pageURL: URL) -> [URL] {
        let sideLength: Int
        switch UIDevice.current.userInterfaceIdiom {
        case .phone:
            sideLength = UIScreen.main.scale == 1 ? 57 : 120
        case .pad:
            sideLength = UIScreen.main.scale == 1 ? 76 : 152
        default:
            sideLength = 57
        }
        
        let size = "\(sideLength)x\(sideLength)"
        return [
            defaultIconURL(path: "/apple-touch-icon-\(size)-precomposed.png", for: pageURL),
            defaultIconURL(path: "/apple-touch-icon-\(size).png", for: pageURL),
        ].compactMap { $0 }
    }
    
    private func defaultIconURL(path: String, for pageURL: URL) -> URL? {
        guard var components = URLComponents(url: pageURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        
        components.path = path
        components.query = nil
        components.fragment = nil
        return components.url
    }
    
    // MARK: - Networking
    
    private func fetchHTMLDocument(for pageURL: URL, redirectDepth: Int) async -> (HTMLDocument?, Int) {
        var request = URLRequest(url: pageURL)
        request.httpMethod = "GET"
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue(metadataUserAgent, forHTTPHeaderField: "User-Agent")
        
        let (data, response): (Data, URLResponse)
        switch await networkResponse(for: request) {
        case let .success(responseData, urlResponse):
            (data, response) = (responseData, urlResponse)
        case let .failure(statusCode):
            return (nil, statusCode)
        case .networkError:
            return (nil, 0)
        }
        
        let statusCode = Self.statusCode(of: response)
        guard data.count <= Self.maxHTMLBytes else {
            return (nil, statusCode)
        }
        
        let mimeType = (response.mimeType ?? "").lowercased()
        guard mimeType.isEmpty || mimeType.contains("html") || mimeType.contains("xml") else {
            return (nil, statusCode)
        }
        
        let html = string(from: data, response: response)
        guard !html.isEmpty else {
            return (nil, statusCode)
        }
        
        let finalURL = response.url ?? pageURL
        if redirectDepth < Self.maxRedirectDepth,
           let redirectURL = metaRefreshRedirectURL(in: html, baseURL: finalURL),
           redirectURL != finalURL {
            return await fetchHTMLDocument(for: redirectURL, redirectDepth: redirectDepth + 1)
        }
        
        return (HTMLDocument(html: html, url: finalURL), statusCode)
    }
    
    private func fetchRemoteImage(from url: URL) async -> RemoteImageResult {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        
        switch await networkResponse(for: request) {
        case let .success(data, response):
            let statusCode = Self.statusCode(of: response)
            guard data.count <= Self.maxImageBytes,
                  let image = UIImage(data: data) else {
                return .failure(statusCode: statusCode)
            }
            
            return .success(RemoteImage(image: image, data: data, url: response.url ?? url), statusCode: statusCode)
        case let .failure(statusCode):
            return .failure(statusCode: statusCode)
        case .networkError:
            return .networkError
        }
    }
    
    private func manifestIconURLs(from manifestURL: URL) async -> [URL] {
        var request = URLRequest(url: manifestURL)
        request.httpMethod = "GET"
        request.setValue("application/manifest+json,application/json", forHTTPHeaderField: "Accept")
        
        guard let (data, response) = await data(for: request),
              data.count <= Self.maxHTMLBytes,
              let manifest = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }
        
        let baseURL = response.url ?? manifestURL
        return manifestIconURLs(from: manifest, baseURL: baseURL)
    }
    
    private func manifestIconURLs(from manifestObject: Any, baseURL: URL) -> [URL] {
        guard let manifest = manifestObject as? [String: Any],
              let icons = manifest["icons"] as? [[String: Any]] else {
            return []
        }
        
        let candidates = icons.enumerated().compactMap { documentOrder, icon -> ManifestIcon? in
            guard let source = icon["src"] as? String,
                  let url = URL(string: source, relativeTo: baseURL)?.absoluteURL else {
                return nil
            }
            
            let purposes = Set(manifestTokens(from: icon["purpose"], defaultValue: "any"))
            return ManifestIcon(
                url: url,
                declaredSize: declaredManifestIconSize(from: icon["sizes"]),
                purposes: purposes,
                documentOrder: documentOrder
            )
        }
        
        guard !candidates.isEmpty else {
            return []
        }
        
        let preferredPurpose = candidates.max {
            if $0.declaredSize != $1.declaredSize {
                return $0.declaredSize < $1.declaredSize
            }
            return manifestPurposeRank($0.purposes) > manifestPurposeRank($1.purposes)
        }.map { primaryManifestPurpose($0.purposes) } ?? "any"
        
        let preferredCandidates = candidates.filter {
            $0.purposes.contains(preferredPurpose)
            || ($0.purposes.isEmpty && preferredPurpose == "any")
        }
        let filteredCandidates = preferredCandidates.isEmpty ? candidates : preferredCandidates
        return filteredCandidates.sorted {
            if $0.declaredSize != $1.declaredSize {
                return $0.declaredSize > $1.declaredSize
            }
            return $0.documentOrder < $1.documentOrder
        }.map(\.url)
    }
    
    private func isAcceptableTouchIcon(_ image: UIImage) -> Bool {
        let pixelWidth = image.cgImage?.width ?? Int(image.size.width * image.scale)
        let pixelHeight = image.cgImage?.height ?? Int(image.size.height * image.scale)
        return min(pixelWidth, pixelHeight) >= Self.minimumTouchIconSideLength
    }
    
    private func data(for request: URLRequest) async -> (Data, URLResponse)? {
        guard case let .success(data, response) = await networkResponse(for: request) else {
            return nil
        }
        
        return (data, response)
    }
    
    private func networkResponse(for request: URLRequest) async -> NetworkResponse {
        await withCheckedContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                guard error == nil,
                      let data,
                      let response else {
                    continuation.resume(returning: .networkError)
                    return
                }
                
                let statusCode = Self.statusCode(of: response)
                let isSuccessfulStatusCode = statusCode == 0 || (200...299).contains(statusCode)
                guard isSuccessfulStatusCode else {
                    continuation.resume(returning: .failure(statusCode: statusCode))
                    return
                }
                
                continuation.resume(returning: .success(data, response))
            }
            task.resume()
        }
    }
    
    private nonisolated static func statusCode(of response: URLResponse) -> Int {
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }
    
    // MARK: - HTML Parsing
    
    private func manifestURL(in html: String, baseURL: URL) -> URL? {
        let nsHTML = html as NSString
        let matches = linkTagExpression.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        
        for match in matches {
            let tag = nsHTML.substring(with: match.range)
            let attributes = attributes(in: tag)
            let relTokens = Set((attributes["rel"]?.lowercased() ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
            
            guard relTokens.contains("manifest"),
                  let href = attributes["href"],
                  let url = URL(string: decodeHTMLEntities(in: href), relativeTo: baseURL)?.absoluteURL else {
                continue
            }
            
            return url
        }
        
        return nil
    }
    
    private func iconCandidates(in html: String, baseURL: URL) -> [IconCandidate] {
        let nsHTML = html as NSString
        let matches = linkTagExpression.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        var candidates: [IconCandidate] = []
        
        for (documentOrder, match) in matches.enumerated() {
            let tag = nsHTML.substring(with: match.range)
            let attributes = attributes(in: tag)
            let relTokens = Set((attributes["rel"]?.lowercased() ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
            let href = attributes["href"] ?? ""
            
            let kind: IconKind
            if relTokens.contains("apple-touch-icon-precomposed") {
                kind = .touchPrecomposed
            } else if relTokens.contains("apple-touch-icon") {
                kind = .touch
            } else if relTokens.contains("icon") {
                kind = .favicon
            } else {
                continue
            }
            
            guard !href.isEmpty,
                  let url = URL(string: decodeHTMLEntities(in: href), relativeTo: baseURL)?.absoluteURL else {
                continue
            }
            
            candidates.append(
                IconCandidate(
                    url: url,
                    kind: kind,
                    declaredSize: declaredIconSize(from: attributes["sizes"], kind: kind),
                    documentOrder: documentOrder
                )
            )
        }
        
        return candidates.sorted {
            if $0.kind.isTouchIcon != $1.kind.isTouchIcon {
                return $0.kind.isTouchIcon
            }
            
            if $0.declaredSize != $1.declaredSize {
                return $0.declaredSize > $1.declaredSize
            }
            
            if $0.kind != $1.kind {
                return $0.kind == .touchPrecomposed
            }
            
            return $0.documentOrder < $1.documentOrder
        }
    }
    
    private func declaredIconSize(from sizes: String?, kind: IconKind) -> Int {
        if let firstSize = sizes?.split(whereSeparator: \.isWhitespace).first {
            let width = firstSize.prefix(while: \.isNumber)
            if let size = Int(width) {
                return size
            }
        }
        
        return kind.isTouchIcon ? 60 : 0
    }
    
    private func declaredManifestIconSize(from sizes: Any?) -> Int {
        return manifestTokens(from: sizes)
            .compactMap { size -> Int? in
                guard size != "any" else {
                    return Int.max
                }
                
                let dimensions = size.split(separator: "x", maxSplits: 1)
                guard dimensions.count == 2,
                      let width = Int(dimensions[0]),
                      let height = Int(dimensions[1]) else {
                    return nil
                }
                
                return max(width, height)
            }
            .max() ?? 0
    }
    
    private func manifestTokens(from value: Any?, defaultValue: String? = nil) -> [String] {
        let values: [String]
        if let value = value as? String {
            values = [value]
        } else if let value = value as? [String] {
            values = value
        } else if let value = value as? [Any] {
            values = value.compactMap { $0 as? String }
        } else {
            values = defaultValue.map { [$0] } ?? []
        }
        
        return values.flatMap {
            $0.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        }
    }
    
    private func primaryManifestPurpose(_ purposes: Set<String>) -> String {
        if purposes.contains("monochrome") {
            return "monochrome"
        }
        if purposes.contains("maskable") {
            return "maskable"
        }
        return "any"
    }
    
    private func manifestPurposeRank(_ purposes: Set<String>) -> Int {
        switch primaryManifestPurpose(purposes) {
        case "monochrome":
            return 4
        case "maskable":
            return 2
        default:
            return 1
        }
    }
    
    private func attributes(in tag: String) -> [String: String] {
        let nsTag = tag as NSString
        let matches = attributeExpression.matches(in: tag, range: NSRange(location: 0, length: nsTag.length))
        var result: [String: String] = [:]
        
        for match in matches {
            guard match.numberOfRanges >= 6 else {
                continue
            }
            
            let name = nsTag.substring(with: match.range(at: 1)).lowercased()
            let value: String
            if match.range(at: 3).location != NSNotFound {
                value = nsTag.substring(with: match.range(at: 3))
            } else if match.range(at: 4).location != NSNotFound {
                value = nsTag.substring(with: match.range(at: 4))
            } else if match.range(at: 5).location != NSNotFound {
                value = nsTag.substring(with: match.range(at: 5))
            } else {
                value = ""
            }
            
            result[name] = value
        }
        
        return result
    }
    
    private func metaRefreshRedirectURL(in html: String, baseURL: URL) -> URL? {
        let nsHTML = html as NSString
        let matches = metaTagExpression.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        
        for match in matches {
            let tag = nsHTML.substring(with: match.range)
            let attributes = attributes(in: tag)
            let httpEquiv = attributes["http-equiv"]?.lowercased() ?? ""
            guard httpEquiv == "refresh",
                  let content = attributes["content"] else {
                continue
            }
            
            let parts = content.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2 else {
                continue
            }
            
            let redirectPart = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard redirectPart.lowercased().hasPrefix("url=") else {
                continue
            }
            
            let value = redirectPart.dropFirst(4).trimmingCharacters(in: .whitespacesAndNewlines)
            let unquotedValue = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if let redirectURL = URL(string: decodeHTMLEntities(in: unquotedValue), relativeTo: baseURL)?.absoluteURL {
                return redirectURL
            }
        }
        
        return nil
    }
    
    private func string(from data: Data, response: URLResponse) -> String {
        if let encodingName = response.textEncodingName,
           let encoding = String.Encoding.ianaCharacterSetName(encodingName),
           let string = String(data: data, encoding: encoding) {
            return string
        }
        
        if let string = String(data: data, encoding: .utf8) {
            return string
        }
        
        if let string = String(data: data, encoding: .isoLatin1) {
            return string
        }
        
        return ""
    }
    
    private func decodeHTMLEntities(in string: String) -> String {
        string
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }
    
    // MARK: - SQLite
    
    private func executeLocked(_ sql: String) -> Bool {
        guard let database else {
            return false
        }
        
        var errorPointer: UnsafeMutablePointer<Int8>?
        let result = sqlite3_exec(database, sql, nil, nil, &errorPointer)
        if let errorPointer {
            sqlite3_free(errorPointer)
        }
        return result == SQLITE_OK
    }
    
    private func prepareStatementLocked(_ sql: String) -> OpaquePointer? {
        guard let database else {
            return nil
        }
        
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            if let statement {
                sqlite3_finalize(statement)
            }
            return nil
        }
        
        return statement
    }
    
    private func bind(_ value: String, to statement: OpaquePointer?, at index: Int32) {
        sqlite3_bind_text(statement, index, value, -1, sqliteTransient)
    }
    
    private func string(from statement: OpaquePointer?, at index: Int32) -> String {
        guard let rawValue = sqlite3_column_text(statement, index) else {
            return ""
        }
        
        return String(cString: rawValue)
    }
    
    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
