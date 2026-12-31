//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing
import UniformTypeIdentifiers

struct KeyboardStickersTests {
    @Test("A sticker is taken out of the text and becomes a transparent picture, and the cursor stays where it was")
    func stickerInText() async throws {
        let textView = UITextView()
        let text = NSMutableAttributedString(string: "Salut!")
        try text.insert(NSAttributedString(attachment: NSTextAttachment(data: makeSticker(size: 40), ofType: UTType.png.identifier)), at: 5)
        textView.attributedText = text
        textView.selectedRange = NSRange(location: 6, length: 0)
        
        let stickers = textView.takeStickers()
        #expect(textView.text == "Salut!")
        #expect(textView.selectedRange == NSRange(location: 5, length: 0))
        #expect(stickers.count == 1)
        
        let file = try #require(await stickers.first?.storeData())
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(file.lastPathComponent.wholeMatch(of: /sticker-[0-9a-f]{8}\.png/) != nil)
        #expect(file.isSticker == true)
        let picture = try #require(UIImage(contentsOfFile: file.path(percentEncoded: false))?.cgImage)
        #expect(picture.width == 40)
        #expect(picture.isTransparentInCorner == true)
        #expect(textView.takeStickers().isEmpty)
    }
    
    @Test("Two stickers become two files, and one that can't be read stays in the text")
    func severalStickers() throws {
        let textView = UITextView()
        let text = NSMutableAttributedString()
        for data in try [makeSticker(size: 40), Data("x".utf8), makeSticker(size: 40)] {
            text.append(NSAttributedString(attachment: NSTextAttachment(data: data, ofType: UTType.png.identifier)))
        }
        textView.attributedText = text
        
        #expect(Set(textView.takeStickers().map(\.suggestedName)).count == 2)
        #expect(textView.textStorage.length == 1)
    }
    
    @Test("A person's name in the text stays")
    func nameInText() throws {
        let name = try #require(PillTextAttachment(attachmentData: .init(type: .user(userID: "@ana:example.com"), font: .preferredFont(forTextStyle: .body))))
        let textView = UITextView()
        textView.attributedText = NSAttributedString(attachment: name)
        
        #expect(textView.takeStickers().isEmpty)
        #expect(textView.textStorage.length == 1)
    }
    
    @Test("A copied sticker is taken as it is, not as the JPEG beside it, and a copied photo isn't a sticker")
    func pasteboard() throws {
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        let sticker = try makeSticker(size: 40)
        let photo = try #require(UIImage(data: sticker)?.jpegData(compressionQuality: 1))
        
        pasteboard.items = [[UTType.jpeg.identifier: photo]]
        #expect(pasteboard.sticker == nil)
        
        pasteboard.items = [[UTType.jpeg.identifier: photo, "com.apple.png-sticker": sticker]]
        let provider = try #require(pasteboard.sticker)
        #expect(provider.preferredContentType?.type == .png)
    }
    
    @Test("The small version of a sticker stays transparent too")
    func thumbnail() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "sticker-1.png")
        try makeSticker(size: 900).write(to: file)
        
        let result = await MediaUploadingPreprocessor(userSettings: .mock()).processMedia(at: file, maxUploadSize: 10_000_000)
        guard case .success(.image(_, let thumbnailURL, let info)) = result else {
            Issue.record("The sticker wasn't prepared")
            return
        }
        #expect(info.thumbnailInfo?.mimeType == "image/png")
        #expect(UIImage(contentsOfFile: thumbnailURL.path(percentEncoded: false))?.cgImage?.isTransparentInCorner == true)
    }
    
    // MARK: - Helpers
    
    /// A green circle with nothing around it.
    private func makeSticker(size: CGFloat) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).pngData { context in
            UIColor.green.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: size, height: size))
        }
    }
}

private extension CGImage {
    var isTransparentInCorner: Bool {
        guard let corner = cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)) else { return false }
        var pixel = [UInt8](repeating: 255, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
        context?.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel[3] == 0
    }
}
