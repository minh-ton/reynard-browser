//
//  LaunchState.swift
//  Reynard
//
//  Created by Minh Ton on 18/12/26.
//

import Foundation

enum LaunchState {
    private static var hasCompletedLaunch = false
    private static var actionBlocks: [() -> Void] = []
    
    static func doAfterUIBecomesActive(_ block: @escaping () -> Void) {
        guard hasCompletedLaunch else {
            actionBlocks.append(block)
            return
        }
        
        block()
    }
    
    static func applicationUIDidBecomeActive() {
        guard !hasCompletedLaunch else {
            return
        }
        
        hasCompletedLaunch = true
        DispatchQueue.main.async {
            let blocks = actionBlocks
            actionBlocks.removeAll()
            blocks.forEach { $0() }
        }
    }
}
