//
//  SiteMetadataStore.swift
//  Reynard
//
//  Created by Minh Ton on 24/6/26.
//

import CryptoKit
import Foundation
import Network
import UIKit

struct SiteMetadataSnapshot: Equatable {
    let url: URL
    let finalURL: URL
    let metadata: [String: String]
    let ogImageKey: String?
    let ogImage: UIImage?
    
    static func == (lhs: SiteMetadataSnapshot, rhs: SiteMetadataSnapshot) -> Bool {
        let hasSameLocation = lhs.url == rhs.url && lhs.finalURL == rhs.finalURL
        let hasSameContent = lhs.metadata == rhs.metadata && lhs.ogImageKey == rhs.ogImageKey
        return hasSameLocation && hasSameContent
    }
}

struct SiteMetadataRecord: Codable {
    let url: String
    let finalURL: String
    let metadata: [String: String]
    let ogImageKey: String?
    let updatedAt: Date
    let lastFetchDidSucceed: Bool?
}

enum SiteMetadataRequestPriority: Int, Comparable {
    case preload
    case visible
    
    static func < (lhs: SiteMetadataRequestPriority, rhs: SiteMetadataRequestPriority) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }
}

final class SiteMetadataStore {
    static let shared = SiteMetadataStore()
    
    private static let directoryName = "SiteMetadata"
    private static let indexFileName = "SiteMetadataStore"
    private static let imageFilePrefix = "img-"
    private static let maxHTMLBytes = 768 * 1024
    private static let maxImageBytes = 4 * 1024 * 1024
    private static let maxImagePixelSize = 600
    private static let maxRedirectDepth = 3
    private static let previewUserAgent = "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)"
    private static let expirationInterval: TimeInterval = 30 * 24 * 60 * 60
    private static let refreshIntervalWithImage: TimeInterval = 4 * 24 * 60 * 60
    private static let refreshIntervalWithoutImage: TimeInterval = 2 * 24 * 60 * 60
    private static let refreshIntervalAfterFailure: TimeInterval = 24 * 60 * 60
    private nonisolated static let metaTagExpression = try! NSRegularExpression(
        pattern: "(?is)<meta\\b[^>]*>",
        options: []
    )
    private nonisolated static let attributeExpression = try! NSRegularExpression(
        pattern: "(?is)([A-Za-z_:][-A-Za-z0-9_:.]*)\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s>]+))",
        options: []
    )
    
    private struct StorageURLs {
        let directoryURL: URL
        let indexURL: URL
    }
    
    private struct HTMLDocument {
        let metadata: [String: String]
        let url: URL
    }
    
    private struct RemoteImage {
        let image: UIImage
        let data: Data
        let key: String
        let url: URL
    }
    
    private struct FetchedMetadata {
        let finalURL: URL
        let metadata: [String: String]
        let remoteImage: RemoteImage?
    }
    
    private struct FetchRequest {
        let url: URL
        var priority: SiteMetadataRequestPriority
        let order: Int
        var completions: [(SiteMetadataSnapshot?) -> Void]
    }
    
    private let fileManager: FileManager
    private let storage: StorageURLs
    private let stateQueue = DispatchQueue(label: "com.minh-ton.Reynard.SiteMetadataStore.Queue", qos: .utility)
    private let parsingQueue = DispatchQueue(label: "com.minh-ton.Reynard.SiteMetadataStore.ParsingQueue", qos: .utility)
    private let networkMonitor = NWPathMonitor()
    private let maximumConcurrentFetchCount = min(ProcessInfo.processInfo.activeProcessorCount, 5)
    
    private var records: [String: SiteMetadataRecord] = [:]
    private var isIndexLoaded = false
    private var pendingRequests: [(url: URL, priority: SiteMetadataRequestPriority, completion: (SiteMetadataSnapshot?) -> Void)] = []
    private var retainCounts: [String: Int] = [:]
    private var preparedSnapshots: [String: SiteMetadataSnapshot] = [:]
    private var fetchRequests: [String: FetchRequest] = [:]
    private var activeFetchKeys: Set<String> = []
    private var nextFetchOrder = 0
    private var isNetworkReachable = false
    
