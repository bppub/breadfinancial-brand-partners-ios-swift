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

    override func setUp() async throws {
        try await super.setUp()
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
        let status = waitForHostStatus(app, containing: "popup=Closed")

        XCTAssertTrue(status.label.contains("textClicked=1"))
        XCTAssertTrue(status.label.contains("offerResponse=Not received"))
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

        let status = waitForHostStatus(app, containing: "popup=Closed")
        XCTAssertTrue(status.label.contains("textClicked=1"))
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
        let status = waitForHostStatus(app, containing: "flow=Application completed")

        XCTAssertTrue(status.label.contains("offerResponse=YES"))
        XCTAssertTrue(status.label.contains("popup=Closed"))
    }

    func testNoOfferResponseIsReportedAndClosesPopup() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "OFFER_RESPONSE", "payload": "NO"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")
        let status = waitForHostStatus(app, containing: "offerResponse=NO")

        XCTAssertTrue(status.label.contains("popup=Closed"))
    }

    func testNotMeOfferResponseIsReportedAndClosesPopup() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "OFFER_RESPONSE", "payload": "NOT_ME"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")
        let status = waitForHostStatus(app, containing: "offerResponse=NOT_ME")

        XCTAssertTrue(status.label.contains("popup=Closed"))
    }

    func testAbandonedOfferResponseRemainsDistinctWhenPopupCloses() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "OFFER_RESPONSE", "payload": "ABANDONED"]],
            ["action": ["type": "CANCEL_APPLICATION"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")
        let status = waitForHostStatus(app, containing: "offerResponse=ABANDONED")

        XCTAssertTrue(status.label.contains("flow=Abandoned"))
        XCTAssertTrue(status.label.contains("popup=Closed"))
    }

    func testPrescreenNoOfferResponseRemainsDistinctWhenPopupCloses() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "OFFER_RESPONSE", "payload": "PRESCREEN_NO"]],
            ["action": ["type": "CANCEL_APPLICATION"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")
        let status = waitForHostStatus(app, containing: "offerResponse=PRESCREEN_NO")

        XCTAssertTrue(status.label.contains("flow=Prescreen ineligible"))
        XCTAssertTrue(status.label.contains("popup=Closed"))
    }

    func testOtherResultCallbacksAndCompletionDoNotInventOfferResponse() async throws {
        let response = try Fixtures.Placements.hostExperience(messages: [
            ["action": ["type": "RECEIVE_APPLICATION_RESULT", "payload": ["status": "APPROVED"]]],
            ["action": ["type": "APPLICATION_COMPLETED"]]
        ])
        let (app, _) = try await launchApp(stubs: [response])

        tapPlacementButton(app, title: "Open Experience for Placement")
        let status = waitForHostStatus(app, containing: "flow=Application completed")

        XCTAssertTrue(status.label.contains("offerResponse=Not received"))
        XCTAssertTrue(status.label.contains("popup=Closed"))
    }

    private func launchApp(
        stubs: [MockHttpResponse]
    ) async throws -> (app: XCUIApplication, server: MockHTTPServer) {
        let server = try MockHTTPServer(stubs: stubs)
        self.server = server
        let baseURL = try await server.start()
        return (XCUIApplication.launchFresh(mockServerURL: baseURL), server)
    }

    private func waitForHostStatus(
        _ app: XCUIApplication,
        containing expectedText: String,
        timeout: TimeInterval = 15
    ) -> XCUIElement {
        let status = app.staticTexts["host-integration-status"]
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if status.exists, status.label.contains(expectedText) {
                return status
            }
            if !status.exists {
                app.swipeUp()
            } else {
                usleep(100_000)
            }
        }
        XCTFail("Host integration status did not contain '\(expectedText)': \(status.label)")
        return status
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
