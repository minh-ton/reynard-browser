//
//  UIView+RenderedImage.swift
//  Reynard
//
//  Created by Minh Ton on 11/12/26.
//

import UIKit

extension UIView {
    private typealias ImageFromRectFunction = @convention(c) (AnyObject, Selector, CGRect) -> Unmanaged<UIImage>?
    private typealias IOSurfaceGetter = @convention(c) (AnyObject, Selector) -> UnsafeMutableRawPointer?
    private typealias CreateImageFromIOSurfaceFunction = @convention(c) (UnsafeMutableRawPointer) -> Unmanaged<CGImage>?
    
    private static let createImageFromIOSurface = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "UICreateCGImageFromIOSurface")
        .map { unsafeBitCast($0, to: CreateImageFromIOSurfaceFunction.self) }
    
    func renderedImage() -> UIImage? {
        let imageFromRectSelector = Selector(("_imageFromRect:"))
        let imageFromRect = unsafeBitCast(method(for: imageFromRectSelector), to: ImageFromRectFunction.self)
        guard let image = imageFromRect(self, imageFromRectSelector, bounds)?.takeUnretainedValue() else {
            return nil
        }
        
        let ioSurfaceSelector = Selector(("ioSurface"))
        let getIOSurface = unsafeBitCast(image.method(for: ioSurfaceSelector), to: IOSurfaceGetter.self)
        guard let ioSurface = getIOSurface(image, ioSurfaceSelector),
              let cgImage = Self.createImageFromIOSurface?(ioSurface)?.takeRetainedValue() else {
            return image
        }
        
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
    }
}
