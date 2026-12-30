//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import ImageIO
import Kingfisher
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing
import UniformTypeIdentifiers
import WysiwygComposer

struct GifsLinkTests {
    private nonisolated static let address = "https://media1.giphy.com/media/v1.Y2lk/abc123/giphy-downsized.gif?cid=1&ep=v1_gifs_search&rid=giphy-downsized.gif&ct=g"
    
    @Test("A message with a GIF holds GIPHY's own address and the size, and is read back the same")
    func message() throws {
        let gif = try #require(GIFLink(address: Self.address, size: CGSize(width: 480, height: 270)))
        
        #expect(gif.message == Self.address + "#480x270")
        #expect(GIFLink(message: gif.message) == gif)
        #expect(GIFLink(message: gif.message)?.url.absoluteString == Self.address)
    }
    
    @Test("Notifications, lists and other apps say GIF and not the address")
    func otherApps() throws {
        let gif = try #require(GIFLink(address: Self.address, size: CGSize(width: 480, height: 270)))
        
        let text = try #require(AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock).fromHTML(gif.html))
        #expect(String(text.characters) == "GIF")
        #expect(text.runs.compactMap(\.link).first?.absoluteString == gif.message)
    }
    
    @Test("A link that someone pastes plays too", arguments: [
        "https://media.giphy.com/media/abc123/giphy.gif",
        "https://i.giphy.com/abc123.gif",
        "https://media4.giphy.com/media/abc123/200w.gif\n"
    ])
    func pasted(message: String) {
        let gif = GIFLink(message: message)
        #expect(gif != nil)
        #expect(gif?.size == nil)
    }
    
    @Test("Anything else stays a text, and no phone loads it", arguments: [
        "",
        "GIF",
        "Uite: https://media1.giphy.com/media/abc123/giphy.gif",
        "https://media1.giphy.com/media/abc123/giphy.gif și restul",
        "https://media1.giphy.com/media/abc123/giphy.gif https://media1.giphy.com/media/abc123/giphy.gif",
        "http://media1.giphy.com/media/abc123/giphy.gif",
        "https://giphy.com/gifs/abc123",
        "https://media1.giphy.com/media/abc123/giphy.mp4",
        "https://media1.giphy.com.example.com/media/abc123/giphy.gif",
        "https://example.com/media1.giphy.com/giphy.gif",
        "https://mediaXgiphy.com/abc123.gif",
        "https://evil.giphy.com/abc123.gif",
        "https://media1.giphy.com@example.com/abc123.gif",
        "https://ana@media1.giphy.com/abc123.gif",
        "https://media1.giphy.com:8443/abc123.gif",
        "https://example.com/?https://media1.giphy.com/abc123.gif",
        "https://media1.giphy.com/" + String(repeating: "a", count: 1000) + ".gif"
    ])
    func otherMessages(message: String) {
        #expect(GIFLink(message: message) == nil)
    }
    
    @Test("A size that makes no sense is left out, the GIF still plays", arguments: [
        "", "x", "480", "480x", "480x0", "-480x270", "480x270x1", "99999x99999", "4000x1", "1x4000", "top"
    ])
    func wrongSizes(size: String) {
        let gif = GIFLink(message: "https://media1.giphy.com/media/abc123/giphy.gif#\(size)")
        #expect(gif != nil)
        #expect(gif?.size == nil)
    }
    
    @Test("A size from GIPHY that makes no sense is left out too", arguments: [
        CGSize.zero, CGSize(width: 1e30, height: 1e30), CGSize(width: CGFloat.infinity, height: 1), CGSize(width: CGFloat.nan, height: CGFloat.nan)
    ])
    func wrongSizesFromGiphy(size: CGSize) throws {
        let gif = try #require(GIFLink(address: Self.address, size: size))
        #expect(gif.message == Self.address)
    }
    
    @Test("Lists and searches say GIF, and every other text stays", arguments: [
        (address + "#480x270", "GIF"), (address, "GIF"), ("Salut", "Salut"), ("Uite: " + address, "Uite: " + address), ("", "")
    ])
    func lists(message: String, text: String) {
        #expect(message.withoutGIFAddress == text)
    }
}

/// Runs against a stand-in for GIPHY.
struct GifsSearchTests {
    private let search: GIFSearch
    
    init() throws {
        GiphyServer.reset()
        search = try GIFSearch(giphy: #require(Giphy(key: "key", urlSession: GiphyServer.urlSession)))
    }
    
    @Test("Without a key there's no search", arguments: [nil, ""])
    func noKey(key: String?) {
        #expect(Giphy(key: key) == nil)
    }
    
    @Test("GIPHY gets no cookies, isn't told which app asks, and nothing is kept on the phone")
    func connection() {
        let configuration = URLSessionConfiguration.giphy
        #expect(configuration.httpCookieStorage == nil)
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.httpAdditionalHeaders as? [String: String] == ["User-Agent": "Mozilla/5.0"])
        #expect(configuration.urlCache == nil)
    }
    
