//
//  ImagePreviewLoader.swift
//  Reynard
//
//  Created by Minh Ton on 16/6/26.
//

import GeckoView
import UIKit

struct ImagePreviewLoader {
    static func image(from url: URL, in tab: Tab) async -> UIImage? {
        if url.isFileURL {
            return UIImage(contentsOfFile: url.path)
        }
        
        if url.scheme?.lowercased() == "data" {
            return imageFromDataURL(url.absoluteString)
        }
        
        var request = WebRequest(uri: url.absoluteString)
        request.referrer = tab.url
        let flags: GeckoFetchFlags = tab.isPrivate ? .private : []
        guard let body = try? await GeckoWebExecutor.fetch(request, flags: flags).body,
              let data = await data(from: body) else {
            return nil
        }
        return UIImage(data: data)
    }
    
    private static func data(from stream: InputStream) async -> Data? {
        return await Task.detached {
            stream.open()
            defer { stream.close() }
            
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 64 * 1024)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count < 0 {
                    return nil
                }
                if count == 0 {
                    return data
                }
                data.append(buffer, count: count)
            }
        }.value
    }
    
    private static func imageFromDataURL(_ value: String) -> UIImage? {
        guard let commaIndex = value.firstIndex(of: ",") else {
            return nil
        }
        
        let payload = value[value.index(after: commaIndex)...]
        let data: Data?
        if value[..<commaIndex].lowercased().contains(";base64") {
            data = Data(base64Encoded: String(payload))
        } else {
            data = String(payload).removingPercentEncoding?.data(using: .utf8)
        }
        
        guard let data else {
            return nil
        }
        return UIImage(data: data)
    }
}
