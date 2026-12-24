//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import XCTest

/// The whole app against a private copy of our servers. `run.sh` starts them and gives each test a fresh simulator.
@MainActor
final class WholeAppTests: XCTestCase {
    private var app: XCUIApplication!
    
    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["SENS_TEST_SERVER_PORT"] = TestServer.homeserver.port.map(String.init)
        app.launch()
    }
    
    func testSignIn() async throws {
        let member = try await Member.new()
        
        signIn(member)
        skipNotifications()
    }
    
    func testOldMessageOnSecondDevice() async throws {
        let room = "Filiala de test"
        let message = "Ne vedem joi la ora șapte"
        let member = try await Member.new()
        let computer = try await OtherDevice.signIn(member)
        try await computer.send(message, inNewEncryptedRoom: room)
        let recoveryKey = try await computer.makeRecoveryKey()
        // Now only the backup has the key of the message.
        await computer.switchOff()
        
        signIn(member)
        enter(recoveryKey)
        skipNotifications()
        
        tap(app.buttons[A11yIdentifiers.homeScreen.roomName(room)])
        let text = app.textViews.matching(NSPredicate(format: "value CONTAINS %@", message)).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 60), "The old message can't be read")
    }
    
    func testConfirmDevice() async throws {
        let screen = A11yIdentifiers.sessionVerificationScreen
        let member = try await Member.new()
        signIn(member)
        skipNotifications()
        
        let computer = try await OtherDevice.signIn(member)
        XCTAssertFalse(computer.isConfirmed)
        try await computer.askToBeConfirmed()
        
        tap(app.buttons[screen.acceptVerificationRequest])
        let pictures = try await computer.pictures()
        XCTAssertTrue(app.buttons[screen.acceptChallenge].waitForExistence(timeout: 30), "The app shows no pictures to compare")
        let shownPictures = app.staticTexts.matching(identifier: screen.emojiWrapper).allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(shownPictures.map { $0.lowercased() }, pictures.map { $0.lowercased() })
        
        // One after the other, as people do: the library gets stuck when both say it in the same instant.
        try await computer.confirmPictures()
        tap(app.buttons[screen.acceptChallenge])
        try await computer.waitUntilConfirmed()
        // "Device verified" shows for less than a second, then the app closes the page. If something goes wrong, it stays open.
        XCTAssertTrue(app.buttons[A11yIdentifiers.homeScreen.userAvatar].wait(for: \.isHittable, toEqual: true, timeout: 30),
                      "The page for confirming a device stays open")
    }
    
    // MARK: - Steps
    
    private func signIn(_ member: Member) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let web = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")
        
        tap(app.buttons[A11yIdentifiers.authenticationStartScreen.signIn])
        tap(springboard.buttons["Continue"].firstMatch)
        
        // The page has no identifiers.
        let name = app.textFields["Username"]
        XCTAssertTrue(name.waitForExistence(timeout: 60), "The sign-in page doesn't open")
        name.clearAndTypeText(member.name, app: app)
        hideKeyboard(of: web)
        let password = app.secureTextFields["Password"]
        password.clearAndTypeText(member.password, app: app)
        hideKeyboard(of: web)
        tap(web.buttons["Continue"].firstMatch)
        
        // iOS offers to save the password, above the next page.
        if app.buttons["Not Now"].waitForExistence(timeout: 10) {
            sleep(1) // It can't be tapped while it slides in.
            tap(app.buttons["Not Now"])
        }
        
        XCTAssertTrue(password.waitForNonExistence(timeout: 30), "The server doesn't accept the password")
        tap(web.buttons["Continue"].firstMatch)
    }
    
    /// The keyboard covers the rest of the sign-in page.
    private func hideKeyboard(of web: XCUIApplication) {
        let done = web.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }
    }
    
    private func enter(_ recoveryKey: String) {
        tap(app.buttons["Enter recovery key"], timeout: 60)
        let field = app.secureTextFields[A11yIdentifiers.secureBackupRecoveryKeyScreen.recoveryKeyField]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "There's no field for the recovery key")
        field.clearAndTypeText(recoveryKey, app: app)
        tap(app.buttons[A11yIdentifiers.secureBackupRecoveryKeyScreen.confirm])
    }
    
    /// Only a confirmed device gets past this, to the list of conversations.
    private func skipNotifications() {
        tap(app.buttons["Not now"], timeout: 60)
        XCTAssertTrue(app.buttons[A11yIdentifiers.homeScreen.userAvatar].waitForExistence(timeout: 30), "The list of conversations doesn't open")
    }
    
    private func tap(_ button: XCUIElement, timeout: TimeInterval = 30, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "Can't find \(button)", file: file, line: line)
        XCTAssertTrue(button.wait(for: \.isEnabled, toEqual: true, timeout: timeout), "Can't tap \(button)", file: file, line: line)
        button.tap(.center)
    }
}