    private lazy var sessionConfiguration: URLSessionConfiguration = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 15
        configuration.httpAdditionalHeaders = ["User-Agent": Self.previewUserAgent]
        return configuration
    }()
    private lazy var session = URLSession(configuration: sessionConfiguration)
    private lazy var headLoader = HTMLHeadLoader(configuration: sessionConfiguration, maxBytes: Self.maxHTMLBytes)
    
    // MARK: - Lifecycle
    
    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        
        guard let applicationSupportDirectoryURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            fatalError("Application Support directory is unavailable")
        }
        
        let directoryURL = applicationSupportDirectoryURL
            .appendingPathComponent("AppData", isDirectory: true)
            .appendingPathComponent(Self.directoryName, isDirectory: true)
        
        self.storage = StorageURLs(
            directoryURL: directoryURL,
            indexURL: directoryURL.appendingPathComponent(Self.indexFileName, isDirectory: false)
        )
        
        loadIndex()
        observeNetworkReachability()
    }
    
    deinit {
        networkMonitor.cancel()
    }
    
    // MARK: - Metadata
    
    func retainMetadata(for url: URL) {
        guard let key = Self.key(for: url) else {
            return
        }
        
        let retainCount = retainCounts[key] ?? 0
        retainCounts[key] = retainCount + 1
        guard retainCount == 0,
              preparedSnapshots[key] == nil else {
            return
        }
        
        requestMetadata(for: url, priority: .preload) { _ in }
    }
    
    func releaseMetadata(for url: URL) {
        guard let key = Self.key(for: url),
              let retainCount = retainCounts[key] else {
            return
        }
        
        guard retainCount > 1 else {
            retainCounts[key] = nil
            preparedSnapshots[key] = nil
            return
        }
        
        retainCounts[key] = retainCount - 1
    }
    
    func requestMetadata(
        for url: URL,
        priority: SiteMetadataRequestPriority = .visible,
        completion: @escaping (SiteMetadataSnapshot?) -> Void
    ) {
        guard let sanitizedURL = URLUtils.sanitizedURL(for: url) else {
            DispatchQueue.main.async {
                completion(nil)
            }
            return
        }
        
        guard isIndexLoaded else {
            pendingRequests.append((sanitizedURL, priority, completion))
            return
        }
        
        let key = sanitizedURL.absoluteString
        let record = records[key]
        guard !shouldFetchMetadata(with: record) else {
            enqueueFetch(for: sanitizedURL, priority: priority, completion: completion)
            return
        }
        
        if let preparedSnapshot = preparedSnapshots[key] {
            DispatchQueue.main.async {
                completion(preparedSnapshot)
            }
            return
        }
        
        provideStoredMetadata(for: key, record: record, completion: completion)
    }
    
    func removeAllMetadata() {
        stateQueue.async {
            try? self.fileManager.removeItem(at: self.storage.directoryURL)
            try? self.fileManager.createDirectory(at: self.storage.directoryURL, withIntermediateDirectories: true)
            DispatchQueue.main.async {
                self.records.removeAll()
            }
        }
    }
    
    // MARK: - Requests
    
    private func shouldFetchMetadata(with record: SiteMetadataRecord?) -> Bool {
        guard let record else {
            return true
        }
        
        let timeSinceLastFetch = Date().timeIntervalSince(record.updatedAt)
        guard record.lastFetchDidSucceed != false else {
            return timeSinceLastFetch > Self.refreshIntervalAfterFailure
        }
        
        let refreshInterval = record.ogImageKey == nil ? Self.refreshIntervalWithoutImage : Self.refreshIntervalWithImage
        return timeSinceLastFetch > refreshInterval
    }
    
    private func provideStoredMetadata(
        for key: String,
        record: SiteMetadataRecord?,
        completion: @escaping (SiteMetadataSnapshot?) -> Void
    ) {
        guard let record else {
            DispatchQueue.main.async {
                completion(nil)
            }
            return
        }
        
        stateQueue.async {
            let snapshot = self.snapshot(for: record)
            DispatchQueue.main.async {
                self.provideMetadata(snapshot, for: key, completion: completion)
            }
        }
    }
    
    private func provideMetadata(
        _ snapshot: SiteMetadataSnapshot?,
        for key: String,
        completion: (SiteMetadataSnapshot?) -> Void
    ) {
        if let snapshot,
           retainCounts[key] != nil {
            preparedSnapshots[key] = snapshot
        }
        
        completion(snapshot)
    }
    
    private func serveAllPendingRequests() {
        let requests = pendingRequests
        pendingRequests.removeAll()
        requests.forEach { request in
            requestMetadata(for: request.url, priority: request.priority, completion: request.completion)
        }
    }
    
    // MARK: - Fetch Queue
    
    private func enqueueFetch(
        for url: URL,
        priority: SiteMetadataRequestPriority,
        completion: @escaping (SiteMetadataSnapshot?) -> Void
    ) {
        let key = url.absoluteString
        if var fetchRequest = fetchRequests[key] {
            fetchRequest.priority = max(fetchRequest.priority, priority)
            fetchRequest.completions.append(completion)
            fetchRequests[key] = fetchRequest
            return
        }
        
        fetchRequests[key] = FetchRequest(url: url, priority: priority, order: nextFetchOrder, completions: [completion])
        nextFetchOrder += 1
        startPendingFetches()
    }
    
    private func startPendingFetches() {
        guard isNetworkReachable else {
            return
        }
        
        let pendingFetchRequests = fetchRequests
            .filter { !activeFetchKeys.contains($0.key) }
            .sorted { lhs, rhs in
                guard lhs.value.priority == rhs.value.priority else {
                    return lhs.value.priority > rhs.value.priority
                }
                
                return lhs.value.order < rhs.value.order
            }
        
        for (key, fetchRequest) in pendingFetchRequests.prefix(maximumConcurrentFetchCount - activeFetchKeys.count) {
            activeFetchKeys.insert(key)
            Task(priority: .utility) {
                let fetchedMetadata = await self.fetchMetadata(for: fetchRequest.url)
                self.finishFetch(for: key, fetchedMetadata: fetchedMetadata)
            }
        }
    }
    
    private func finishFetch(for key: String, fetchedMetadata: FetchedMetadata?) {
        activeFetchKeys.remove(key)
        guard let fetchRequest = fetchRequests.removeValue(forKey: key) else {
            startPendingFetches()
            return
        }
        
        let existingRecord = records[key]
        let keepsExistingMetadata = shouldKeepExistingMetadata(fetchedMetadata: fetchedMetadata, existingRecord: existingRecord)
        let storedMetadata = keepsExistingMetadata ? nil : fetchedMetadata
        let record = updatedRecord(
            for: fetchRequest.url,
            fetchedMetadata: storedMetadata,
            existingRecord: existingRecord,
            lastFetchDidSucceed: fetchedMetadata != nil
        )
        records[key] = record
        storeRecord(record, remoteImage: storedMetadata?.remoteImage, replacing: existingRecord)
        
        let completions = fetchRequest.completions
        let provideToCompletions: (SiteMetadataSnapshot?) -> Void = { snapshot in
            completions.forEach { $0(snapshot) }
        }
        
        if let storedMetadata {
            let snapshot = SiteMetadataSnapshot(
                url: fetchRequest.url,
                finalURL: storedMetadata.finalURL,
                metadata: record.metadata,
                ogImageKey: record.ogImageKey,
                ogImage: storedMetadata.remoteImage?.image
            )
            provideMetadata(snapshot, for: key, completion: provideToCompletions)
        } else {
            provideStoredMetadata(for: key, record: record, completion: provideToCompletions)
        }
        
        startPendingFetches()
    }
    
    private func shouldKeepExistingMetadata(fetchedMetadata: FetchedMetadata?, existingRecord: SiteMetadataRecord?) -> Bool {
        guard let fetchedMetadata else {
            return true
        }
        
        return fetchedMetadata.remoteImage == nil && existingRecord?.ogImageKey != nil
    }
    
    private func observeNetworkReachability() {
        networkMonitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                
                self.isNetworkReachable = path.status == .satisfied
                self.startPendingFetches()
            }
        }
        networkMonitor.start(queue: .global(qos: .utility))
    }
    
    // MARK: - Storage
    
    private func loadIndex() {
        stateQueue.async {
            try? self.fileManager.createDirectory(at: self.storage.directoryURL, withIntermediateDirectories: true)
            let data = try? Data(contentsOf: self.storage.indexURL)
            let storedRecords = data.flatMap { try? JSONDecoder().decode([String: SiteMetadataRecord].self, from: $0) } ?? [:]
            let records = storedRecords.filter { _, record in
                Date().timeIntervalSince(record.updatedAt) <= Self.expirationInterval
            }
            
            if records.count != storedRecords.count {
                let storedImageKeys = storedRecords.values.compactMap(\.ogImageKey)
                self.removeUnreferencedImages(storedImageKeys, records: records)
                self.saveIndex(records)
            }
            
            DispatchQueue.main.async {
                self.records = records
                self.isIndexLoaded = true
                self.serveAllPendingRequests()
            }
        }
    }
    
    private func updatedRecord(
        for url: URL,
        fetchedMetadata: FetchedMetadata?,
        existingRecord: SiteMetadataRecord?,
        lastFetchDidSucceed: Bool
    ) -> SiteMetadataRecord {
        guard let fetchedMetadata else {
            return SiteMetadataRecord(
                url: url.absoluteString,
                finalURL: existingRecord?.finalURL ?? url.absoluteString,
                metadata: existingRecord?.metadata ?? [:],
                ogImageKey: existingRecord?.ogImageKey,
                updatedAt: Date(),
                lastFetchDidSucceed: lastFetchDidSucceed
            )
        }
        
        return SiteMetadataRecord(
            url: url.absoluteString,
            finalURL: fetchedMetadata.finalURL.absoluteString,
            metadata: fetchedMetadata.metadata,
            ogImageKey: fetchedMetadata.remoteImage?.key,
            updatedAt: Date(),
            lastFetchDidSucceed: lastFetchDidSucceed
        )
    }
    
    private func storeRecord(_ record: SiteMetadataRecord, remoteImage: RemoteImage?, replacing existingRecord: SiteMetadataRecord?) {
        let records = records
        stateQueue.async {
            if let remoteImage,
               let imageKey = record.ogImageKey {
                let imageURL = self.imageFileURL(for: imageKey)
                if !self.fileManager.fileExists(atPath: imageURL.path) {
                    try? remoteImage.data.write(to: imageURL, options: .atomic)
                }
            }
            
            if let replacedImageKey = existingRecord?.ogImageKey,
               replacedImageKey != record.ogImageKey {
                self.removeUnreferencedImages([replacedImageKey], records: records)
            }
            
            self.saveIndex(records)
        }
    }
    
    private func saveIndex(_ records: [String: SiteMetadataRecord]) {
        guard let data = try? JSONEncoder().encode(records) else {
            return
        }
        
        try? data.write(to: storage.indexURL, options: .atomic)
    }
    
    private func snapshot(for record: SiteMetadataRecord) -> SiteMetadataSnapshot? {
        guard let url = URL(string: record.url),
              let finalURL = URL(string: record.finalURL) else {
            return nil
        }
        
        return SiteMetadataSnapshot(
            url: url,
            finalURL: finalURL,
            metadata: record.metadata,
            ogImageKey: record.ogImageKey,
            ogImage: record.ogImageKey.flatMap(loadImage)
        )
    }
    
    private func loadImage(for imageKey: String) -> UIImage? {
        guard let data = try? Data(contentsOf: imageFileURL(for: imageKey)),
              let image = ImageUtils.downsampledImage(from: data, maximumPixelSize: Self.maxImagePixelSize) else {
            return nil
        }
        
        return image
    }
    
    private func removeUnreferencedImages(_ imageKeys: [String], records: [String: SiteMetadataRecord]) {
        let retainedImageKeys = Set(records.values.compactMap(\.ogImageKey))
        for imageKey in imageKeys where !retainedImageKeys.contains(imageKey) {
            let imageURL = imageFileURL(for: imageKey)
            if fileManager.fileExists(atPath: imageURL.path) {
                try? fileManager.removeItem(at: imageURL)
            }
        }
    }
    
    private func imageFileURL(for imageKey: String) -> URL {
        storage.directoryURL.appendingPathComponent(Self.imageFilePrefix + imageKey, isDirectory: false)
    }
    
    private static func key(for url: URL) -> String? {
        return URLUtils.sanitizedURL(for: url)?.absoluteString
    }
    
    // MARK: - Fetching
    
    private func fetchMetadata(for url: URL) async -> FetchedMetadata? {
        guard let document = await fetchHTMLDocument(for: url, redirectDepth: 0) else {
            return nil
        }
        
        let remoteImage: RemoteImage?
        if let imageValue = document.metadata["og:image"] ?? document.metadata["twitter:image"],
           let imageURL = URL(string: Self.decodeHTMLEntities(in: imageValue), relativeTo: document.url)?.absoluteURL {
            remoteImage = await fetchRemoteImage(from: imageURL)
        } else {
            remoteImage = nil
        }
        
        return FetchedMetadata(finalURL: document.url, metadata: document.metadata, remoteImage: remoteImage)
    }
    
    private func fetchHTMLDocument(for url: URL, redirectDepth: Int) async -> HTMLDocument? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        
        let headResponse = await withCheckedContinuation { continuation in
            headLoader.load(request) { continuation.resume(returning: $0) }
        }
        guard let (data, response) = headResponse else {
            return nil
        }
        
        let mimeType = (response.mimeType ?? "").lowercased()
        guard mimeType.isEmpty || mimeType.contains("html") || mimeType.contains("xml") else {
            return nil
        }
        
        let finalURL = response.url ?? url
        let canFollowRedirect = redirectDepth < Self.maxRedirectDepth
        let parsedDocument = await performOnParsingQueue { () -> (metadata: [String: String], redirectURL: URL?)? in
            let html = Self.string(from: data, response: response)
            guard !html.isEmpty else {
                return nil
            }
            
            let metaTags = Self.metaTagAttributes(in: html)
            let redirectURL = canFollowRedirect ? Self.metaRefreshRedirectURL(in: metaTags, baseURL: finalURL) : nil
            return (Self.previewMetadata(in: metaTags), redirectURL)
        }
        
        guard let parsedDocument else {
            return nil
        }
        
        if let redirectURL = parsedDocument.redirectURL,
           redirectURL != finalURL {
            return await fetchHTMLDocument(for: redirectURL, redirectDepth: redirectDepth + 1)
        }
        
        return HTMLDocument(metadata: parsedDocument.metadata, url: finalURL)
    }
    
    private func fetchRemoteImage(from url: URL) async -> RemoteImage? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        
        guard let (data, response) = await data(for: request),
              data.count <= Self.maxImageBytes else {
            return nil
        }
        
        return await performOnParsingQueue {
            guard let image = ImageUtils.downsampledImage(from: data, maximumPixelSize: Self.maxImagePixelSize) else {
                return nil
            }
            
            return RemoteImage(image: image, data: data, key: Self.sha256(data), url: response.url ?? url)
        }
    }
    
    private func performOnParsingQueue<Value>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            parsingQueue.async {
                continuation.resume(returning: work())
            }
        }
    }
    
    private func data(for request: URLRequest) async -> (Data, URLResponse)? {
        await withCheckedContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                guard error == nil,
                      let data,
                      let response else {
                    continuation.resume(returning: nil)
                    return
                }
                
                if let httpResponse = response as? HTTPURLResponse,
                   !(200...299).contains(httpResponse.statusCode) {
                    continuation.resume(returning: nil)
                    return
                }
                
                continuation.resume(returning: (data, response))
            }
            task.resume()
        }
    }
    
    // MARK: - HTML Parsing
    
    private nonisolated static func metaTagAttributes(in html: String) -> [[String: String]] {
        let nsHTML = html as NSString
        let matches = Self.metaTagExpression.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        return matches.map { attributes(in: nsHTML.substring(with: $0.range)) }
    }
    
    private nonisolated static func previewMetadata(in metaTags: [[String: String]]) -> [String: String] {
        var result: [String: String] = [:]
        
        for attributes in metaTags {
            let property = (attributes["property"] ?? attributes["name"] ?? "").lowercased()
            let content = attributes["content"] ?? ""
            
            let isPreviewProperty = property.hasPrefix("og:") || property == "twitter:image"
            guard isPreviewProperty,
                  !content.isEmpty else {
                continue
            }
            
            result[property] = decodeHTMLEntities(in: content)
        }
        
        return result
    }
    
    private nonisolated static func attributes(in tag: String) -> [String: String] {
        let nsTag = tag as NSString
        let matches = Self.attributeExpression.matches(in: tag, range: NSRange(location: 0, length: nsTag.length))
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
    
    private nonisolated static func metaRefreshRedirectURL(in metaTags: [[String: String]], baseURL: URL) -> URL? {
        for attributes in metaTags {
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
    
    private nonisolated static func string(from data: Data, response: URLResponse) -> String {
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
    
    private nonisolated static func decodeHTMLEntities(in string: String) -> String {
        string
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }
    
    private nonisolated static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private nonisolated final class HTMLHeadLoader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct Load {
        var data = Data()
        let completion: ((Data, URLResponse)?) -> Void
    }
    
    private static let headEndMarker = Data("</head>".utf8)
    
    private let maxBytes: Int
    private let delegateQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private let configuration: URLSessionConfiguration
    
    private var loads: [Int: Load] = [:]
    
    private lazy var session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
    
    init(configuration: URLSessionConfiguration, maxBytes: Int) {
        self.configuration = configuration
        self.maxBytes = maxBytes
    }
    
    // MARK: - Loading
    
    func load(_ request: URLRequest, completion: @escaping ((Data, URLResponse)?) -> Void) {
        delegateQueue.addOperation {
            let task = self.session.dataTask(with: request)
            self.loads[task.taskIdentifier] = Load(completion: completion)
            task.resume()
        }
    }
    
    private func finish(_ task: URLSessionTask, with result: (Data, URLResponse)?) {
        loads.removeValue(forKey: task.taskIdentifier)?.completion(result)
    }
    
    // MARK: - URLSessionDataDelegate
    
    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            completionHandler(.cancel)
            return
        }
        
        completionHandler(.allow)
    }
    
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let receivedCount = loads[dataTask.taskIdentifier]?.data.count else {
            return
        }
        
        let searchStart = max(receivedCount - Self.headEndMarker.count + 1, 0)
        loads[dataTask.taskIdentifier]?.data.append(data)
        guard let load = loads[dataTask.taskIdentifier] else {
            return
        }
        
        let hasReachedHeadEnd = load.data.range(of: Self.headEndMarker, in: searchStart..<load.data.count) != nil
        let hasReachedLimit = load.data.count >= maxBytes
        guard hasReachedHeadEnd || hasReachedLimit,
              let response = dataTask.response else {
            return
        }
        
        let lastTagEnd = load.data.lastIndex(of: UInt8(ascii: ">")) ?? load.data.endIndex - 1
        finish(dataTask, with: (load.data.prefix(through: lastTagEnd), response))
        dataTask.cancel()
    }
    
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error == nil,
              let data = loads[task.taskIdentifier]?.data,
              let response = task.response else {
            finish(task, with: nil)
            return
        }
        
        finish(task, with: (data, response))
    }
}
