//------------------------------------------------------------------------------
//  File:          RegisterPlacements.swift
//  Author(s):     Bread Financial
//  Date:          31 October 2026
//
//  Descriptions:  This file is part of the BreadPartners SDK for iOS,
//  providing UI components and functionalities to integrate Bread Financial
//  services into partner applications.
//
//  © 2026 Bread Financial
//------------------------------------------------------------------------------

import XCTest

@MainActor
final class RegisterPlacements: XCTestCase {
    private var server: MockHTTPServer?
    private var hostEvidenceExpanded = false

    override func setUp() async throws {
        try await super.setUp()
        hostEvidenceExpanded = false
    }

    override func tearDown() async throws {
        XCUIApplication().terminate()
        await server?.stop()
        server = nil
        try await super.tearDown()
    }

    func testPALAPlacement() async throws {
        let server = try MockHTTPServer(stubs: [Fixtures.Placements.pala])
        self.server = server
        let baseURL = try await server.start()

        let app = XCUIApplication.launchFresh(mockServerURL: baseURL)

        let generateButton = app.buttons["Generate Placement"]
         XCTAssertTrue(
            generateButton.exists,
            "Generate Placement button should be visible on launch"
         )
        generateButton.tap()
        
        let expectedText =
            "Pay as low as $255/mo for 12 months with the Zales Credit Card for a total payment of $3059. 9"
        let placementText = app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS[c] %@", expectedText)
        ).firstMatch

        XCTAssertTrue(
            placementText.waitForExistence(timeout: 1),
            "Expected rendered PALA placement text to display on screen: \(expectedText)"
        )

