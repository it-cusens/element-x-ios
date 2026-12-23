//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

@MainActor
struct ServerUnreachableTests {
    @Test
    func offersToTryAgain() async throws {
        let appHooks = AppHooks()
        appHooks.setUp()
        let appSettings = appHooks.appSettingsHook.configure(AppSettings.volatile())
        let clientFactory = ClientFactoryMock(.init(homeserverClients: [:]))
        var attempts: Int {
            clientFactory.makeAuthenticationClientServerNameOrBaseURLSessionDirectoriesPassphraseClientSessionDelegateAppSettingsAppHooksCallsCount
        }
        
        let service = AuthenticationService(userSessionManager: UserSessionManagerMock(.init()),
                                            encryptionKeyProvider: EncryptionKeyProvider(),
                                            classicAppManager: nil,
                                            clientFactory: clientFactory,
                                            appSettings: appSettings,
                                            appHooks: AppHooks(),
                                            targetContext: .mock)
        let viewModel = AuthenticationStartScreenViewModel(authenticationService: service,
                                                           provisioningParameters: nil,
                                                           isAddingAccount: false,
                                                           appMediator: AppMediatorMock(),
                                                           appSettings: appSettings,
                                                           mediaProvider: MediaProviderMock(.init()),
                                                           notificationCenter: NotificationCenter(),
                                                           userIndicatorController: UserIndicatorControllerMock())
        let context = viewModel.context
        
        let firstAlert = deferFulfillment(context.observe(\.viewState.bindings.alertInfo?.id)) { $0 == .serverUnreachable }
        context.send(viewAction: .login)
        try await firstAlert.fulfill()
        #expect(attempts == 1)
        
        let tryAgain = try #require(context.alertInfo?.primaryButton.action)
        context.alertInfo = nil
        let secondAlert = deferFulfillment(context.observe(\.viewState.bindings.alertInfo?.id)) { $0 == .serverUnreachable }
        tryAgain()
        try await secondAlert.fulfill()
        #expect(attempts == 2)
    }
}
