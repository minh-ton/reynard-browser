//
//  UICollectionViewCell+HomepageBanner.swift
//  Reynard
//
//  Created by Minh Ton on 15/12/26.
//

import UIKit

extension UICollectionViewCell {
    func applyBannerAlpha(_ alpha: CGFloat, blurView: UIVisualEffectView, effect: UIVisualEffect, fadingViews: [UIView]) {
        self.alpha = 1
        blurView.effect = alpha < 1 ? nil : effect
        fadingViews.forEach { $0.alpha = alpha }
    }
}
