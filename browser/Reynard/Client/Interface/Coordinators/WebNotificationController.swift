//
//  WebNotificationController.swift
//  Reynard
//
//  Created by Minh Ton on 6/12/26.
//

import GeckoView
import UserNotifications

final class WebNotificationController: NSObject, GeckoWebNotificationDelegate, UNUserNotificationCenterDelegate {
    static let shared = WebNotificationController()
    
    private let notificationCenter = UNUserNotificationCenter.current()
    private var notifications: [String: WebNotification] = [:]
    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    
    // MARK: - Lifecycle
    
    func start() {
        notificationCenter.delegate = self
        GeckoRuntime.webNotificationController.delegate = self
        refreshAuthorizationStatus()
    }
    
    private func refreshAuthorizationStatus() {
        notificationCenter.getNotificationSettings { settings in
            DispatchQueue.main.async {
                self.authorizationStatus = settings.authorizationStatus
            }
        }
    }
    
    // MARK: - GeckoWebNotificationDelegate
    
    func showNotification(_ notification: WebNotification) {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.subtitle = notification.source
        content.body = notification.text
        content.sound = notification.silent ? nil : .default
        let request = UNNotificationRequest(identifier: notification.tag, content: content, trigger: nil)
        
        notificationCenter.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            self.refreshAuthorizationStatus()
            
            guard granted else {
                DispatchQueue.main.async {
                    notification.dismiss()
                }
                return
            }
            
            self.notificationCenter.add(request) { error in
                DispatchQueue.main.async {
                    guard error == nil else {
                        notification.dismiss()
                        return
                    }
                    
                    self.notifications[notification.tag] = notification
                    notification.show()
                }
            }
        }
    }
    
    func closeNotification(withTag tag: String) {
        notifications.removeValue(forKey: tag)
        notificationCenter.removeDeliveredNotifications(withIdentifiers: [tag])
    }
    
    // MARK: - UNUserNotificationCenterDelegate
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .list, .sound])
        } else {
            completionHandler([.alert, .sound])
        }
    }
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let tag = response.notification.request.identifier
        DispatchQueue.main.async {
            self.notifications.removeValue(forKey: tag)?.click()
            completionHandler()
        }
    }
}
