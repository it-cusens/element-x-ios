//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import ImageIO
import Kingfisher
import SwiftUI

/// A GIF from GIPHY that fills its frame.
struct GIFPicture: View {
    let gif: GIFLink
    let isPlaying: Bool
    var onSize: (CGSize) -> Void = { _ in }
    var onFailure: () -> Void = { }
    
    @State private var player = Player()
    
    var body: some View {
        KFAnimatedImage(gif.url)
            .targetCache(GIFLoader.memory)
            .cacheMemoryOnly()
            .downloader(GIFLoader.downloader)
            .redirectHandler { redirect in
                // Only to GIPHY, or a sender could learn from another server who reads the message.
                let address = redirect.newRequest.url?.absoluteString ?? ""
                redirect.completionHandler(GIFLink(address: address, size: nil) == nil ? nil : redirect.newRequest)
            }
            .cancelOnDisappear(true)
            .placeholder { Color.compound.bgSubtleSecondary }
            .onSuccess { onSize($0.image.size) }
            .onFailure { error in
                guard !error.isTaskCancelled else { return }
                onFailure()
            }
            .configure { [player] view in
                view.contentMode = .scaleAspectFill
                view.clipsToBounds = true
                player.view = view
                player.play(isPlaying)
            }
            .onChange(of: isPlaying) { player.play(isPlaying) }
    }
    
    /// Stops the GIF and lets it go on. A new view instead could have to load it again.
    private final class Player {
        weak var view: AnimatedImageView?
        
        func play(_ isPlaying: Bool) {
            view?.autoPlayAnimatedImage = isPlaying
            if isPlaying {
                view?.startAnimating()
            } else {
                view?.stopAnimating()
            }
        }
    }
}

/// Loads GIFs from GIPHY and keeps some of them in memory. GIPHY's rules don't allow copies.
enum GIFLoader {
    static let memory: ImageCache = {
        let cache = ImageCache(name: "SENS.GIFs")
        cache.memoryStorage.config.countLimit = 40
        return cache
    }()
    
    static let downloader: ImageDownloader = {
        let downloader = ImageDownloader(name: "SENS.GIFs")
        downloader.sessionConfiguration = .giphy
        downloader.delegate = sizeLimit
        return downloader
    }()
    
    /// The sizes of GIFs that came without one, so that the messages around them only move the first time.
    static var sizes: [URL: CGSize] = [:]
    
    private static let sizeLimit = GIFSizeLimit() // The downloader doesn't keep it.
}

/// Refuses a picture that is so large that it could only be meant to do harm.
final nonisolated class GIFSizeLimit: ImageDownloaderDelegate, Sendable {
    /// Before it's loaded.
    func imageDownloader(_ downloader: ImageDownloader, didReceive response: URLResponse) async -> URLSession.ResponseDisposition {
        (1...10_000_000).contains(response.expectedContentLength) ? .allow : .cancel
    }
    
    /// Before it's drawn: a small file can hold a picture that needs more memory than the phone has.
    func imageDownloader(_ downloader: ImageDownloader, didDownload data: Data, for url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              max(width, height) <= 2000 else { return nil }
        return data
    }
}
