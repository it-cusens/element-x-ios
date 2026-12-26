//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Element's own way to adapt the app without changing its code. The app calls this at launch.
nonisolated extension AppHooks {
    func setUp() {
        registerAppCoordinatorHook(SENSAppCoordinatorHook())
        registerAppSettingsHook(SENSAppSettingsHook())
        registerUserSessionHook(SENSUserSessionHook())
    }
}

private struct SENSAppCoordinatorHook: AppCoordinatorHookProtocol {
    func configure() {
        SENSLook.apply()
    }
}

private struct SENSAppSettingsHook: AppSettingsHookProtocol {
    func configure(_ appSettings: AppSettings) -> AppSettings {
        appSettings.override(accountProviders: [SENSConfiguration.accountProvider],
                             allowOtherAccountProviders: false,
                             hideBrandChrome: true,
                             pushGatewayBaseURL: SENSConfiguration.pushGatewayURL,
                             oAuthRedirectURL: SENSConfiguration.signInRedirectURL,
                             oAuthClientURIPath: nil,
                             websiteURL: SENSConfiguration.websiteURL,
                             logoURL: SENSConfiguration.logoURL,
                             copyrightURL: SENSConfiguration.websiteURL,
                             acceptableUseURL: SENSConfiguration.privacyURL,
                             privacyURL: SENSConfiguration.privacyURL,
                             encryptionURL: SENSConfiguration.confirmGuideURL,
                             deviceVerificationURL: SENSConfiguration.confirmGuideURL,
                             chatBackupDetailsURL: SENSConfiguration.guideURL,
                             identityPinningViolationDetailsURL: SENSConfiguration.messagesGuideURL,
                             historySharingDetailsURL: SENSConfiguration.messagesGuideURL,
                             elementWebHosts: [SENSConfiguration.elementWebHost],
                             accountProvisioningHost: SENSConfiguration.elementWebHost,
                             defaultPermalinkType: .matrixTo,
                             bugReportApplicationID: "sens-chat-ios",
                             analyticsTermsURL: nil,
                             bundledMapTilerConfiguration: appSettings.bundledMapTilerConfiguration)
        return appSettings
    }
}

private nonisolated struct SENSUserSessionHook: UserSessionHookProtocol {
    @MainActor func makeUserHooks(for clientProxy: ClientProxyProtocol) -> UserHooks {
        UserHooks()
    }
    
    func updateRestoredClient(_ client: ClientProtocol) async {
        await RecoveryKeeper.keepKeyStored(for: client)
        await Roles.shared.keepUpdated(for: client)
    }
    
    func configure(_ userSettings: UserSettings, forHomeserver homeserver: String) -> UserSettings {
        userSettings
    }
}
