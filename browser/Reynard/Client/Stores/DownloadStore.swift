//
//  DownloadStore.swift
//  Reynard
//
//  Created by Minh Ton on 2/4/26.
//

import Foundation
import UniformTypeIdentifiers
import MobileCoreServices

struct DownloadStoreSummary {
    let activeCount: Int
    let aggregateProgress: Float
    let hasUnviewedCompletedDownloads: Bool
    
    var showsToolbarButton: Bool {
        return activeCount > 0 || hasUnviewedCompletedDownloads
    }
}

struct DownloadStoreSnapshot {
    let items: [DownloadItemSnapshot]
}

nonisolated struct DownloadItemSnapshot {
    enum State: Equatable {
        case downloading
        case paused
        case cancelled
        case failed
        case completed
    }
    
    let id: UUID
    let fileName: String
    let fileURL: URL?
    let sourceURL: URL
    let mimeType: String?
    let state: State
    let canPause: Bool
    let fileExists: Bool
    let totalBytes: Int64?
    let downloadedBytes: Int64
    let bytesPerSecond: Int64
    let addedAt: Date
}

final class DownloadStore {
    static let shared = DownloadStore()
    
    enum PersistedDownloadState: String, Codable {
        case inProgress = "active"
        case paused
        case cancelled
        case completed
        case failed
    }
    
    struct PersistedDownloadEntry: Codable {
        let id: UUID
        let fileName: String
        let relativePath: String
        let sourceURLString: String
        let mimeType: String?
        let fileSize: Int64
        let addedAt: Date
        let isPrivate: Bool?
        let etag: String?
        var state: PersistedDownloadState?
        
        var effectiveState: PersistedDownloadState {
            return state ?? .completed
        }
        
        var isUnfinished: Bool {
            return effectiveState == .inProgress || effectiveState == .paused
        }
    }
    
    private struct StorageURLs {
        let downloadsDirectoryURL: URL
        let appDataDirectoryURL: URL
        let manifestFileURL: URL
    }
    
    private let fileManager: FileManager
    private let storage: StorageURLs
    private let stateQueue = DispatchQueue(label: "com.minh-ton.Reynard.DownloadStore.Queue", qos: .userInitiated)
    
    private var persistedDownloads: [PersistedDownloadEntry] = []
    private var unviewedDownloadInitiatorIDs: [UUID: UUID] = [:]
    
    // MARK: - Lifecycle
    
    init() {
        self.fileManager = .default
        
        guard let documentsDirectoryURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            fatalError("Documents directory is unavailable")
        }
        
