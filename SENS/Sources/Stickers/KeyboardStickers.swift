//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// The iPhone's keyboard has stickers too. It puts them into the text, where Element loses them: they arrive empty, or as "OBJ".
// So they're taken out of the text and sent as pictures, the way a pasted picture is, which also keeps them encrypted.

extension UITextView {
    /// Takes the keyboard's stickers out of the text and returns them as pictures to send.
    func takeStickers() -> [NSItemProvider] {
        var stickers = [(range: NSRange, picture: NSItemProvider)]()
        textStorage.enumerateAttributes(in: NSRange(location: 0, length: textStorage.length)) { attributes, range, _ in
            let data: Data? = if let sticker = attributes[.adaptiveImageGlyph] as? NSAdaptiveImageGlyph {
                sticker.imageContent
            } else if let sticker = attributes[.attachment] as? NSTextAttachment, !sticker.isElements {
                sticker.contents ?? sticker.fileWrapper?.regularFileContents ?? sticker.image?.pngData()
            } else {
                nil
            }
            // One that can't be read stays in the text, where the member sees it.
            if let picture = data.flatMap(NSItemProvider.init(sticker:)) {
                stickers.append((range, picture))
            }
        }
        guard !stickers.isEmpty else { return [] }
        
        let cursor = selectedRange.location
        for sticker in stickers.reversed() {
            textStorage.deleteCharacters(in: sticker.range)
        }
        let removedBeforeCursor = stickers.map(\.range).filter { $0.location < cursor }.map(\.length).reduce(0, +)
        selectedRange = NSRange(location: max(0, cursor - removedBeforeCursor), length: 0)
        undoManager?.removeAllActions() // They would count on places in the text that have moved.
        
        return stickers.map(\.picture)
    }
}

extension UIPasteboard {
    /// The sticker that was copied, if it is one. There's a JPEG of it as well, which Element would take, but it's black around the sticker.
    var sticker: NSItemProvider? {
        types.first { $0.hasSuffix("sticker") }
            .flatMap { data(forPasteboardType: $0) }
            .flatMap(NSItemProvider.init(sticker:))
    }
}

nonisolated extension URL {
    fileprivate static let stickerPrefix = "sticker-"
    
    /// Whether the picture was a sticker, which stays transparent in its small version too.
    var isSticker: Bool {
        lastPathComponent.hasPrefix(Self.stickerPrefix)
    }
}

private extension NSItemProvider {
    /// A sticker comes as HEIC, in several sizes, which not every app can show. PNG works everywhere.
    convenience init?(sticker: Data) {
        guard let source = CGImageSourceCreateWithData(sticker as CFData, nil),
              let largest = (0..<CGImageSourceGetCount(source)).max(by: { source.width(at: $0) < source.width(at: $1) }),
              let picture = CGImageSourceCreateImageAtIndex(source, largest, nil),
              let png = UIImage(cgImage: picture).pngData() else {
            MXLog.error("Failed reading a sticker from the keyboard")
            return nil
        }
        self.init(item: png as NSData, typeIdentifier: UTType.png.identifier)
        // Two stickers may not get the same name, because they are files in the same folder on their way.
        suggestedName = URL.stickerPrefix + UUID().uuidString.prefix(8).lowercased()
    }
}

private extension CGImageSource {
    func width(at index: Int) -> Int {
        let properties = CGImageSourceCopyPropertiesAtIndex(self, index, nil) as? [CFString: Any]
        return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
    }
}

private extension NSTextAttachment {
    /// Whether Element put it into the text itself, such as the name of a person.
    var isElements: Bool {
        self is PillTextAttachment || self is EmoticonTextAttachment
    }
}
