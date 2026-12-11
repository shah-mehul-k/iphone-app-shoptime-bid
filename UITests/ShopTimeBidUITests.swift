import XCTest

/// End-to-end flows against the app's offline mock API (`-UITestMockAPI`), so they are
/// deterministic and never place real offers.
final class ShopTimeBidUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestMockAPI"]
        app.launch()
    }

    func testDiscoverShowsShelvesAndOpensItem() {
        XCTAssertTrue(app.navigationBars["ShopTimeBid"].waitForExistence(timeout: 5))
        let card = app.descendants(matching: .any).matching(identifier: "productCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(app.buttons["makeOfferButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["leadingAmount"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["leadingAmount"].label, "$42.00")
    }

    func testSearchFlow() {
        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("desk lamp\n")
        XCTAssertTrue(app.staticTexts["4 live listings for “desk lamp”"].waitForExistence(timeout: 10))
        // Clearing the field shows recent searches, including this one.
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "desk lamp".count))
        XCTAssertTrue(app.buttons["desk lamp"].firstMatch.waitForExistence(timeout: 5))
    }

    func testQuickSearchChipRunsSearch() {
        let chip = app.buttons["Sweater"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        chip.tap()
        XCTAssertTrue(app.staticTexts["4 live listings for “Sweater”"].waitForExistence(timeout: 10))
    }

    func testWatchlistAddAndRemove() {
        app.tabBars.buttons["Watchlist"].tap()
        XCTAssertTrue(app.staticTexts["Nothing watched yet"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Discover"].tap()
        let card = app.descendants(matching: .any).matching(identifier: "productCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        app.buttons["detailWatchButton"].tap()
        app.tabBars.buttons["Watchlist"].tap()
        let row = app.cells.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["Nothing watched yet"].waitForExistence(timeout: 5))
    }

    func testSignInErrorThenSuccess() {
        app.tabBars.buttons["Account"].tap()
        app.buttons["accountSignInButton"].tap()
        let email = app.textFields["emailField"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap(); email.typeText("shopper@example.com")
        let password = app.secureTextFields["passwordField"]
        password.tap(); password.typeText("wrongpass1")
        app.buttons["signInSubmit"].tap()
        XCTAssertTrue(app.staticTexts["signInError"].waitForExistence(timeout: 5))

        password.tap()
        password.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        password.typeText(XCUIKeyboardKey.delete.rawValue)
        password.typeText("password123")
        app.buttons["signInSubmit"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["signedInHeader"].waitForExistence(timeout: 5))
    }

    func testBidRequiresSignInThenPlacesOffer() {
        let card = app.descendants(matching: .any).matching(identifier: "productCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        let offer = app.buttons["makeOfferButton"]
        XCTAssertTrue(offer.waitForExistence(timeout: 5))
        offer.tap()

        // Signed out: the sign-in sheet appears first.
        let email = app.textFields["emailField"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap(); email.typeText("shopper@example.com")
        let password = app.secureTextFields["passwordField"]
        password.tap(); password.typeText("password123")
        app.buttons["signInSubmit"].tap()

        // Then the offer sheet.
        let amount = app.textFields["bidAmountField"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("40")
        XCTAssertFalse(app.buttons["reviewOfferButton"].isEnabled, "below leading + increment")
        amount.typeText("0")  // 400
        XCTAssertTrue(app.buttons["reviewOfferButton"].isEnabled)
        app.buttons["reviewOfferButton"].tap()
        let confirm = app.buttons["Offer $400.00"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any)["offerPlaced"].waitForExistence(timeout: 5))
        let leading = app.staticTexts["leadingAmount"]
        XCTAssertTrue(leading.waitForExistence(timeout: 10))
        let predicate = NSPredicate(format: "label == %@", "$400.00")
        expectation(for: predicate, evaluatedWith: leading)
        waitForExpectations(timeout: 15)
    }

    func testDeepLinkOpensItem() {
        app.terminate()
        app.launchArguments = ["-UITestMockAPI"]
        app.launch()
        app.open(URL(string: "shoptimebid://item/abc123def456")!)
        XCTAssertTrue(app.buttons["makeOfferButton"].waitForExistence(timeout: 10))
    }

    func testAccessibilityAudit() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("Needs iOS 17") }
        let card = app.descendants(matching: .any).matching(identifier: "productCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        try app.performAccessibilityAudit(for: [.dynamicType, .sufficientElementDescription, .hitRegion]) { issue in
            // Product images come from merchants; skip contrast/text clipping noise from remote content.
            issue.auditType == .contrast
        }
    }

    func testLaunchPerformance() {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let a = XCUIApplication()
            a.launchArguments = ["-UITestMockAPI"]
            a.launch()
        }
    }
}
