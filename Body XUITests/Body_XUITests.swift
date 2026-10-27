import XCTest

@MainActor
final class Body_XUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testOnboardingExposesAllEntryChoices() {
        let app = launchSignedOutApp()

        XCTAssertTrue(app.buttons["onboarding.createAccount"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["onboarding.signIn"].exists)
        XCTAssertTrue(app.buttons["onboarding.continueWithoutAccount"].exists)
    }

    func testSignUpFormIsReachableAndValidatesLocally() {
        let app = launchSignedOutApp()
        app.buttons["onboarding.createAccount"].tap()

        XCTAssertTrue(app.textFields["signup.email"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["signup.password"].exists)
        XCTAssertTrue(app.secureTextFields["signup.passwordConfirmation"].exists)
        XCTAssertTrue(app.switches["signup.acceptTerms"].exists)
        XCTAssertTrue(app.buttons["signup.submit"].exists)

        app.buttons["signup.submit"].tap()
        XCTAssertTrue(
            app.staticTexts["Saisis une adresse e-mail valide."].waitForExistence(timeout: 2)
                || app.staticTexts["Enter a valid email address."].exists
        )
    }

    func testSignInFormIsReachable() {
        let app = launchSignedOutApp()
        app.buttons["onboarding.signIn"].tap()

        XCTAssertTrue(app.textFields["signin.email"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["signin.password"].exists)
        XCTAssertTrue(app.buttons["signin.submit"].exists)
    }

    func testEmulatorSignUpUsernameAndSocialEntryPoints() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["BODYX_RUN_FIREBASE_UI_TESTS"] == "1",
            "Requires Firebase Emulator Suite and BODYX_RUN_FIREBASE_UI_TESTS=1."
        )

        let app = launchSignedOutApp(useFirebaseEmulators: true)
        app.buttons["onboarding.createAccount"].tap()

        let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased()
        let email = "bodyx-ui-\(suffix)@example.com"
        let password = "BodyX-Test-2026!"

        app.textFields["signup.email"].tap()
        app.textFields["signup.email"].typeText(email)
        app.secureTextFields["signup.password"].tap()
        app.secureTextFields["signup.password"].typeText(password)
        app.secureTextFields["signup.passwordConfirmation"].tap()
        app.secureTextFields["signup.passwordConfirmation"].typeText(password)
        app.switches["signup.acceptTerms"].tap()
        app.buttons["signup.submit"].tap()

        let profileTab = app.tabBars.buttons["Profil"]
        let englishProfileTab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(
            profileTab.waitForExistence(timeout: 12) || englishProfileTab.waitForExistence(timeout: 1)
        )
        (profileTab.exists ? profileTab : englishProfileTab).tap()

        let socialHub = app.buttons["social.hub"]
        if !socialHub.waitForExistence(timeout: 4) {
            app.swipeUp()
        }
        XCTAssertTrue(socialHub.waitForExistence(timeout: 4))
        socialHub.tap()

        XCTAssertTrue(app.buttons["social.createProfile"].waitForExistence(timeout: 8))
        app.buttons["social.createProfile"].tap()

        let displayName = app.textFields["social.displayName"]
        let username = app.textFields["social.username"]
        XCTAssertTrue(displayName.waitForExistence(timeout: 5))
        displayName.tap()
        displayName.typeText("Body X UI")
        username.tap()
        username.typeText("bodyx_\(suffix)")

        let availableFrench = app.staticTexts["Pseudonyme disponible"]
        let availableEnglish = app.staticTexts["Username available"]
        XCTAssertTrue(
            availableFrench.waitForExistence(timeout: 8)
                || availableEnglish.waitForExistence(timeout: 1)
        )
        XCTAssertTrue(app.buttons["social.save"].isEnabled)
        app.buttons["social.save"].tap()

        XCTAssertTrue(app.buttons["social.editProfile"].waitForExistence(timeout: 8))
    }

    private func launchSignedOutApp(useFirebaseEmulators: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["BODYX_UI_TEST_FORCE_ONBOARDING"] = "1"
        app.launchEnvironment["BODYX_UI_TEST_SIGN_OUT"] = "1"
        app.launchEnvironment["AppleLanguages"] = "(fr)"
        app.launchEnvironment["AppleLocale"] = "fr_FR"

        if useFirebaseEmulators {
            app.launchEnvironment["BODYX_USE_FIREBASE_EMULATORS"] = "1"
            app.launchEnvironment["BODYX_FIREBASE_EMULATOR_HOST"] = "127.0.0.1"
        }

        app.launch()
        return app
    }
}
