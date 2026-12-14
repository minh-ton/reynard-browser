//
//  TabBarLiftPreview.swift
//  Reynard
//
//  Created by Minh Ton on 14/12/26.
//

import UIKit

final class TabBarLiftPreview: UIView {
    private enum UX {
        static let shadowMargin: CGFloat = 8
        static let shadowOpacity: Float = 0.2
        static let shadowRadius: CGFloat = 3
        static let shadowOffset = CGSize(width: 0, height: 1)
    }
    
    init(itemView: TabBarItemView) {
        let margin = UX.shadowMargin
        super.init(frame: itemView.bounds.insetBy(dx: -margin, dy: -margin))
        itemView.frame.origin = CGPoint(x: margin, y: margin)
        
        let pillView = UIView(frame: itemView.frame.inset(by: TabBarItemView.contentInsets))
        pillView.backgroundColor = UIColor { traitCollection in
            return traitCollection.userInterfaceStyle == .dark ? .darkGray : .white
        }
        pillView.layer.cornerRadius = TabBarItemView.contentCornerRadius
        pillView.layer.cornerCurve = .continuous
        pillView.layer.shadowColor = UIColor.black.cgColor
        pillView.layer.shadowOpacity = UX.shadowOpacity
        pillView.layer.shadowRadius = UX.shadowRadius
        pillView.layer.shadowOffset = UX.shadowOffset
        pillView.layer.shadowPath = UIBezierPath(
            roundedRect: pillView.bounds,
            cornerRadius: TabBarItemView.contentCornerRadius
        ).cgPath
        
        addSubview(pillView)
        addSubview(itemView)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
