//
//  SearchResultCache.swift
//  Reynard
//
//  Created by Minh Ton on 23/12/26.
//

import Foundation

struct SearchResultCache<Value> {
    private let countLimit: Int
    private var values: [String: Value] = [:]
    private var queries: [String] = []
    
    init(countLimit: Int) {
        self.countLimit = countLimit
    }
    
    func value(for query: String) -> Value? {
        return values[query]
    }
    
    mutating func insert(_ value: Value, for query: String) {
        queries.removeAll { $0 == query }
        queries.append(query)
        values[query] = value
        
        if queries.count > countLimit {
            values[queries.removeFirst()] = nil
        }
    }
    
    mutating func removeAll() {
        values.removeAll()
        queries.removeAll()
    }
}
