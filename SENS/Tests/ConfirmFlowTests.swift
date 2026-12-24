//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import Testing

@MainActor
struct ConfirmFlowTests {
    private let userID = "@\(UUID().uuidString):example.com" // The tests run side by side, and the state is kept by ID.
    private let securityStateSubject = CurrentValueSubject<SessionSecurityState, Never>(.init(verificationState: .unverified, recoveryState: .enabled))
    private let navigationStackCoordinator = NavigationStackCoordinator()
    private let flowCoordinator: OnboardingFlowCoordinator
    
    init() {
        let userSession = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(userID: userID))))
        userSession.sessionSecurityStatePublisher = securityStateSubject.asCurrentValuePublisher()
        
        let flowParameters = CommonFlowParameters(userSession: userSession,
                                                  availableSessionsPublisher: .init([.init(userSession: userSession)]),
                                                  bugReportService: BugReportServiceMock(.init()),
                                                  timelineControllerFactory: TimelineControllerFactoryMock(.init()),
                                                  emojiProvider: EmojiProvider(userSettings: userSession.userSettings),
                                                  linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                                  appMediator: AppMediatorMock(.init()),
                                                  analytics: AnalyticsServiceMock(.init()),
                                                  userIndicatorController: UserIndicatorControllerMock(),
                                                  stateMachineFactory: PublishedStateMachineFactory())
        
        flowCoordinator = OnboardingFlowCoordinator(isNewLogin: true,
                                                    appLockService: AppLockServiceMock(),
                                                    navigationStackCoordinator: navigationStackCoordinator,
                                                    flowParameters: flowParameters)
    }
    
    @Test("The reset closes when the stored key confirms the phone, but a reset that did it finishes by itself", arguments: [true, false])
    func closesReset(isConfirmedByStoredKey: Bool) async throws {
        flowCoordinator.start()
        navigationStackCoordinator.setSheetCoordinator(ResetStandIn())
        RecoveryKeeper.check(for: userID).isConfirming = isConfirmedByStoredKey
        
        let deferred = deferFulfillment(navigationStackCoordinator.observe(\.stackCoordinators.count)) { $0 == 1 }
        securityStateSubject.send(.init(verificationState: .verified, recoveryState: .enabled))
        try await deferred.fulfill()
        
        #expect((navigationStackCoordinator.sheetCoordinator == nil) == isConfirmedByStoredKey)
    }
}

private final class ResetStandIn: CoordinatorProtocol { }
