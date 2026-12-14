//
//  TabBarContainerMask.swift
//  Reynard
//
//  Created by Minh Ton on 14/12/26.
//

import UIKit

final class TabBarContainerMask: UIView {
    override class var layerClass: AnyClass {
        return CAShapeLayer.self
    }
    
    private var shapeLayer: CAShapeLayer {
        return layer as! CAShapeLayer
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        shapeLayer.fillRule = .evenOdd
        shapeLayer.fillColor = UIColor.black.cgColor
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func action(for layer: CALayer, forKey event: String) -> CAAction? {
        guard event == "path",
              let animation = super.action(for: layer, forKey: "backgroundColor") as? CABasicAnimation else {
            return super.action(for: layer, forKey: event)
        }
        
        animation.keyPath = event
        animation.fromValue = shapeLayer.path
        animation.toValue = nil
        return animation
    }
    
    func update(containerBounds: CGRect, excludedPillFrame pillFrame: CGRect?) {
        bounds = containerBounds
        center = CGPoint(x: containerBounds.midX, y: containerBounds.midY)
        
        let path = UIBezierPath(rect: containerBounds)
        if let pillFrame {
            path.append(UIBezierPath(roundedRect: pillFrame, cornerRadius: TabBarItemView.contentCornerRadius))
        }
        
        shapeLayer.path = path.cgPath
    }
}
