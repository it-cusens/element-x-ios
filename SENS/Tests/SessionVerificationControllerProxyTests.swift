//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import MatrixRustSDKMocks
import Testing

struct SessionVerificationControllerProxyTests {
    private let controller = SessionVerificationControllerSDKMock()
    private let proxy: SessionVerificationControllerProxy
    
    init() {
        proxy = SessionVerificationControllerProxy(sessionVerificationController: controller)
        // What the SDK does when a request is cancelled.
        controller.cancelVerificationClosure = { [weak controller] in
            controller?.setDelegateDelegateReceivedDelegate?.didCancel()
        }
    }
    
    @Test("A request that nobody answered is given up when it runs out")
    func unansweredRequest() async throws {
        let deferred = deferFulfillment(proxy.actions) { $0 == .cancelled }
        
        #expect(await isSuccess(proxy.acknowledgeVerificationRequest(details: .mock(expiresIn: .milliseconds(100)))))
        #expect(!controller.cancelVerificationCalled)
        
        try await deferred.fulfill()
        #expect(controller.cancelVerificationCallsCount == 1)
    }
    
    @Test("A request that is accepted or ended in time isn't given up any more", arguments: [true, false])
    func answeredRequest(isAccepted: Bool) async throws {
        _ = await proxy.acknowledgeVerificationRequest(details: .mock(expiresIn: .milliseconds(300)))
        if isAccepted {
            _ = await proxy.acceptVerificationRequest()
        } else {
            let deferred = deferFulfillment(proxy.actions) { $0 == .cancelled }
            controller.setDelegateDelegateReceivedDelegate?.didCancel()
            try await deferred.fulfill()
        }
        
        let deferredFailure = deferFailure(proxy.actions, timeout: .milliseconds(600)) { $0 == .cancelled }
        try await deferredFailure.fulfill()
        #expect(!controller.cancelVerificationCalled)
    }
    
    @Test("The screen of a request closes by itself when the request runs out")
    func screenOfUnansweredRequest() async throws {
        let viewModel = SessionVerificationScreenViewModel(sessionVerificationControllerProxy: proxy,
                                                           flow: .deviceResponder(requestDetails: .mock(expiresIn: .milliseconds(100))),
                                                           userSession: UserSessionMock(.init()))
        #expect(viewModel.context.viewState.verificationState == .initial)
        
        let deferred = deferFulfillment(viewModel.actions) { _ in true }
        try await deferred.fulfill()
        #expect(viewModel.context.viewState.verificationState == .cancelled)
    }
    
    // MARK: - Helpers
    
    private func isSuccess(_ result: Result<Void, SessionVerificationControllerProxyError>) -> Bool {
        if case .success = result { true } else { false }
    }
}

private extension SessionVerificationRequestDetails {
    static func mock(expiresIn duration: Duration) -> Self {
        .init(senderProfile: UserProfile(userID: "@ana:example.com"), flowID: "flow-id", deviceID: "LAPTOP", deviceDisplayName: nil,
              firstSeenDate: .now, expiry: .now + duration)
    }
}
