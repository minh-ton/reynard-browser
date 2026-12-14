//
//  TabBarDropExpansionView.swift
//  Reynard
//
//  Created by Minh Ton on 14/12/26.
//

import UIKit

protocol TabBarDropSessionTracking: AnyObject {
    func beginTrackingDropSession(_ session: UIDropSession)
    func endTrackingDropSession(_ session: UIDropSession)
}

final class TabBarDropExpansionView: UIView {
    weak var delegate: TabBarDropSessionTracking?
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        layer.hitTestsAsOpaque = true
        addInteraction(UIDropInteraction(delegate: self))
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard event?.isDragEvent == true else {
            return false
        }
        
        return super.point(inside: point, with: event)
    }
}

extension TabBarDropExpansionView: UIDropInteractionDelegate {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        return session.localDragSession?.items.contains { $0.draggedTab != nil } ?? false
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
        delegate?.beginTrackingDropSession(session)
    }
    
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
        delegate?.endTrackingDropSession(session)
    }
}
