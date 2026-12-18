//
//  HomepageBackdropCapturing.swift
//  Reynard
//
//  Created by Minh Ton on 18/12/26.
//

import UIKit

protocol HomepageBackdropCapturing: AnyObject {
    func setBackdropCaptureView(_ captureView: UIView, groupName: String)
}

extension UIVisualEffectView {
    func setHomepageBackdropCaptureView(_ captureView: UIView, groupName: String) {
        guard _capture() !== captureView else {
            return
        }
        
        _setGroupName(groupName)
        _setCapture(captureView)
    }
    
    func setHomepageIconBackdropCaptureView(_ captureView: UIView, groupName: String) {
        if _capture() !== captureView {
            _setCapture(captureView)
        }
        
        _setGroupName(groupName)
    }
}
