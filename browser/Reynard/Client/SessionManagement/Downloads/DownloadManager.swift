//
//  DownloadManager.swift
//  Reynard
//
//  Created by Minh Ton on 4/12/26.
//

import Foundation
import GeckoView

final class DownloadManager {
    static let shared = DownloadManager()
    
    struct WebExtensionDownloadItem {
        let id: Int
        let fileName: String
        let localFilePath: String
        let mimeType: String?
        let addedAt: Date
    }
    
    private enum CopyResult {
        case completed
        case streamClosed
        case failed
    }
    
    private struct ProgressSample {
        let bytesWritten: Int64
        let timestamp: TimeInterval
    }
    
    private final class FetchDownload {
        let id: UUID
        let initiatorID: UUID
        let url: String
        let isPrivate: Bool
        let destinationURL: URL
        let addedAt: Date
        var mimeType: String?
        var contentLength: Int64?
        var etag: String?
        var response: WebResponse?
        var state: DownloadItemSnapshot.State
        var run: Int
        var downloadedBytes: Int64
        var bytesPerSecond: Int64
        var lastProgressSample: ProgressSample?
        
        init(
            id: UUID,
            initiatorID: UUID,
            url: String,
            isPrivate: Bool,
            destinationURL: URL,
            addedAt: Date,
            mimeType: String?,
            contentLength: Int64?,
            etag: String?,
            response: WebResponse?
        ) {
            self.id = id
            self.initiatorID = initiatorID
            self.url = url
            self.isPrivate = isPrivate
            self.destinationURL = destinationURL
            self.addedAt = addedAt
            self.mimeType = mimeType
            self.contentLength = contentLength
            self.etag = etag
            self.response = response
            self.state = .downloading
            self.run = 0
            self.downloadedBytes = 0
            self.bytesPerSecond = 0
        }
    }
    
    private final class CapturedDownload {
        let id: UUID
        let initiatorID: UUID
        let localFilePath: String
        let sourceURL: URL
        let destinationURL: URL
        let mimeType: String?
        let addedAt: Date
        
        init(
            id: UUID,
            initiatorID: UUID,
            localFilePath: String,
            sourceURL: URL,
            destinationURL: URL,
            mimeType: String?,
            addedAt: Date
        ) {
            self.id = id
            self.initiatorID = initiatorID
            self.localFilePath = localFilePath
            self.sourceURL = sourceURL
            self.destinationURL = destinationURL
            self.mimeType = mimeType
            self.addedAt = addedAt
        }
    }
    
    private let stateQueue = DispatchQueue(label: "com.minh-ton.Reynard.DownloadManager.Queue", qos: .userInitiated)
    private let transferQueue = DispatchQueue(label: "com.minh-ton.Reynard.DownloadManager.TransferQueue", qos: .userInitiated, attributes: .concurrent)
    
    private var fetchDownloads: [UUID: FetchDownload] = [:]
    private var capturedDownloads: [String: CapturedDownload] = [:]
    private var nextWebExtensionDownloadID = 1
    
    // MARK: - Lifecycle
    
    init() {
        stateQueue.sync {
            for entry in DownloadStore.shared.unfinishedEntries {
                let download = self.makeDownload(from: entry)
                self.fetchDownloads[download.id] = download
                if entry.effectiveState == .paused {
                    download.state = .paused
                } else {
                    self.startLocked(download)
                }
            }
        }
    }
    
    // MARK: - Downloads
    
    func currentSnapshot() -> DownloadStoreSnapshot {
        stateQueue.sync {
            makeSnapshotLocked()
        }
    }
    
    func summary(for initiatorID: UUID) -> DownloadStoreSummary {
        stateQueue.sync {
            makeSummaryLocked(for: initiatorID)
        }
    }
    
    // MARK: - Starting Downloads
    
    func startDownload(_ response: WebResponse, fileName: String, isPrivate: Bool, initiatorID: UUID) {
        stateQueue.sync {
            let download = FetchDownload(
                id: UUID(),
                initiatorID: initiatorID,
                url: response.uri,
                isPrivate: isPrivate,
                destinationURL: DownloadStore.shared.makeUniqueDestinationURL(for: fileName),
                addedAt: Date(),
                mimeType: response.mimeType,
                contentLength: response.contentLength,
                etag: response.header("ETag"),
                response: response
            )
            self.fetchDownloads[download.id] = download
            DownloadStore.shared.save(
                self.makePersistedEntry(for: download, state: .inProgress)
            )
            self.startLocked(download)
            self.postDidStartDownload()
            self.postDidChange()
        }
    }
    
