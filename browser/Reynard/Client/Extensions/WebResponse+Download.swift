//
//  WebResponse+Download.swift
//  Reynard
//
//  Created by Minh Ton on 4/12/26.
//

import Foundation
import GeckoView

extension WebResponse {
    var mimeType: String? {
        return header("Content-Type")?
            .components(separatedBy: ";")
            .first?
            .trimmingCharacters(in: .whitespaces)
    }
    
    var contentLength: Int64? {
        return header("Content-Length")
            .flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
            .flatMap { $0 < 0 ? nil : $0 }
    }
    
    var contentRange: (start: Int64, totalLength: Int64?)? {
        guard let contentRange = header("Content-Range"),
              let groups = captureGroups(of: "^bytes\\s+(\\d+)-\\d+/(\\d+|\\*)$", in: contentRange),
              let start = groups[0].flatMap({ Int64($0) }) else {
            return nil
        }
        
        return (start, groups[1].flatMap { Int64($0) })
    }
    
    var suggestedFileName: String? {
        guard let contentDisposition = header("Content-Disposition") else {
            return nil
        }
        
        if let groups = captureGroups(of: "filename\\*\\s*=\\s*utf-8'[^']*'([^;\\s]*)", in: contentDisposition),
           let fileName = groups[0]?.removingPercentEncoding {
            return fileName
        }
        
        guard let groups = captureGroups(of: "filename\\s*=\\s*(?:\"((?:\\\\.|[^\"\\\\])*)\"|([^;]*))", in: contentDisposition) else {
            return nil
        }
        
        if let quotedFileName = groups[0] {
            return quotedFileName.replacingOccurrences(of: "\\\\(.)", with: "$1", options: .regularExpression)
        }
        return groups[1]
    }
    
    private func captureGroups(of pattern: String, in value: String) -> [String?]? {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = expression.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) else {
            return nil
        }
        
        return (1..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: value).map { String(value[$0]) }
        }
    }
}
