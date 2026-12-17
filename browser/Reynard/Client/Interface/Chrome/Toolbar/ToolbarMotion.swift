//
//  ToolbarMotion.swift
//  Reynard
//
//  Created by Minh Ton on 16/12/26.
//

import UIKit

enum ToolbarMotion {
    private enum UX {
        static let defaultCurveControlPoint1 = CGPoint(x: 0.25, y: 0.1)
        static let defaultCurveControlPoint2 = CGPoint(x: 0.25, y: 1)
        static let defaultSpringMass: CGFloat = 3
        static let defaultSpringStiffness: CGFloat = 1000
        static let defaultSpringDamping: CGFloat = 500
        static let curveSolverIterations = 32
        static let curveSolverTolerance: CGFloat = 0.0001
    }
    
    static func defaultCurveProgress(at fraction: CGFloat) -> CGFloat {
        func bezier(_ t: CGFloat, _ p1: CGFloat, _ p2: CGFloat) -> CGFloat {
            let inverse = 1 - t
            return 3 * inverse * inverse * t * p1 + 3 * inverse * t * t * p2 + t * t * t
        }
        
        var lowerBound: CGFloat = 0
        var upperBound: CGFloat = 1
        var parameter = fraction
        for _ in 0..<UX.curveSolverIterations {
            let x = bezier(parameter, UX.defaultCurveControlPoint1.x, UX.defaultCurveControlPoint2.x)
            if abs(x - fraction) < UX.curveSolverTolerance {
                break
            }
            if x < fraction {
                lowerBound = parameter
            } else {
                upperBound = parameter
            }
            parameter = (lowerBound + upperBound) / 2
        }
        return bezier(parameter, UX.defaultCurveControlPoint1.y, UX.defaultCurveControlPoint2.y)
    }
    
    static func defaultSpringRemainder(at time: CGFloat) -> CGFloat {
        let discriminant = sqrt(
            UX.defaultSpringDamping * UX.defaultSpringDamping
            - 4 * UX.defaultSpringMass * UX.defaultSpringStiffness
        )
        let fastRoot = (-UX.defaultSpringDamping - discriminant) / (2 * UX.defaultSpringMass)
        let slowRoot = (-UX.defaultSpringDamping + discriminant) / (2 * UX.defaultSpringMass)
        return (slowRoot * exp(fastRoot * time) - fastRoot * exp(slowRoot * time)) / (slowRoot - fastRoot)
    }
    
    static func criticallyDampedSpring(
        displacement: CGFloat,
        velocity: CGFloat,
        response: CGFloat,
        time: CGFloat
    ) -> (displacement: CGFloat, velocity: CGFloat) {
        let frequency = 2 * .pi / response
        let decay = exp(-frequency * time)
        let slope = velocity + frequency * displacement
        return (
            (displacement + slope * time) * decay,
            (slope - frequency * (displacement + slope * time)) * decay
        )
    }
}
