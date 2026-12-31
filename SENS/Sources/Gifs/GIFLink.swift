//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The address of a GIF at GIPHY. A message with a GIF holds nothing else.
///
/// GIPHY's rules don't allow copies of its pictures, so our server never gets one: every phone loads the picture from GIPHY.
nonisolated struct GIFLink: Hashable {
    let url: URL
    /// The picture's size in pixels, so that the messages around it don't move once it's there. Links from other apps don't have it.
    let size: CGSize?
    
    /// - Parameters:
    ///   - address: The address as GIPHY gives it. Its rules ask to keep it as it is.
    ///   - size: The picture's size in pixels.
    /// - Returns: `nil` for every other address, because a sender could learn from it who reads the message, and where.
    init?(address: String, size: CGSize?) {
        guard address.hasPrefix("https://"),
              address.utf8.count <= 1000,
              let components = URLComponents(string: address, encodingInvalidCharacters: false),
              components.host?.wholeMatch(of: /(media[0-9]*|i)\.giphy\.com/) != nil,
              components.user == nil, components.password == nil, components.port == nil,
              components.path.hasSuffix(".gif"),
              let url = components.url else { return nil }
        self.url = url
        if let size, (1...10000).contains(size.width), (1...10000).contains(size.height), (0.2...5).contains(size.width / size.height) {
            self.size = size
        } else {
            self.size = nil
        }
    }
    
    /// - Parameter message: The text of a message.
    /// - Returns: `nil` if there's anything but one address of a GIF in it.
    init?(message: String) {
        // Nearly every message ends here, and this is asked each time one is drawn.
        guard message.hasPrefix("https://") else { return nil }
        let parts = message.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        self.init(address: String(parts[0]), size: parts.count == 2 ? CGSize(pixels: parts[1]) : nil)
    }
    
    /// The text of a message with this GIF. The size stands behind "#", which phones and browsers don't send to GIPHY.
    var message: String {
        guard let size else { return url.absoluteString }
        return "\(url.absoluteString)#\(Int(size.width))x\(Int(size.height))"
    }
    
    /// The same for apps that show formatted messages, so that notifications, lists and Element on a computer say "GIF" and not the long address.
    var html: String {
        let address = message.replacing("&", with: "&amp;").replacing("\"", with: "&quot;").replacing("<", with: "&lt;")
        return "<a href=\"\(address)\">GIF</a>"
    }
}

private nonisolated extension CGSize {
    /// - Parameter pixels: For example "480x270".
    init?(pixels: Substring) {
        let sides = pixels.split(separator: "x", omittingEmptySubsequences: false).map { Int($0) }
        guard sides.count == 2, let width = sides[0], let height = sides[1] else { return nil }
        self.init(width: width, height: height)
    }
}

// MARK: - In a conversation

nonisolated extension TextRoomTimelineItemContent {
    var gif: GIFLink? {
        guard let gif = GIFLink(message: body) else { return nil }
        // Other apps show the formatted text. If it says something else, members would see different messages.
        // Without one, formattedBody holds the address itself.
        if formattedBodyHTMLString != nil, let formattedBody, String(formattedBody.characters).trimmingCharacters(in: .whitespacesAndNewlines) != "GIF" {
            return nil
        }
        return gif
    }
}

nonisolated extension String {
    /// The text of a message for lists and searches, which would show the long address of a GIF.
    var withoutGIFAddress: String {
        GIFLink(message: self) == nil ? self : "GIF"
    }
}

nonisolated extension EventBasedTimelineItemProtocol {
    var isGIF: Bool {
        (self as? TextRoomTimelineItem)?.content.gif != nil
    }
}