    @Test("The list starts with popular GIFs, and typing alone asks GIPHY nothing")
    func popular() async {
        #expect(search.results == .loading)
        
        GiphyServer.answer = (200, Self.answer(["one", "two"]))
        await search.load()
        
        #expect(pictures.map(\.id) == ["one", "two"])
        #expect(pictures.first?.description == "A cat claps")
        #expect(pictures.first?.preview.url.lastPathComponent == "200w.gif")
        #expect(pictures.first?.preview.size == CGSize(width: 200, height: 113))
        #expect(pictures.first?.gif.message == "https://media1.giphy.com/media/one/giphy-downsized.gif?cid=1&ct=g#480x270")
        #expect(GiphyServer.requests.map { $0.url?.path() } == ["/v1/gifs/trending"])
        
        let request = search.request
        search.text = "bra"
        search.text = "bravo"
        #expect(search.request == request)
    }
    
    @Test("A search sends the words, the key and the language, and nothing about the member")
    func words() async throws {
        GiphyServer.answer = (200, Self.answer(["one"]))
        search.text = "  bravo echipă & co "
        search.search()
        await search.load()
        
        let request = try #require(GiphyServer.requests.first)
        let query = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems })
        #expect(request.url?.host() == "api.giphy.com")
        #expect(request.url?.path() == "/v1/gifs/search")
        #expect(query.map(\.name) == ["api_key", "limit", "rating", "q", "lang"])
        #expect(query.first { $0.name == "q" }?.value == "bravo echipă & co")
        #expect(query.first { $0.name == "rating" }?.value == "g")
        #expect(query.first { $0.name == "lang" }?.value?.count == 2)
    }
    
    @Test("The same words aren't searched twice, and an empty field shows the popular GIFs again without a request")
    func fewRequests() async {
        GiphyServer.answer = (200, Self.answer(["popular"]))
        await search.load()
        
        GiphyServer.answer = (200, Self.answer(["found"]))
        search.text = "bravo"
        search.search()
        await search.load()
        #expect(pictures.map(\.id) == ["found"])
        
        let request = search.request
        search.search()
        #expect(search.request == request)
        
        search.text = ""
        #expect(search.request != request)
        await search.load()
        #expect(pictures.map(\.id) == ["popular"])
        #expect(GiphyServer.requests.count == 2)
    }
    
    @Test("The member learns why there are no GIFs, and can try the same words again", arguments: [(429, Giphy.Failure.tooManySearches), (403, .noAnswer), (500, .noAnswer)])
    func failures(status: Int, failure: Giphy.Failure) async {
        GiphyServer.answer = (status, "{}")
        search.text = "bravo"
        search.search()
        await search.load()
        #expect(search.results == .failed(failure))
        
        var request = search.request
        search.tryAgain()
        #expect(search.request != request)
        #expect(search.request.words == "bravo")
        await search.load()
        #expect(search.results == .failed(failure))
        
        request = search.request
        search.search()
        #expect(search.request != request)
        #expect(search.request.words == "bravo")
        
        GiphyServer.answer = (200, Self.answer(["one"]))
        await search.load()
        #expect(pictures.count == 1)
    }
    
    @Test("An answer isn't shown once the member is searching for something else")
    func lateAnswer() async {
        GiphyServer.answer = (200, Self.answer(["popular"]))
        GiphyServer.beforeAnswer = { [search] in
            search.text = "bravo"
            search.search()
        }
        await search.load()
        #expect(search.request.words == "bravo")
        #expect(search.results == .loading)
    }
    
    @Test("Only GIFs that a message can hold are shown, each one once")
    func incomplete() async {
        GiphyServer.answer = (200, """
        {"data": [
          \(Self.item("one")),
          \(Self.item("one")),
          {"id": "two", "images": {}},
          {"id": "three", "images": {"fixed_width": {}, "downsized": {}}},
          \(Self.item("four").replacing("media1.giphy.com", with: "example.com")),
          {"id": "five", "title": " ", "images": {"fixed_width": \(Self.image("five", "200w.gif", 200, 200)), "downsized": \(Self.image("five", "giphy.gif", 200, 200))}}
        ]}
        """)
        await search.load()
        
        #expect(pictures.map(\.id) == ["one", "five"])
        #expect(pictures.last?.description == "GIF")
    }
    
    @Test("Where GIPHY has no small file of a large GIF, the one from the list is sent")
    func large() async {
        GiphyServer.answer = (200, """
        {"data": [
          {"id": "one", "images": {"fixed_width": \(Self.image("one", "200w.gif", 200, 113)), "downsized": {}}},
          {"id": "two", "images": {"fixed_width": \(Self.image("two", "200w.gif", 200, 113))}},
          {"id": "three", "images": {"downsized": \(Self.image("three", "giphy.gif", 480, 270))}}
        ]}
        """)
        await search.load()
        
        #expect(pictures.map(\.id) == ["one", "two"])
        #expect(pictures.allSatisfy { $0.gif == $0.preview })
    }
    
    @Test("Pictures are taken only up to 10 MB", arguments: [(2_000_000, true), (10_000_001, false), (-1, false)])
    func largePictures(bytes: Int, isTaken: Bool) async throws {
        let response = try #require(URLResponse(url: "https://media1.giphy.com/media/one/giphy.gif", mimeType: "image/gif", expectedContentLength: bytes, textEncodingName: nil))
        let answer = await GIFSizeLimit().imageDownloader(ImageDownloader(name: "test"), didReceive: response)
        #expect(answer == (isTaken ? .allow : .cancel))
    }
    
    @Test("A picture that would need too much memory isn't drawn, and neither is what isn't one", arguments: [(1000, true), (2001, false), (nil, false)])
    func hugePictures(width: Int?, isTaken: Bool) throws {
        let data = try width.map(Self.gif) ?? Data("GIF".utf8)
        let url: URL = "https://media1.giphy.com/media/one/giphy.gif"
        #expect((GIFSizeLimit().imageDownloader(ImageDownloader(name: "test"), didDownload: data, for: url) != nil) == isTaken)
    }
    
    // MARK: - Helpers
    
    private var pictures: [Giphy.Picture] {
        guard case .found(let pictures) = search.results else { return [] }
        return pictures
    }
    
    private static func gif(width: Int) throws -> Data {
        let data = NSMutableData()
        let context = try #require(CGContext(data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 1, nil))
        try CGImageDestinationAddImage(destination, #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
    
    private static func answer(_ ids: [String]) -> String {
        #"{"data": [\#(ids.map(item).joined(separator: ","))], "meta": {"status": 200}}"#
    }
    
    private static func item(_ id: String) -> String {
        """
        {"id": "\(id)", "title": "Clap GIF", "alt_text": "A cat claps",
         "images": {"fixed_width": \(image(id, "200w.gif", 200, 113)), "downsized": \(image(id, "giphy-downsized.gif", 480, 270))}}
        """
    }
    
    private static func image(_ id: String, _ name: String, _ width: Int, _ height: Int) -> String {
        #"{"url": "https://media1.giphy.com/media/\#(id)/\#(name)?cid=1&ct=g", "width": "\#(width)", "height": "\#(height)", "size": "1000"}"#
    }
}

/// The places in Element's code where a text becomes a GIF.
struct GifsInTimelineTests {
    private let ownUserID = "@me:example.com"
    private let gif: GIFLink
    
    init() throws {
        gif = try #require(GIFLink(address: "https://media1.giphy.com/media/one/giphy.gif?cid=1&ct=g", size: CGSize(width: 480, height: 270)))
    }
    
    @Test("The button sends the GIF as a message or as an answer, and a pasted address is sent the same way", arguments: [false, true], [false, true])
    func send(isAnswer: Bool, isPasted: Bool) {
        let mode: ComposerMode = isAnswer ? .reply(eventID: "$1", replyDetails: .loading(eventID: "$1"), isThread: false) : .default
        let composer = ComposerToolbarViewModel(roomProxy: JoinedRoomProxyMock(.init()),
                                                wysiwygViewModel: WysiwygComposerViewModel(),
                                                completionSuggestionService: CompletionSuggestionServiceMock(configuration: .init()),
                                                mediaProvider: MediaProviderMock(.init()),
                                                mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                                userSettings: .mock(),
                                                analyticsService: AnalyticsServiceMock(.init()),
                                                composerDraftService: ComposerDraftServiceMock(.init()))
        composer.process(timelineAction: .setMode(mode: mode))
        
        var sent: [ComposerToolbarViewModelAction] = []
        let cancellable = composer.actions.sink { action in
            if case .sendMessage = action { sent.append(action) }
        }
        defer { cancellable.cancel() }
        if isPasted {
            composer.context.plainComposerText = NSAttributedString(string: gif.message)
            composer.context.send(viewAction: .sendMessage)
        } else {
            composer.context.send(viewAction: .sendGIF(gif))
        }
        
        #expect(sent.count == 1)
        guard case .sendMessage(let text, let html, let sentMode, _) = sent.first else { return }
        #expect(text == gif.message)
        #expect(html == gif.html)
        #expect(sentMode == mode)
    }
    
    @Test("A GIF can't be edited, because its text is only an address")
    func timelineItem() throws {
        let item = try #require(makeItem(body: gif.message, html: gif.html) as? TextRoomTimelineItem)
        #expect(item.content.gif == gif)
        #expect(item.isGIF)
        #expect(!item.isEditable)
        #expect(item.timelineMenuDescription == "GIF")
        
        let text = try #require(makeItem(body: "Salut", html: nil) as? TextRoomTimelineItem)
        #expect(!text.isGIF)
        #expect(text.isEditable)
        #expect(text.timelineMenuDescription == "Salut")
    }
    
    @Test("The menu of a GIF offers neither a translation nor to ask people to confirm it")
    func menu() throws {
        let text = try #require(try makeActions(body: "Salut", html: nil))
        #expect(text.contains(.translate))
        #expect(text.contains { if case .askForConfirmation = $0 { true } else { false } })
        
        let actions = try #require(try makeActions(body: gif.message, html: gif.html))
        #expect(actions.contains(.copy))
        #expect(!actions.contains(.translate))
        #expect(!actions.contains { if case .askForConfirmation = $0 { true } else { false } })
    }
    
    @Test("If other apps show another text than GIF, ours shows it too")
    func otherTextForOtherApps() throws {
        let item = try #require(makeItem(body: gif.message, html: "Ne vedem mâine") as? TextRoomTimelineItem)
        #expect(!item.isGIF)
        
        let pasted = try #require(makeItem(body: gif.message, html: nil) as? TextRoomTimelineItem)
        #expect(pasted.isGIF)
    }
    
    @Test("The conversation list and notifications say GIF", arguments: [RoomMessageEventStringBuilder.Style.plain, .senderPrefixed])
    func conversationList(style: RoomMessageEventStringBuilder.Style) {
        let builder = RoomMessageEventStringBuilder(attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock), style: style)
        let text = builder.buildAttributedString(for: messageType(body: gif.message, html: gif.html), senderDisplayName: "Ana", isOutgoing: false)
        #expect(String(text.characters) == (style == .plain ? "GIF" : "Ana: GIF"))
    }
    
    // MARK: - Helpers
    
    private func messageType(body: String, html: String?) -> MessageType {
        .text(content: .init(body: body, formatted: html.map { .init(format: .html, body: $0) }))
    }
    
    private func makeActions(body: String, html: String?) throws -> [TimelineItemMenuAction]? {
        try TimelineItemMenuActionProvider(timelineItem: #require(makeItem(body: body, html: html)),
                                           canCurrentUserSendMessage: true,
                                           canCurrentUserRedactSelf: true,
                                           canCurrentUserRedactOthers: false,
                                           canCurrentUserPin: true,
                                           pinnedEventIDs: [],
                                           isViewSourceEnabled: false,
                                           areThreadsEnabled: true,
                                           timelineKind: .live,
                                           emojiProvider: EmojiProvider(userSettings: .mock()),
                                           offersReadConfirmation: true)
            .makeActions()?.actions
    }
    
    private func makeItem(body: String, html: String?) -> RoomTimelineItemProtocol? {
        let kind = MsgLikeKind.message(content: .init(msgType: messageType(body: body, html: html), body: body, isEdited: false, mentions: nil))
        let item = EventTimelineItem(configuration: .init(eventID: "$gif",
                                                          sender: ownUserID,
                                                          isOwn: true,
                                                          isEditable: true,
                                                          content: .msgLike(content: .init(kind: kind, inReplyTo: nil, threadRoot: nil, threadSummary: nil))))
        let factory = RoomTimelineItemFactory(userID: ownUserID,
                                              attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock),
                                              stateEventStringBuilder: RoomStateEventStringBuilder(userID: ownUserID))
        return factory.buildTimelineItem(for: .init(item: item, uniqueID: .init("0")), isDM: false)
    }
}

private final nonisolated class GiphyServer: URLProtocol {
    nonisolated(unsafe) static var answer = (200, "")
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var beforeAnswer: (@MainActor () -> Void)?
    
    static var urlSession: URLSession {
        let configuration = URLSessionConfiguration.giphy
        configuration.protocolClasses = [GiphyServer.self]
        return URLSession(configuration: configuration)
    }
    
    static func reset() {
        answer = (200, "")
        requests = []
        beforeAnswer = nil
    }
    
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        Self.requests.append(request)
        guard let url = request.url else { return }
        if let beforeAnswer = Self.beforeAnswer {
            DispatchQueue.main.sync { MainActor.assumeIsolated(beforeAnswer) }
        }
        // swiftlint:disable:next force_unwrapping
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: Self.answer.0, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.answer.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
