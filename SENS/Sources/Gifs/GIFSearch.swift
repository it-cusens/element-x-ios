//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// What the screen with the GIFs shows.
@Observable final class GIFSearch {
    enum Results: Equatable {
        case loading
        case found([Giphy.Picture])
        case failed(Giphy.Failure)
    }
    
    /// A new one starts a search. The same words can be searched again after a failure.
    struct Request: Hashable {
        var words = ""
        var attempt = 0
    }
    
    /// What the member is typing.
    var text = "" {
        didSet {
            if text.isBlank, !request.words.isEmpty {
                request = Request()
            }
        }
    }
    
    private(set) var request = Request()
    private(set) var results = Results.loading
    
    /// Shown again once the search field is empty, without asking GIPHY again.
    @ObservationIgnored private var popular: [Giphy.Picture]?
    private let giphy: Giphy
    
    init(giphy: Giphy) {
        self.giphy = giphy
    }
    
    func search() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if words != request.words {
            request = Request(words: words)
        } else if case .failed = results {
            tryAgain()
        }
    }
    
    func tryAgain() {
        request.attempt += 1
    }
    
    /// Loads the pictures for the current request.
    func load() async {
        let request = request
        if request.words.isEmpty, let popular {
            results = .found(popular)
            return
        }
        
        results = .loading
        do {
            let pictures = try await giphy.pictures(for: request.words)
            guard request == self.request else { return }
            if request.words.isEmpty {
                popular = pictures
            }
            results = .found(pictures)
        } catch let failure as Giphy.Failure {
            guard request == self.request else { return }
            results = .failed(failure)
        } catch {
            // The screen was closed, or the member is already searching for something else.
        }
    }
}
