//
//  GeckoRuntime.swift
//  Reynard
//
//  Created by Minh Ton on 1/2/26.
//

import Foundation
import UIKit

public protocol GeckoScreenOrientationDelegate: AnyObject {
    func lockScreenOrientation(
        to requestedOrientations: UIInterfaceOrientationMask,
        completion: @escaping (GeckoOrientationLockResult) -> Void
    )
    func unlockScreenOrientation()
}

public final class GeckoScreenOrientationController {
    public weak var delegate: GeckoScreenOrientationDelegate?
}

public protocol GeckoExternalResponseDelegate: AnyObject {
    @MainActor
    func onExternalResponse(response: ExternalResponseInfo) async -> Bool
    func onExternalResponseProgress(localFilePath: String, bytesReceived: Int64) -> Bool
    func onExternalResponseComplete(localFilePath: String, succeeded: Bool)
}

public final class GeckoExternalResponseController: GeckoEventListenerInternal {
    public weak var delegate: GeckoExternalResponseDelegate?
    private let dispatcher = GeckoEventDispatcherWrapper.lookup(byName: "GeckoViewExternalResponse")
    
    init() {
        for event in [ContentEvents.externalResponse, .externalResponseProgress, .externalResponseComplete] {
            dispatcher.addListener(type: event.rawValue, listener: self)
        }
    }
    
    @MainActor
    func handleMessage(type: String, message: [String: Any?]?) async throws -> Any? {
        switch ContentEvents(rawValue: type) {
        case .externalResponse:
            guard let response = ExternalResponseInfo(dispatcher: dispatcher, payload: message) else {
                return false
            }
            return await delegate?.onExternalResponse(response: response) ?? false
            
        case .externalResponseProgress:
            guard let localFilePath = message?["localFilePath"] as? String else {
                return false
            }
            return delegate?.onExternalResponseProgress(
                localFilePath: localFilePath,
                bytesReceived: PayloadValue.int64(message?["bytesReceived"]) ?? 0
            ) ?? false
            
        case .externalResponseComplete:
            guard let localFilePath = message?["localFilePath"] as? String else {
                return nil
            }
            delegate?.onExternalResponseComplete(
                localFilePath: localFilePath,
                succeeded: message?["succeeded"] as? Bool ?? false
            )
            return nil
            
        default:
            throw GeckoHandlerError("unknown message \(type)")
        }
    }
}

class GeckoRuntimeImpl: NSObject, SwiftGeckoViewRuntime {
    func runtimeDispatcher() -> any SwiftEventDispatcher {
        return GeckoEventDispatcherWrapper.runtimeInstance
    }
    
    func dispatcher(byName name: UnsafePointer<CChar>) -> any SwiftEventDispatcher {
        return GeckoEventDispatcherWrapper.lookup(byName: String(cString: name))
    }
    
    @objc(childProcessDidStartWithPID:processType:)
    func childProcessDidStart(withPID pid: Int32, processType: String) {
        // Update jetsam limit for the child process
        updateJetsamControl(pid)
        
        NotificationCenter.default.post(
            name: Notification.Name("GeckoRuntime.ChildProcessDidStart"),
            object: nil,
            userInfo: [
                "pid": NSNumber(value: pid),
                "processType": processType
            ]
        )
    }
    
    func lockScreenOrientation(
        _ orientationMask: UInt,
        completion: @escaping (GeckoOrientationLockResult) -> Void
    ) {
        let requestedOrientations = UIInterfaceOrientationMask(rawValue: orientationMask)
        DispatchQueue.main.async {
            guard let delegate = GeckoRuntime.orientationController.delegate else {
                completion(.notSupported)
                return
            }
            delegate.lockScreenOrientation(
                to: requestedOrientations,
                completion: completion
            )
        }
    }
    
    func unlockScreenOrientation() {
        DispatchQueue.main.async {
            GeckoRuntime.orientationController.delegate?.unlockScreenOrientation()
        }
    }
}

public class GeckoRuntime {
    static let runtime = GeckoRuntimeImpl()
    public static let orientationController = GeckoScreenOrientationController()
    public static let externalResponseController = GeckoExternalResponseController()
    
    public static var version: String {
        return GeckoRuntimeBridge.version()
    }
    
    public static func setLocale(acceptLanguages: String) {
        GeckoEventDispatcherWrapper.runtimeInstance.dispatch(
            type: "GeckoView:SetLocale",
            message: [
                "acceptLanguages": acceptLanguages
            ]
        )
    }
    
    public static func setDefaultPrefs(_ preferences: [String: Any]) {
        GeckoEventDispatcherWrapper.runtimeInstance.dispatch(
            type: "GeckoView:SetDefaultPrefs",
            message: preferences
        )
    }
    
    public static func dispatchEvent(type: String, message: [String: Any?]? = nil) {
        GeckoEventDispatcherWrapper.runtimeInstance.dispatch(
            type: type,
            message: message
        )
    }
    
    public static func main(
        argc: Int32,
        argv: UnsafeMutablePointer<UnsafeMutablePointer<Int8>?>
    ) {
        MainProcessInit(argc, argv, runtime)
    }
    
    public static func childMain(
        xpcConnection: xpc_connection_t,
        process: GeckoProcessExtension
    ) {
        ChildProcessInit(xpcConnection, process, runtime)
    }
}
