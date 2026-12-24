//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import MatrixRustSDKMocks
import Testing

struct AddComputerTests {
    private let progressSubject: CurrentValueSubject<LinkNewDeviceService.LinkDesktopProgress, QRCodeLoginError> = .init(.starting)
    private var viewModel: QRCodeLoginScreenViewModel!
    
    @Test("Members can add a computer without a developer option")
    func featureFlag() {
        #expect(AppSettings.volatile().linkNewDeviceEnabled)
    }
    
    @Test("The steps name the address that shows the code at once, and the way to a second phone keeps Element's steps")
    func instructions() {
        let instructions = QRCodeLoginScreenInstructions()
        #expect(instructions.linkDesktopItems.map { String($0.characters) } == ["On the computer, open element.cusens.eu/telefon", "Scan the QR code with this device"])
        #expect(instructions.linkMobileItems.map { String($0.characters) }[1] == "Select “Sign in with QR code”")
    }
    
    @Test("Closing the web page after allowing the computer waits for it to finish")
    mutating func closePageBeforeComputerFinishes() async throws {
        setupViewModel()
        let webPage = try await openWebPage()
        
        let deferredFailure = deferFailure(viewModel.actionsPublisher, timeout: .milliseconds(300)) { $0.isStartOver }
        webPage.yield(.failure(.userCancellation))
        try await deferredFailure.fulfill()
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0.isLinkedDevice }
        progressSubject.send(.done)
        try await deferred.fulfill()
    }
    
    @Test("Closing the web page without allowing the computer starts over in the end")
    mutating func closePageWithoutAllowing() async throws {
        setupViewModel(closedPageTimeout: .milliseconds(10))
        let webPage = try await openWebPage()
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0.isStartOver }
        webPage.yield(.failure(.userCancellation))
        try await deferred.fulfill()
    }
    
    @Test("An error that appeared behind the web page can still be read after closing the page")
    mutating func closePageAfterError() async throws {
        setupViewModel(closedPageTimeout: .milliseconds(10))
        let webPage = try await openWebPage()
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.state == .error(.expired) }
        progressSubject.send(completion: .failure(.expired))
        try await deferred.fulfill()
        
        let deferredFailure = deferFailure(viewModel.actionsPublisher, timeout: .milliseconds(300)) { $0.isStartOver }
        webPage.yield(.failure(.userCancellation))
        try await deferredFailure.fulfill()
        #expect(viewModel.context.viewState.state == .error(.expired))
    }
    
    // MARK: - Helpers
    
    private mutating func setupViewModel(closedPageTimeout: Duration = .seconds(15)) {
        let service = LinkNewDeviceServiceMock(.init(linkDesktopOperation: .init(progressPublisher: progressSubject.asCurrentValuePublisher())))
        viewModel = QRCodeLoginScreenViewModel(mode: .linkDesktop(service),
                                               canSignInManually: false,
                                               elementProAppStoreURL: "https://apps.apple.com",
                                               appMediator: AppMediatorMock(.init()),
                                               closedPageTimeout: closedPageTimeout)
    }
    
    /// Scans a code and goes on until the web page opens. What it returns tells the screen that the page was closed.
    private func openWebPage() async throws -> OAuthAccountSettingsPresenter.Continuation {
        let context = viewModel.context
        let deferredScan = deferFulfillment(context.$viewState) { $0.state == .scan(.connecting) }
        context.qrResult = .init()
        try await deferredScan.fulfill()
        
        let deferredPage = deferFulfillment(viewModel.actionsPublisher) { $0.webPage != nil }
        progressSubject.send(.waitingForAuthorisation(verificationURL: "https://sign-in.example/link",
                                                      continuationSender: .init(underlyingSender: ContinuationMessageSenderSDKMock())))
        return try #require(try await deferredPage.fulfill().webPage)
    }
}

private extension QRCodeLoginScreenViewModelAction {
    var isStartOver: Bool {
        switch self {
        case .startOver: true
        default: false
        }
    }
    
    var isLinkedDevice: Bool {
        switch self {
        case .linkedDevice: true
        default: false
        }
    }
    
    var webPage: OAuthAccountSettingsPresenter.Continuation? {
        switch self {
        case .requestOAuthAuthorisation(_, let continuation): continuation
        default: nil
        }
    }
}
