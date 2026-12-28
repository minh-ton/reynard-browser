//
//  BrowserUpdates.swift
//  Reynard
//
//  Created by Minh Ton on 21/4/26.
//

import Foundation

final class BrowserUpdates: NSObject {
    static let shared = BrowserUpdates()
    
    private(set) var hasUpdate: Bool = false
    private(set) var isUnsupported: Bool = false
    private(set) var latestVersion: String = ""
    private(set) var updateEntry: [String: Any]?
    private(set) var sourceData: Data?
    var cachedReleaseNotes: NSAttributedString?
    var needsOutdatedVersionAlert = false
    
    var installedThroughTrollStore: Bool {
        let containerPath = Bundle.main.bundlePath + "/.."
        let hasTrollStoreMarker = access(containerPath + "/_TrollStore", F_OK) == 0
        let hasTrollStoreLiteMarker = access(containerPath + "/_TrollStoreLite", F_OK) == 0
        return hasTrollStoreMarker || hasTrollStoreLiteMarker
    }
    
    var isJailbreakBuild: Bool {
        let markerPath = Bundle.main.bundlePath + "/jb_ptrace_jit"
        return access(markerPath, F_OK) == 0
    }
    
    private var versionListKey: String {
        if isJailbreakBuild {
            return "jailbroken"
        }
        return installedThroughTrollStore ? "trollstore" : "versions"
    }
    
    private static let sourceURL = "https://github.com/JellyFangThunderBucket/Reynard-Fang/releases/latest/download/source.json"
    private static let versionListKeys = ["versions", "trollstore", "jailbroken"]
    
    private override init() {
        super.init()
        
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let sideloadIPA = docs.appendingPathComponent("Reynard.ipa")
        try? FileManager.default.removeItem(at: sideloadIPA)
        
        fetchUpdates()
    }
    
    private func fetchUpdates() {
        DispatchQueue.global(qos: .background).async {
            guard let url = URL(string: Self.sourceURL),
                  let data = try? Data(contentsOf: url) else { return }
            
            self.sourceData = data
            
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let apps = json["apps"] as? [[String: Any]],
                  let firstApp = apps.first(where: { ($0["bundleIdentifier"] as? String) == "com.jellyfangthunderbucket.ReynardFang" }),
                  let versions = firstApp[self.versionListKey] as? [[String: Any]] else { return }
            
            let currentVersionStr = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0").replacingOccurrences(of: "-dev", with: "")
            
            let allVersions = Self.versionListKeys.flatMap { firstApp[$0] as? [[String: Any]] ?? [] }
            let newerReleaseDates = allVersions
                .filter { Self.isUpdate($0, over: currentVersionStr) }
                .compactMap(Self.releaseDate)
            guard let firstNewerReleaseDate = newerReleaseDates.min() else { return }
            let isOutdated = Self.hasElapsed(months: 2, since: firstNewerReleaseDate)
            
            let updateEntries = versions.filter { entry in
                return Self.isUpdate(entry, over: currentVersionStr) && Self.isSupportedOnDevice(entry)
            }
            let updateEntry = updateEntries.max { entry, otherEntry in
                let version = entry["version"] as? String ?? ""
                let otherVersion = otherEntry["version"] as? String ?? ""
                return Self.isVersion(otherVersion, greaterThan: version)
            }
            
            if let updateEntry,
               let updateVersionStr = updateEntry["version"] as? String {
                DispatchQueue.main.async {
                    self.hasUpdate = true
                    self.latestVersion = updateVersionStr
                    self.updateEntry = updateEntry
                    self.needsOutdatedVersionAlert = isOutdated
                    NotificationCenter.default.post(name: .appUpdateAvailable, object: nil)
                }
                return
            }
            
            guard Self.hasElapsed(months: 1, since: firstNewerReleaseDate) else { return }
            
            DispatchQueue.main.async {
                self.isUnsupported = true
                self.needsOutdatedVersionAlert = isOutdated
                NotificationCenter.default.post(name: .appVersionUnsupported, object: nil)
            }
        }
    }
    
    private static func isUpdate(_ entry: [String: Any], over currentVersion: String) -> Bool {
        guard let version = entry["version"] as? String else {
            return false
        }
        return isVersion(version, greaterThan: currentVersion)
    }
    
    private static func isSupportedOnDevice(_ entry: [String: Any]) -> Bool {
        guard let minOSVersion = entry["minOSVersion"] as? String else {
            return true
        }
        
        let systemVersion = ProcessInfo.processInfo.operatingSystemVersion
        let systemVersionStr = "\(systemVersion.majorVersion).\(systemVersion.minorVersion).\(systemVersion.patchVersion)"
        return !isVersion(minOSVersion, greaterThan: systemVersionStr)
    }
    
    private static func hasElapsed(months: Int, since date: Date) -> Bool {
        guard let expiryDate = Calendar.current.date(byAdding: .month, value: months, to: date) else {
            return false
        }
        return Date() >= expiryDate
    }
    
    private static func releaseDate(of entry: [String: Any]) -> Date? {
        guard let dateStr = entry["date"] as? String else {
            return nil
        }
        return ISO8601DateFormatter().date(from: dateStr)
    }
    
    private static func isVersion(_ v1: String, greaterThan v2: String) -> Bool {
        let parts1 = v1.split(separator: ".").compactMap { Int($0) }
        let parts2 = v2.split(separator: ".").compactMap { Int($0) }
        
        let maxCount = max(parts1.count, parts2.count)
        for i in 0..<maxCount {
            let p1 = i < parts1.count ? parts1[i] : 0
            let p2 = i < parts2.count ? parts2[i] : 0
            if p1 > p2 { return true }
            if p1 < p2 { return false }
        }
        return false
    }
}