    func beginWebExtensionDownload(
        initiatorID: UUID,
        sourceURL: URL,
        fileName: String,
        mimeType: String?
    ) -> WebExtensionDownloadItem {
        return stateQueue.sync {
            let destinationURL = DownloadStore.shared.makeUniqueDestinationURL(for: fileName)
            let localFilePath = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "WebExtension-\(UUID().uuidString)",
                    isDirectory: false
                )
                .path
            let downloadID = self.nextWebExtensionDownloadID
            self.nextWebExtensionDownloadID += 1
            let addedAt = Date()
            
            let active = CapturedDownload(
                id: UUID(),
                initiatorID: initiatorID,
                localFilePath: localFilePath,
                sourceURL: sourceURL,
                destinationURL: destinationURL,
                mimeType: mimeType,
                addedAt: addedAt
            )
            self.capturedDownloads[localFilePath] = active
            DownloadStore.shared.save(
                self.makePersistedEntry(for: active, state: .inProgress)
            )
            self.postDidStartDownload()
            self.postDidChange()
            
            return WebExtensionDownloadItem(
                id: downloadID,
                fileName: destinationURL.lastPathComponent,
                localFilePath: localFilePath,
                mimeType: mimeType,
                addedAt: addedAt
            )
        }
    }
    
    func completeCapturedDownload(localFilePath: String, succeeded: Bool) {
        stateQueue.sync {
            guard let active = self.capturedDownloads.removeValue(forKey: localFilePath) else {
                try? FileManager.default.removeItem(at: URL(fileURLWithPath: localFilePath))
                return
            }
            
            let imported = succeeded && DownloadStore.shared.importFile(
                from: URL(fileURLWithPath: localFilePath),
                to: active.destinationURL
            )
            guard imported else {
                DownloadStore.shared.save(
                    self.makePersistedEntry(for: active, state: .failed)
                )
                self.postDidChange()
                return
            }
            
            let fileSize = DownloadStore.shared.resolvedFileSize(at: active.destinationURL) ?? 0
            DownloadStore.shared.save(
                self.makePersistedEntry(for: active, state: .completed, fileSize: fileSize)
            )
            DownloadStore.shared.markUnviewed(id: active.id, initiatorID: active.initiatorID)
            self.postDidChange()
            self.postDidFinishDownloadLocked()
        }
    }
    
    // MARK: - Download Management
    
    func cancel(id: UUID) {
        stateQueue.async {
            if let download = self.fetchDownloads.removeValue(forKey: id) {
                download.state = .cancelled
                download.response?.body?.close()
                try? FileManager.default.removeItem(at: download.destinationURL)
                DownloadStore.shared.save(
                    self.makePersistedEntry(for: download, state: .cancelled)
                )
                self.postDidChange()
                return
            }
            
            guard let captured = self.capturedDownloads.values.first(where: { $0.id == id }) else {
                return
            }
            
            self.capturedDownloads.removeValue(forKey: captured.localFilePath)
            DownloadStore.shared.save(
                self.makePersistedEntry(for: captured, state: .cancelled)
            )
            self.postDidChange()
        }
    }
    
    func pause(id: UUID) {
        stateQueue.async {
            guard let download = self.fetchDownloads[id],
                  download.state == .downloading else {
                return
            }
            
            download.state = .paused
            download.bytesPerSecond = 0
            download.lastProgressSample = nil
            DownloadStore.shared.save(
                self.makePersistedEntry(for: download, state: .paused)
            )
            self.postDidChange()
        }
    }
    
    func resume(id: UUID) {
        stateQueue.async {
            guard let download = self.fetchDownloads[id],
                  download.state == .paused else {
                return
            }
            
            guard FileManager.default.fileExists(atPath: download.destinationURL.path) else {
                self.fetchDownloads.removeValue(forKey: id)
                DownloadStore.shared.save(
                    self.makePersistedEntry(for: download, state: .failed)
                )
                self.postDidChange()
                return
            }
            
            download.state = .downloading
            DownloadStore.shared.save(
                self.makePersistedEntry(for: download, state: .inProgress)
            )
            self.startLocked(download)
            self.postDidChange()
        }
    }
    
    func retry(id: UUID) {
        stateQueue.async {
            guard let entry = DownloadStore.shared.entry(id: id),
                  entry.effectiveState == .failed else {
                return
            }
            
            let download = self.makeDownload(from: entry)
            self.fetchDownloads[id] = download
            DownloadStore.shared.save(
                self.makePersistedEntry(for: download, state: .inProgress)
            )
            self.startLocked(download)
            self.postDidChange()
        }
    }
    
    // MARK: - Transfers
    
    private func makeDownload(from entry: DownloadStore.PersistedDownloadEntry) -> FetchDownload {
        return FetchDownload(
            id: entry.id,
            initiatorID: UUID(),
            url: entry.sourceURLString,
            isPrivate: entry.isPrivate ?? false,
            destinationURL: DownloadStore.shared.fileURL(for: entry),
            addedAt: entry.addedAt,
            mimeType: entry.mimeType,
            contentLength: nil,
            etag: entry.etag,
            response: nil
        )
    }
    
    private func startLocked(_ download: FetchDownload) {
        download.run += 1
        let run = download.run
        Task {
            await self.performDownload(download, run: run)
        }
    }
    
    private func performDownload(_ download: FetchDownload, run: Int, usesFetch: Bool = false) async {
        let (start, contentLength, cachedResponse) = stateQueue.sync {
            (download.downloadedBytes, download.contentLength, download.response)
        }
        let isResuming = start > 0
        
        if isResuming && start == contentLength {
            stateQueue.sync {
                verifyDownloadLocked(download, run: run)
            }
            return
        }
        
        let fetchesResponse = isResuming || usesFetch || cachedResponse == nil
        let response: WebResponse
        if let cachedResponse, !fetchesResponse {
            response = cachedResponse
        } else {
            var request = WebRequest(uri: download.url)
            if isResuming {
                request.header("Range", "bytes=\(start)-")
            }
            
            guard let fetchedResponse = try? await GeckoWebExecutor.fetch(request, flags: download.isPrivate ? .private : []) else {
                stateQueue.sync {
                    failDownloadLocked(download, run: run)
                }
                return
            }
            response = fetchedResponse
        }
        
        let isBlobOrData = response.uri.hasPrefix("blob:") || response.uri.hasPrefix("data:")
        let statusCode = isBlobOrData ? 200 : response.statusCode
        guard statusCode == 200 || statusCode == 206 else {
            response.body?.close()
            stateQueue.sync {
                download.downloadedBytes = 0
                download.response = nil
                failDownloadLocked(download, run: run)
            }
            return
        }
        
        if isResuming && statusCode == 200 {
            let restarts = stateQueue.sync {
                let hasPartialFile = FileManager.default.fileExists(atPath: download.destinationURL.path)
                let removedPartialFile = hasPartialFile && (try? FileManager.default.removeItem(at: download.destinationURL)) != nil
                guard !hasPartialFile || removedPartialFile else {
                    download.response = nil
                    failDownloadLocked(download, run: run)
                    return false
                }
                
                download.downloadedBytes = 0
                download.contentLength = nil
                download.response = nil
                return true
            }
            
            guard restarts else {
                response.body?.close()
                return
            }
            
            await writeResponseBody(response, to: download, run: run, append: false, usesFetch: fetchesResponse)
            return
        }
        
        if isResuming && response.contentRange?.start != start {
            response.body?.close()
            stateQueue.sync {
                download.downloadedBytes = 0
                download.response = nil
                failDownloadLocked(download, run: run)
            }
            return
        }
        
        await writeResponseBody(response, to: download, run: run, append: isResuming, usesFetch: fetchesResponse)
    }
    
    private func writeResponseBody(
        _ response: WebResponse,
        to download: FetchDownload,
        run: Int,
        append: Bool,
        usesFetch: Bool
    ) async {
        stateQueue.sync {
            download.mimeType = download.mimeType ?? response.mimeType
            download.contentLength = download.contentLength
            ?? response.contentRange?.totalLength
            ?? response.contentLength
            download.etag = response.header("ETag")
        }
        
        let result = await withCheckedContinuation { continuation in
            transferQueue.async {
                continuation.resume(returning: self.copyBody(of: response, to: download, run: run, append: append, usesFetch: usesFetch))
            }
        }
        
        switch result {
        case .completed:
            stateQueue.sync {
                verifyDownloadLocked(download, run: run)
            }
            
        case .streamClosed:
            await performDownload(download, run: run, usesFetch: true)
            
        case .failed:
            stateQueue.sync {
                failDownloadLocked(download, run: run)
            }
        }
    }
    
    private func copyBody(
        of response: WebResponse,
        to download: FetchDownload,
        run: Int,
        append: Bool,
        usesFetch: Bool
    ) -> CopyResult {
        let input = response.body ?? InputStream(data: Data())
        guard let output = OutputStream(url: download.destinationURL, append: append) else {
            input.close()
            return .failed
        }
        
        input.open()
        output.open()
        defer {
            input.close()
            output.close()
        }
        
        var buffer = [UInt8](repeating: 0, count: 32 * 1024)
        while stateQueue.sync(execute: { download.state == .downloading && download.run == run }) {
            let count = input.read(&buffer, maxLength: buffer.count)
            if count < 0 {
                return usesFetch ? .failed : .streamClosed
            }
            if count == 0 {
                break
            }
            
            guard output.write(buffer, maxLength: count) == count else {
                return .failed
            }
            
            stateQueue.sync {
                updateProgressLocked(download, bytesRead: Int64(count))
            }
        }
        
        return .completed
    }
    
    private func verifyDownloadLocked(_ download: FetchDownload, run: Int) {
        guard download.run == run,
              download.state == .downloading else {
            return
        }
        
        if download.downloadedBytes < (download.contentLength ?? 0) {
            failDownloadLocked(download, run: run)
            return
        }
        
        download.state = .completed
        download.response = nil
        fetchDownloads.removeValue(forKey: download.id)
        DownloadStore.shared.save(
            makePersistedEntry(
                for: download,
                state: .completed,
                fileSize: DownloadStore.shared.resolvedFileSize(at: download.destinationURL) ?? download.downloadedBytes
            )
        )
        DownloadStore.shared.markUnviewed(id: download.id, initiatorID: download.initiatorID)
        postDidChange()
        postDidFinishDownloadLocked()
    }
    
    private func failDownloadLocked(_ download: FetchDownload, run: Int) {
        guard download.run == run,
              download.state == .downloading else {
            return
        }
        
        download.state = .failed
        download.response = nil
        fetchDownloads.removeValue(forKey: download.id)
        DownloadStore.shared.save(
            makePersistedEntry(for: download, state: .failed)
        )
        postDidChange()
    }
    
    private func updateProgressLocked(_ download: FetchDownload, bytesRead: Int64) {
        download.downloadedBytes += bytesRead
        
        if let lastProgressSample = download.lastProgressSample,
           ProcessInfo.processInfo.systemUptime - lastProgressSample.timestamp < 0.5 {
            return
        }
        
        updateTransferRate(
            totalBytesWritten: download.downloadedBytes,
            bytesPerSecond: &download.bytesPerSecond,
            lastProgressSample: &download.lastProgressSample
        )
        postDidChange()
    }
    
    private func updateTransferRate(
        totalBytesWritten: Int64,
        bytesPerSecond: inout Int64,
        lastProgressSample: inout ProgressSample?
    ) {
        let now = ProcessInfo.processInfo.systemUptime
        if let previousSample = lastProgressSample {
            let deltaTime = max(now - previousSample.timestamp, 0.001)
            let deltaBytes = max(totalBytesWritten - previousSample.bytesWritten, 0)
            let instantaneousSpeed = Int64(Double(deltaBytes) / deltaTime)
            if bytesPerSecond == 0 {
                bytesPerSecond = instantaneousSpeed
            } else {
                let smoothedSpeed = (Double(bytesPerSecond) * 0.65) + (Double(instantaneousSpeed) * 0.35)
                bytesPerSecond = Int64(smoothedSpeed)
            }
        }
        lastProgressSample = ProgressSample(bytesWritten: totalBytesWritten, timestamp: now)
    }
    
    // MARK: - Persisted Entries
    
    private func makePersistedEntry(
        for download: FetchDownload,
        state: DownloadStore.PersistedDownloadState,
        fileSize: Int64 = 0
    ) -> DownloadStore.PersistedDownloadEntry {
        return DownloadStore.PersistedDownloadEntry(
            id: download.id,
            fileName: download.destinationURL.lastPathComponent,
            relativePath: download.destinationURL.lastPathComponent,
            sourceURLString: download.url,
            mimeType: download.mimeType,
            fileSize: fileSize,
            addedAt: download.addedAt,
            isPrivate: download.isPrivate,
            etag: download.etag,
            state: state
        )
    }
    
    private func makePersistedEntry(
        for download: CapturedDownload,
        state: DownloadStore.PersistedDownloadState,
        fileSize: Int64 = 0
    ) -> DownloadStore.PersistedDownloadEntry {
        return DownloadStore.PersistedDownloadEntry(
            id: download.id,
            fileName: download.destinationURL.lastPathComponent,
            relativePath: download.destinationURL.lastPathComponent,
            sourceURLString: download.sourceURL.absoluteString,
            mimeType: download.mimeType,
            fileSize: fileSize,
            addedAt: download.addedAt,
            isPrivate: nil,
            etag: nil,
            state: state
        )
    }
    
    // MARK: - Snapshots
    
    private func makeSnapshotLocked() -> DownloadStoreSnapshot {
        let fetchItems = fetchDownloads.values
            .map { download in
                DownloadItemSnapshot(
                    id: download.id,
                    fileName: download.destinationURL.lastPathComponent,
                    fileURL: nil,
                    sourceURL: URL(string: download.url) ?? download.destinationURL,
                    mimeType: download.mimeType,
                    state: download.state,
                    canPause: true,
                    fileExists: true,
                    totalBytes: download.contentLength,
                    downloadedBytes: download.downloadedBytes,
                    bytesPerSecond: download.bytesPerSecond,
                    addedAt: download.addedAt
                )
            }
        
        let capturedItems = capturedDownloads.values
            .map { active in
                return DownloadItemSnapshot(
                    id: active.id,
                    fileName: active.destinationURL.lastPathComponent,
                    fileURL: nil,
                    sourceURL: active.sourceURL,
                    mimeType: active.mimeType,
                    state: .downloading,
                    canPause: false,
                    fileExists: true,
                    totalBytes: nil,
                    downloadedBytes: 0,
                    bytesPerSecond: 0,
                    addedAt: active.addedAt
                )
            }
        
        let activeItems = (fetchItems + capturedItems)
            .sorted { $0.addedAt > $1.addedAt }
        
        return DownloadStoreSnapshot(items: activeItems + DownloadStore.shared.finishedItems())
    }
    
    private func makeSummaryLocked(for initiatorID: UUID) -> DownloadStoreSummary {
        let activeProgress = fetchDownloads.values
            .filter { $0.initiatorID == initiatorID }
            .map { ($0.contentLength, $0.downloadedBytes) }
        + capturedDownloads.values
            .filter { $0.initiatorID == initiatorID }
            .map { _ in (Int64?.none, Int64(0)) }
        let hasUnknownExpectedBytes = activeProgress.contains { $0.0 == nil }
        let totalExpectedBytes = activeProgress.reduce(Int64(0)) { partialResult, item in
            partialResult + max(item.0 ?? 0, 0)
        }
        let totalDownloadedBytes = activeProgress.reduce(Int64(0)) { partialResult, item in
            partialResult + min(item.1, item.0 ?? item.1)
        }
        let aggregateProgress: Float
        if totalExpectedBytes > 0 && !hasUnknownExpectedBytes {
            aggregateProgress = Float(totalDownloadedBytes) / Float(totalExpectedBytes)
        } else {
            aggregateProgress = 0
        }
        
        return DownloadStoreSummary(
            activeCount: activeProgress.count,
            aggregateProgress: min(max(aggregateProgress, 0), 1),
            hasUnviewedCompletedDownloads: DownloadStore.shared.hasUnviewedDownloads(for: initiatorID)
        )
    }
    
    // MARK: - Notifications
    
    private func postDidChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .downloadStoreDidChange, object: self)
        }
    }
    
    private func postDidStartDownload() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .downloadStoreDidStartDownload, object: self)
        }
    }
    
    private func postDidFinishDownloadLocked() {
        guard fetchDownloads.isEmpty, capturedDownloads.isEmpty else {
            return
        }
        
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .downloadStoreDidFinishLastDownload, object: self)
        }
    }
}
