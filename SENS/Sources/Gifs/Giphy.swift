//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Algorithms
import Foundation

/// Searches for GIFs at GIPHY.
///
/// GIPHY's rules want the phone to ask it directly, without a server of ours in between, and to keep no answers.
/// All phones together have 100 requests an hour, so there's one for each search and none while the member types.
nonisolated struct Giphy {
    struct Picture: Hashable, Identifiable {
        let id: String
        /// What the picture shows, in English.
        let description: String
        /// A small one for the list.
        let preview: GIFLink
        /// The one to send, with about 2 MB at most.
        let gif: GIFLink
    }
    
    enum Failure: Error {
        /// All requests of this hour are used up.
        case tooManySearches
        case noAnswer
    }
    
    /// `nil` in builds without a key.
    static let main = Giphy(key: Bundle.main.object(forInfoDictionaryKey: "giphyAPIKey") as? String)
    
    private let key: String
    private let urlSession: URLSession
    
    init?(key: String?, urlSession: URLSession = URLSession(configuration: .giphy)) {
        guard let key, !key.isEmpty else { return nil }
        self.key = key
        self.urlSession = urlSession
    }
    
    /// - Parameter words: What to search for. Without any, these are the GIFs that are popular at the moment.
    func pictures(for words: String) async throws -> [Picture] {
        var query = [URLQueryItem(name: "api_key", value: key),
                     URLQueryItem(name: "limit", value: "30"),
                     URLQueryItem(name: "rating", value: "g")]
        if !words.isEmpty {
            query += [URLQueryItem(name: "q", value: String(words.prefix(50))), // GIPHY's limit
                      URLQueryItem(name: "lang", value: Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) })]
        }
        let address: URL = words.isEmpty ? "https://api.giphy.com/v1/gifs/trending" : "https://api.giphy.com/v1/gifs/search"
        
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(from: address.appending(queryItems: query))
        } catch {
            try Task.checkCancellation()
            // Not the error itself: it names the address, with the words and the key.
            MXLog.error("[SENS] GIPHY can't be reached: \((error as? URLError)?.code.rawValue ?? 0)")
            throw Failure.noAnswer
        }
        
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status != 429 else { throw Failure.tooManySearches }
        guard status == 200, let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            MXLog.error("[SENS] GIPHY's answer can't be used: \(status)")
            throw Failure.noAnswer
        }
        return answer.data.compactMap(Picture.init).uniqued(on: \.id)
    }
}

nonisolated extension URLSessionConfiguration {
    /// Keeps nothing on the phone, and doesn't tell GIPHY more than it has to.
    static var giphy: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        // No cookies, by which GIPHY could tell that two requests come from the same phone.
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        // iOS would send the app's name, even for someone who only receives a GIF.
        configuration.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0"]
        configuration.timeoutIntervalForRequest = 20
        return configuration
    }
}

// MARK: - GIPHY's answer

private nonisolated struct Answer: Decodable {
    struct Item: Decodable {
        let id: String
        let title: String?
        let altText: String?
        let images: Images
        
        enum CodingKeys: String, CodingKey {
            case id, title, images
            case altText = "alt_text"
        }
    }
    
    struct Images: Decodable {
        let fixedWidth: Image?
        let downsized: Image?
        
        enum CodingKeys: String, CodingKey {
            case downsized
            case fixedWidth = "fixed_width"
        }
    }
    
    /// Now and then GIPHY leaves one out, or sends it empty. "downsized" is empty for about one GIF in seven, all of them large.
    struct Image: Decodable {
        let url: String?
        let width: String?
        let height: String?
        
        var link: GIFLink? {
            guard let url, let width = width.flatMap(Double.init), let height = height.flatMap(Double.init), width > 0, height > 0 else { return nil }
            return GIFLink(address: url, size: .init(width: width, height: height))
        }
    }
    
    let data: [Item]
}

private nonisolated extension Giphy.Picture {
    init?(_ item: Answer.Item) {
        guard let preview = item.images.fixedWidth?.link else { return nil }
        let description = [item.altText, item.title].compactMap(\.self).first { !$0.isBlank }
        self.init(id: item.id, description: description ?? "GIF", preview: preview, gif: item.images.downsized?.link ?? preview)
    }
}
