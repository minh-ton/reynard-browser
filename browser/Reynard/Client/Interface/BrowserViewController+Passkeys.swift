//
//  BrowserViewController+Passkeys.swift
//  Reynard
//
//  Created by Minh Ton on 10/12/26.
//

import GeckoView
import UIKit

extension BrowserViewController: PasskeyControllerDelegate {
    func passkeyController(_ controller: PasskeyController, didChangeConditionalRequestOf session: GeckoSession) {
        guard session === tabManager.selectedTab?.session else {
            return
        }
        
        updatePasskeyActionBar()
    }
    
    // MARK: - Action Bar
    
    func updatePasskeyActionBar() {
        let hasConditionalRequest = tabManager.selectedTab.map {
            sessionManager.passkeyController.hasConditionalRequest(of: $0.session)
        } ?? false
        
        if hasConditionalRequest && !browserChrome.isShowingActionBar {
            browserChrome.showActionBar(.passkey, animated: true)
        } else if !hasConditionalRequest && browserChrome.isShowingPasskey {
            browserChrome.dismissActionBar(animated: true)
        }
    }
}
