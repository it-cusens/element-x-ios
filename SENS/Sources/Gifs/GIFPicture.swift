//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import Kingfisher
import SwiftUI

/// A GIF from GIPHY that fills its frame.
struct GIFPicture: View {
    let gif: GIFLink
    let isPlaying: Bool
    var onSize: (CGSize) -> Void = { _ in }
    var onFailure: () -> Void = { }
    
    var body: some View {
        KFAnimatedImage(gif.url)
            .targetCache(GIFLoader.memory)
            .cacheMemoryOnly()
            .downloader(GIFLoader.downloader)
            .cancelOnDisappear(true)
            .placeholder { Color.compound.bgSubtleSecondary }
            .onSuccess { onSize($0.image.size) }
            .onFailure { error in
                guard !error.isTaskCancelled else { return }
                onFailure()
            }
            .configure { view in
                view.autoPlayAnimatedImage = isPlaying
                view.contentMode = .scaleAspectFill
                view.clipsToBounds = true
            }
            .id(isPlaying) // `configure` only applies to a new view.
    }
}

/// Loads GIFs from GIPHY and keeps them in memory only, for as long as they're looked at. GIPHY's rules don't allow copies.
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
    
    private static let sizeLimit = GIFSizeLimit() // The downloader doesn't keep it.
}

/// Stops a download before it starts if the picture is so large that it could only be meant to do harm.
final nonisolated class GIFSizeLimit: ImageDownloaderDelegate, Sendable {
    func imageDownloader(_ downloader: ImageDownloader, didReceive response: URLResponse) async -> URLSession.ResponseDisposition {
        (1...10_000_000).contains(response.expectedContentLength) ? .allow : .cancel
    }
}