        // Proves the placement came from the local server rather than the real API.
        let paths = await server.receivedPaths()
        XCTAssertTrue(
            paths.contains { $0.hasSuffix("/generatePlacements") },
            "Local server should have received /generatePlacements; got \(paths)"
        )
    }

    func testOpenExperienceReportsTextClickWithoutRepeatingPlacementRequest() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "CANCEL_APPLICATION"]]
        ])
        let (app, server) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")

        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-text-clicked", containing: "1").label,
            "Text clicked events received: 1"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-offer-response", containing: "Not received").label,
            "Offer response received: Not received"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-popup-status", containing: "Closed").label,
            "Popup status: Closed"
        )
        XCTAssertTrue(app.buttons["Open Experience for Placement"].isEnabled)
        let paths = await server.receivedPaths()
        XCTAssertEqual(
            paths.filter { $0.hasSuffix("/generatePlacements") }.count,
            1,
            "The textClicked callback should not trigger another placement request; got \(paths)"
        )
    }

    func testRTPSReportsTextClickWithoutRepeatingPlacementRequest() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "CANCEL_APPLICATION"]]
        ])
        let (app, server) = try await launchApp(
            stubs: [Fixtures.RTPS.approvedVirtualLookup, response]
        )

        app.tabBars.buttons["RTPS"].tap()
        app.fillDisclosureSection("Customer Info", with: ["Prescreen ID": "9001"])
        let testRTPSButton = app.buttons["Test RTPS"]
        scrollTo(testRTPSButton, in: app)
        testRTPSButton.tap()

        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-text-clicked", containing: "1").label,
            "Text clicked events received: 1"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-popup-status", containing: "Closed").label,
            "Popup status: Closed"
        )
        XCTAssertTrue(app.buttons["Test RTPS"].isEnabled)
        let paths = await server.receivedPaths()
        XCTAssertEqual(paths.filter { $0.hasSuffix("/virtual_lookup") }.count, 1)
        XCTAssertEqual(
            paths.filter { $0.hasSuffix("/generatePlacements") }.count,
            1,
            "The textClicked callback should not repeat the RTPS placement request; got \(paths)"
        )
    }

    func testYesOfferResponseIsReportedBeforeApplicationCompletion() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "OFFER_RESPONSE", "payload": "YES"]],
            ["action": ["type": "APPLICATION_COMPLETED"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")

        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-flow-status", containing: "Application completed").label,
            "Flow status: Application completed"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-offer-response", containing: "YES").label,
            "Offer response received: YES"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-popup-status", containing: "Closed").label,
            "Popup status: Closed"
        )
    }

    func testNoOfferResponseIsReportedAndClosesPopup() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "OFFER_RESPONSE", "payload": "NO"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-offer-response", containing: "NO").label,
            "Offer response received: NO"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-popup-status", containing: "Closed").label,
            "Popup status: Closed"
        )
    }

    func testNotMeOfferResponseIsReportedAndClosesPopup() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "OFFER_RESPONSE", "payload": "NOT_ME"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-offer-response", containing: "NOT_ME").label,
            "Offer response received: NOT_ME"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-popup-status", containing: "Closed").label,
            "Popup status: Closed"
        )
    }

    func testAbandonedOfferResponseRemainsDistinctWhenPopupCloses() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "OFFER_RESPONSE", "payload": "ABANDONED"]],
            ["action": ["type": "CANCEL_APPLICATION"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")

        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-flow-status", containing: "Abandoned").label,
            "Flow status: Abandoned"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-offer-response", containing: "ABANDONED").label,
            "Offer response received: ABANDONED"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-popup-status", containing: "Closed").label,
            "Popup status: Closed"
        )
    }

    func testPrescreenNoOfferResponseRemainsDistinctWhenPopupCloses() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "OFFER_RESPONSE", "payload": "PRESCREEN_NO"]],
            ["action": ["type": "CANCEL_APPLICATION"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")

        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-flow-status", containing: "Prescreen ineligible").label,
            "Flow status: Prescreen ineligible"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-offer-response", containing: "PRESCREEN_NO").label,
            "Offer response received: PRESCREEN_NO"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-popup-status", containing: "Closed").label,
            "Popup status: Closed"
        )
    }

    func testOtherResultCallbacksAndCompletionDoNotInventOfferResponse() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "RECEIVE_APPLICATION_RESULT", "payload": ["status": "APPROVED"]]],
            ["action": ["type": "APPLICATION_COMPLETED"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")

        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-flow-status", containing: "Application completed").label,
            "Flow status: Application completed"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-offer-response", containing: "Not received").label,
            "Offer response received: Not received"
        )
        XCTAssertEqual(
            waitForHostValue(app, identifier: "host-integration-popup-status", containing: "Closed").label,
            "Popup status: Closed"
        )
    }

    private func launchApp(
        stubs: [MockHttpResponse]
    ) async throws -> (app: XCUIApplication, server: MockHTTPServer) {
        let server = try MockHTTPServer(stubs: stubs)
        self.server = server
        let baseURL = try await server.start()
        return (XCUIApplication.launchFresh(mockServerURL: baseURL), server)
    }

    private func waitForHostValue(
        _ app: XCUIApplication,
        identifier: String,
        containing expectedText: String,
        timeout: TimeInterval = 15
    ) -> XCUIElement {
        expandHostEvidence(in: app)
        let value = app.staticTexts[identifier]
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if value.exists, value.label.contains(expectedText) {
                return value
            }
            if !value.exists {
                app.swipeUp()
            } else {
                usleep(100_000)
            }
        }
        XCTFail("Host integration value '\(identifier)' did not contain '\(expectedText)': \(value.label)")
        return value
    }

    private func expandHostEvidence(in app: XCUIApplication) {
        guard !hostEvidenceExpanded else { return }
        let disclosure = app.buttons["Host Integration Evidence"]
        scrollTo(disclosure, in: app)
        disclosure.tap()
        hostEvidenceExpanded = true
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, maxScrolls: Int = 12) {
        for _ in 0..<maxScrolls where !element.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable, "Element should be hittable: \(element)")
    }

    private func tapPlacementButton(_ app: XCUIApplication, title: String) {
        let button = app.buttons[title]
        scrollTo(button, in: app)
        button.tap()
    }
}
