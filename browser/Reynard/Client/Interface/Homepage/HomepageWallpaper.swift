//
//  HomepageWallpaper.swift
//  Reynard
//
//  Created by Minh Ton on 13/8/26.
//

import ImageIO
import UIKit

enum HomepageWallpaper {
    private(set) static var image: UIImage?
    private static var usesLightForeground = false
    private static var imageGeneration = 0
    private static let thumbnailLoadingQueue = DispatchQueue(
        label: "com.minh-ton.Reynard.HomepageWallpaper.ThumbnailLoadingQueue",
        qos: .userInitiated
    )
    private static let imageLoadingQueue = DispatchQueue(
        label: "com.minh-ton.Reynard.HomepageWallpaper.ImageLoadingQueue",
        qos: .background
    )
    
    static func loadImage() {
        let imageURL = imageURL
        let generation = imageGeneration
        let storedUsesLightForeground = Prefs.HomepageSettings.wallpaperUsesLightForeground
        thumbnailLoadingQueue.async {
            guard let imageSource = CGImageSourceCreateWithURL(imageURL as CFURL, nil) else {
                return
            }
            
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, nil) {
                DispatchQueue.main.async {
                    setLoadedImage(
                        UIImage(cgImage: thumbnail),
                        usesLightForeground: storedUsesLightForeground ?? false,
                        generation: generation
                    )
                }
            }
            
            imageLoadingQueue.async {
                guard let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
                    return
                }
                
                let image = UIImage(cgImage: cgImage)
                let usesLightForeground = storedUsesLightForeground ?? ImageUtils.usesLightForeground(for: image)
                DispatchQueue.main.async {
                    if storedUsesLightForeground == nil {
                        Prefs.HomepageSettings.wallpaperUsesLightForeground = usesLightForeground
                    }
                    
                    setLoadedImage(image, usesLightForeground: usesLightForeground, generation: generation)
                }
            }
        }
    }
    
    static func foregroundColor(for contentMode: HomepageContentMode) -> UIColor {
        guard !contentMode.isDetached,
              Prefs.HomepageSettings.showsWallpaper,
              image != nil else {
            return .label
        }
        return usesLightForeground ? .white : .black
    }
    
    static func save(_ wallpaper: ImageUtils.JPEGImage) throws {
        try ImageUtils.writeImageData(wallpaper.data, to: imageURL)
        imageGeneration += 1
        image = UIImage(data: wallpaper.data)
        usesLightForeground = wallpaper.usesLightForeground
        Prefs.HomepageSettings.wallpaperUsesLightForeground = wallpaper.usesLightForeground
        NotificationCenter.default.post(name: .homepageSettingsDidChange, object: nil)
    }
    
    private static func setLoadedImage(_ image: UIImage, usesLightForeground: Bool, generation: Int) {
        guard generation == imageGeneration else {
            return
        }
        
        self.image = image
        self.usesLightForeground = usesLightForeground
        NotificationCenter.default.post(name: .homepageSettingsDidChange, object: nil)
    }
    
    private static var imageURL: URL {
        guard let applicationSupportDirectoryURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            fatalError("Application Support directory is unavailable")
        }
        return applicationSupportDirectoryURL
            .appendingPathComponent("AppData", isDirectory: true)
            .appendingPathComponent("Homepage", isDirectory: true)
            .appendingPathComponent("Wallpaper.jpg", isDirectory: false)
    }
}