        guard let applicationSupportDirectoryURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            fatalError("Application Support directory is unavailable")
        }
        
        let downloadsDirectoryURL = documentsDirectoryURL.appendingPathComponent("Downloads", isDirectory: true)
        let appDataDirectoryURL = applicationSupportDirectoryURL.appendingPathComponent("AppData", isDirectory: true)
        let manifestFileURL = appDataDirectoryURL.appendingPathComponent("DownloadStore", isDirectory: false)
        self.storage = StorageURLs(
            downloadsDirectoryURL: downloadsDirectoryURL,
            appDataDirectoryURL: appDataDirectoryURL,
            manifestFileURL: manifestFileURL
        )
        
        stateQueue.sync {
            self.prepareStorageLocked()
            self.loadPersistedDownloadsLocked()
        }
    }
    
    // MARK: - Downloads
    
    var unfinishedEntries: [PersistedDownloadEntry] {
        stateQueue.sync {
            persistedDownloads.filter(\.isUnfinished)
        }
    }
    
    func entry(id: UUID) -> PersistedDownloadEntry? {
        stateQueue.sync {
            persistedDownloads.first { $0.id == id }
        }
    }
    
    func save(_ entry: PersistedDownloadEntry) {
        stateQueue.sync {
            if let index = persistedDownloads.firstIndex(where: { $0.id == entry.id }) {
                persistedDownloads[index] = entry
            } else {
                persistedDownloads.insert(entry, at: 0)
            }
            savePersistedDownloadsLocked()
        }
    }
    
    func existingFileURL(for url: String, etag: String?) -> URL? {
        stateQueue.sync {
            persistedDownloads
                .filter { $0.effectiveState == .completed && $0.sourceURLString == url && $0.etag == etag }
                .map(fileURL(for:))
                .last { fileManager.fileExists(atPath: $0.path) }
        }
    }
    
    func finishedItems() -> [DownloadItemSnapshot] {
        stateQueue.sync {
            persistedDownloads.compactMap { entry -> DownloadItemSnapshot? in
                guard !entry.isUnfinished else {
                    return nil
                }
                
                let fileURL = fileURL(for: entry)
                let isCompleted = entry.effectiveState == .completed
                let itemState: DownloadItemSnapshot.State
                if entry.effectiveState == .cancelled {
                    itemState = .cancelled
                } else if isCompleted {
                    itemState = .completed
                } else {
                    itemState = .failed
                }
                return DownloadItemSnapshot(
                    id: entry.id,
                    fileName: entry.fileName,
                    fileURL: isCompleted ? fileURL : nil,
                    sourceURL: URL(string: entry.sourceURLString) ?? storage.downloadsDirectoryURL,
                    mimeType: entry.mimeType,
                    state: itemState,
                    canPause: false,
                    fileExists: isCompleted && fileManager.fileExists(atPath: fileURL.path),
                    totalBytes: isCompleted ? entry.fileSize : nil,
                    downloadedBytes: isCompleted ? entry.fileSize : 0,
                    bytesPerSecond: 0,
                    addedAt: entry.addedAt
                )
            }
        }
    }
    
    func removeDownload(id: UUID) {
        stateQueue.async {
            guard let index = self.persistedDownloads.firstIndex(where: { $0.id == id }) else {
                return
            }
            
            let entry = self.persistedDownloads.remove(at: index)
            let fileURL = self.fileURL(for: entry)
            
            if self.fileManager.fileExists(atPath: fileURL.path) {
                try? self.fileManager.removeItem(at: fileURL)
            }
            
            self.savePersistedDownloadsLocked()
            self.postDidChange()
        }
    }
    
    func clearCompletedDownloadFiles(since startDate: Date? = nil) {
        stateQueue.async {
            let removedDownloads = self.persistedDownloads.filter { entry in
                guard !entry.isUnfinished else {
                    return false
                }
                return startDate.map { entry.addedAt >= $0 } ?? true
            }
            let removedIDs = Set(removedDownloads.map(\.id))
            self.persistedDownloads.removeAll { removedIDs.contains($0.id) }
            
            let fileURLs: [URL]
            if startDate == nil {
                let unfinishedFileNames = Set(self.persistedDownloads.filter(\.isUnfinished).map(\.relativePath))
                fileURLs = ((try? self.fileManager.contentsOfDirectory(
                    at: self.storage.downloadsDirectoryURL,
                    includingPropertiesForKeys: nil
                )) ?? []).filter { !unfinishedFileNames.contains($0.lastPathComponent) }
            } else {
                fileURLs = removedDownloads.map(self.fileURL(for:))
            }
            
            for fileURL in Set(fileURLs) {
                try? self.fileManager.removeItem(at: fileURL)
            }
            
            if !self.fileManager.fileExists(atPath: self.storage.downloadsDirectoryURL.path) {
                try? self.fileManager.createDirectory(
                    at: self.storage.downloadsDirectoryURL,
                    withIntermediateDirectories: true
                )
            }
            
            self.savePersistedDownloadsLocked()
            self.postDidChange()
        }
    }
    
    // MARK: - Unviewed Downloads
    
    func markUnviewed(id: UUID, initiatorID: UUID) {
        stateQueue.sync {
            unviewedDownloadInitiatorIDs[id] = initiatorID
        }
    }
    
    func hasUnviewedDownloads(for initiatorID: UUID) -> Bool {
        stateQueue.sync {
            persistedDownloads.contains {
                unviewedDownloadInitiatorIDs[$0.id] == initiatorID
            }
        }
    }
    
    func markCompletedAsViewed() {
        stateQueue.async {
            guard !self.unviewedDownloadInitiatorIDs.isEmpty else {
                return
            }
            
            self.unviewedDownloadInitiatorIDs.removeAll()
            self.postDidChange()
        }
    }
    
    // MARK: - Persistence
    
    private func prepareStorageLocked() {
        try? fileManager.createDirectory(at: storage.downloadsDirectoryURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: storage.appDataDirectoryURL, withIntermediateDirectories: true)
        
        guard !fileManager.fileExists(atPath: storage.manifestFileURL.path) else {
            return
        }
        
        let emptyManifest = (try? JSONEncoder().encode([PersistedDownloadEntry]())) ?? Data("[]".utf8)
        fileManager.createFile(atPath: storage.manifestFileURL.path, contents: emptyManifest)
    }
    
    private func loadPersistedDownloadsLocked() {
        guard let data = try? Data(contentsOf: storage.manifestFileURL) else {
            persistedDownloads = []
            savePersistedDownloadsLocked()
            return
        }
        
        if data.isEmpty {
            persistedDownloads = []
            savePersistedDownloadsLocked()
            return
        }
        
        if let entries = try? JSONDecoder().decode([PersistedDownloadEntry].self, from: data) {
            persistedDownloads = entries.sorted { $0.addedAt > $1.addedAt }
            return
        }
        
        persistedDownloads = []
        savePersistedDownloadsLocked()
    }
    
    private func savePersistedDownloadsLocked() {
        guard let data = try? JSONEncoder().encode(persistedDownloads.sorted { $0.addedAt > $1.addedAt }) else {
            return
        }
        
        try? data.write(to: storage.manifestFileURL, options: .atomic)
    }
    
    // MARK: - Files
    
    var availableCapacity: Int64? {
        return try? storage.downloadsDirectoryURL
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }
    
    func fileURL(for entry: PersistedDownloadEntry) -> URL {
        return storage.downloadsDirectoryURL.appendingPathComponent(entry.relativePath, isDirectory: false)
    }
    
    func resolvedFileName(
        suggestedFileName: String?,
        sourceURL: URL,
        mimeType: String?
    ) -> String {
        let initialName = sanitizedFileName(
            suggestedFileName: suggestedFileName,
            sourceURL: sourceURL
        )
        
        guard URL(fileURLWithPath: initialName).pathExtension.isEmpty,
              let mimeType,
              let contentType = UTTypeCreatePreferredIdentifierForTag(
                kUTTagClassMIMEType,
                mimeType as CFString,
                nil
              )?.takeRetainedValue(),
              let preferredExtension = UTTypeCopyPreferredTagWithClass(
                contentType,
                kUTTagClassFilenameExtension
              )?.takeRetainedValue() as String? else {
            return initialName
        }
        
        return "\(initialName).\(preferredExtension)"
    }
    
    func makeUniqueDestinationURL(for fileName: String) -> URL {
        stateQueue.sync {
            prepareStorageLocked()
            
            let candidateURL = storage.downloadsDirectoryURL.appendingPathComponent(fileName, isDirectory: false)
            let activeNames = Set(
                persistedDownloads.filter(\.isUnfinished).map { $0.relativePath.lowercased() }
            )
            
            guard !fileManager.fileExists(atPath: candidateURL.path), !activeNames.contains(fileName.lowercased()) else {
                let fileURL = URL(fileURLWithPath: fileName)
                let baseName = fileURL.deletingPathExtension().lastPathComponent
                let extensionName = fileURL.pathExtension
                
                for index in 2...10_000 {
                    let candidateName: String
                    if extensionName.isEmpty {
                        candidateName = "\(baseName) \(index)"
                    } else {
                        candidateName = "\(baseName) \(index).\(extensionName)"
                    }
                    
                    let duplicateURL = storage.downloadsDirectoryURL.appendingPathComponent(candidateName, isDirectory: false)
                    if !fileManager.fileExists(atPath: duplicateURL.path), !activeNames.contains(candidateName.lowercased()) {
                        return duplicateURL
                    }
                }
                
                return storage.downloadsDirectoryURL.appendingPathComponent(UUID().uuidString, isDirectory: false)
            }
            
            return candidateURL
        }
    }
    
    func importFile(from sourceURL: URL, to destinationURL: URL) -> Bool {
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            return false
        }
        
        do {
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            
            do {
                try fileManager.moveItem(at: sourceURL, to: destinationURL)
            } catch {
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
                try? fileManager.removeItem(at: sourceURL)
            }
            
            return true
        } catch {
            try? fileManager.removeItem(at: destinationURL)
            return false
        }
    }
    
    func resolvedFileSize(at url: URL) -> Int64? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else {
            return nil
        }
        
        return size.int64Value
    }
    
    private func sanitizedFileName(suggestedFileName: String?, sourceURL: URL) -> String {
        let fallbackName = sourceURL.lastPathComponent.isEmpty
        ? NSLocalizedString("Download", comment: "")
        : sourceURL.lastPathComponent
        let candidateName: String
        if let suggestedFileName = suggestedFileName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !suggestedFileName.isEmpty {
            candidateName = suggestedFileName
        } else {
            candidateName = fallbackName
        }
        return sanitizeFileName(candidateName)
    }
    
    private func sanitizeFileName(_ value: String) -> String {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalidCharacters = CharacterSet(charactersIn: "/:\n\r")
        let sanitized = trimmedValue
            .components(separatedBy: invalidCharacters)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        
        return sanitized.isEmpty ? NSLocalizedString("Download", comment: "") : sanitized
    }
    
    // MARK: - Notifications
    
    private func postDidChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .downloadStoreDidChange, object: self)
        }
    }
}
