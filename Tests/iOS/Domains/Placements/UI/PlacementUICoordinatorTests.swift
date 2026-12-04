//------------------------------------------------------------------------------
//  File:          PlacementUICoordinatorTests.swift
//  Author(s):     Bread Financial
//  Date:          31 October 2026
//
//  Descriptions:  This file is part of the BreadPartners SDK for iOS,
//  providing UI components and functionalities to integrate Bread Financial
//  services into partner applications.
//
//  © 2026 Bread Financial
//------------------------------------------------------------------------------

import BreadPartnersCore
import BreadPartnersTestSupport
import Foundation
import Testing
import UIKit

@testable import BreadPartners

@Suite
@MainActor
struct PlacementUICoordinatorTests {
    @Test(arguments: [false, true], [false, true])
    func textPlacementUsesInputFlagsAndAnalytics(splitTextAndAction: Bool, forSwiftUI: Bool) async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()
        let input = makeInput(
            events: events, reporter: reporter,
            splitTextAndAction: splitTextAndAction, forSwiftUI: forSwiftUI
        )

        await makeCoordinator().presentPlacement(
            makeResponse(),
            input: input,
            onFetchFollowUpPlacement: unusedFollowUpPlacementFetcher
        )

        #expect(events.eventCount == 1)
        switch (splitTextAndAction, forSwiftUI, try #require(events.first)) {
        case (false, false, .renderTextViewWithLink): break
        case (false, true, .renderSwiftUITextViewWithLink): break
        case (true, false, .renderSeparateTextAndButton): break
        case (true, true, .renderSwiftUISeparateTextAndButton): break
        default: Issue.record("Expected the render callback selected by the input flags")
        }
        let calls = await reporter.calls(atLeast: 1)
        #expect(calls.count == 1)
        #expect(calls.first?.event == .viewPlacement)
        #expect(calls.first?.placementResponse.placementContent?.first?.id == "text")
    }

    @Test
    func missingTextContentReportsRendererErrorWithoutAnalytics() async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()

        await makeCoordinator().presentPlacement(
            RTPSTestFixtures.Response.emptyPlacements,
            input: makeInput(events: events, reporter: reporter),
            onFetchFollowUpPlacement: unusedFollowUpPlacementFetcher
        )

        let error = try #require(sdkError(from: events))
        #expect(events.eventCount == 1)
        #expect(error.code == 500)
        #expect(error.localizedDescription == Constants.noTextPlacementError)
        #expect(await reporter.calls.isEmpty)
    }

    @Test
    func showOverlayActionPresentsPopupThroughUICoordinator() async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()
        let response = makeResponse(
            popupHTML: """
                <div data-overlay-metadata data-overlay-type="EMBEDDED_OVERLAY"></div>
                <iframe src="about:blank"></iframe>
                """
        )

        await makeCoordinator().presentPlacement(
            response,
            input: makeInput(events: events, reporter: reporter),
            onFetchFollowUpPlacement: unusedFollowUpPlacementFetcher
        )

        guard case let .renderTextViewWithLink(textView) = try #require(events.first) else {
            Issue.record("Expected a tappable text view render callback")
            return
        }
        textView.tapHandler?("Apply")

        let deadline = Date().addingTimeInterval(2)
        while events.eventCount < 3, Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        #expect(events.eventCount == 3)
        guard case .renderTextViewWithLink = events.events[0],
            case .textClicked = events.events[1],
            case let .renderPopupView(view) = events.events[2]
        else {
            Issue.record("Expected initial text rendering, textClicked, then popup rendering")
            return
        }
        #expect(view is PopupController)
    }

    @Test
    func challengeUsesFactoryAndForwardsCompletion() {
        let challengeFactory = PlacementChallengeFactorySpy(controller: UIViewController())
        let coordinator = makeCoordinator(challengeFactory: challengeFactory)
        let events = EventCapture()
        var completedCookie: String?
        let logger = Logger()

        coordinator.presentChallenge(
            htmlContent: "<html>challenge</html>",
            originalURL: "https://challenge.test",
            callback: events.record,
            logger: logger,
            onComplete: { completedCookie = $0 }
        )

        #expect(challengeFactory.htmlContent == "<html>challenge</html>")
        #expect(challengeFactory.originalURL == "https://challenge.test")
        #expect(challengeFactory.logger === logger)
        guard case let .renderPopupView(view) = events.first else {
            Issue.record("Expected challenge controller to be rendered")
            return
        }
        #expect(view === challengeFactory.controller)

        challengeFactory.onComplete?("retry-cookie")
        #expect(completedCookie == "retry-cookie")
        challengeFactory.callback?(.popupClosed)
        #expect(events.eventCount == 2)
        guard case .popupClosed = events.events.last else {
            Issue.record("Expected the challenge callback to be forwarded")
            return
        }
    }

    @Test(arguments: ["Placement", NetworkChallengeConstants.domain])
    func failurePreservesChallengeErrorsAndMapsOtherErrors(domain: String) throws {
        let events = EventCapture()
        let failure = NSError(
            domain: domain,
            code: 42,
            userInfo: [NSLocalizedDescriptionKey: "request failed"]
        )

        makeCoordinator().presentFailure(failure, callback: events.record)

        let error = try #require(sdkError(from: events))
        #expect(events.eventCount == 1)
        if domain == NetworkChallengeConstants.domain {
            #expect(error === failure)
        } else {
            #expect(error.domain.isEmpty)
            #expect(error.code == 500)
            #expect(error.localizedDescription == Constants.apiError(message: "request failed"))
        }
    }

    @Test
    func embeddedPopupPublishesOrderedEvents() async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()
        let response = makeResponse(
            popupHTML: """
                <div data-overlay-metadata data-overlay-type="EMBEDDED_OVERLAY"></div>
                <iframe src="about:blank"></iframe>
                """
        )

        await makeCoordinator().presentPlacement(
            response,
            input: makeInput(events: events, reporter: reporter, openPlacementExperience: true),
            onFetchFollowUpPlacement: { _ in
                throw NSError(domain: "UnusedFollowUp", code: 1)
            }
        )

        let publishedEvents = events.events
        try #require(publishedEvents.count == 2)
        guard case .textClicked = publishedEvents[0] else {
            Issue.record("Expected textClicked to be published first")
            return
        }
        guard case let .renderPopupView(view) = publishedEvents[1] else {
            Issue.record("Expected popup controller to be published second")
            return
        }
        let popup = try #require(view as? PopupController)
        await popup.setupTask?.value
        guard case .embedded = popup.input.content else {
            Issue.record("Expected an embedded popup input")
            return
        }
        #expect(view.modalPresentationStyle == .overCurrentContext)
        #expect(view.modalTransitionStyle == .crossDissolve)
        #expect(await reporter.calls.isEmpty)

        popup.callback(.popupClosed)
        #expect(events.eventCount == 3)
        guard case .popupClosed = events.events.last else {
            Issue.record("Expected the popup callback to be forwarded")
            return
        }
    }

    @Test
    func sequentialPopupPresentationsUseCurrentStyleAndResetToDefault() async throws {
        let coordinator = makeCoordinator()
        let styleA = PopUpStyling(loaderColor: .systemRed)
        let styleB = PopUpStyling(loaderColor: .systemBlue)

        let presentedStyleA = try await presentPopupStyle(
            PlacementConfiguration(popUpStyling: styleA),
            using: coordinator
        )
        let presentedStyleB = try await presentPopupStyle(
            PlacementConfiguration(popUpStyling: styleB),
            using: coordinator
        )
        let presentedDefaultStyle = try await presentPopupStyle(
            PlacementConfiguration().withDefaultPopupStylingIfMissing(),
            using: coordinator
        )

        #expect(presentedStyleA.loaderColor == .systemRed)
        #expect(presentedStyleB.loaderColor == .systemBlue)
        #expect(presentedDefaultStyle.loaderColor == BreadPartnerDefaults.popupStyle.loaderColor)
    }

    @Test
    func productPopupReportsFollowUpFailureAndPublishesOrderedEvents() async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()
        let response = makeResponse(
            popupHTML: """
                <div data-overlay-metadata data-overlay-type="UNKNOWN"></div>
                <iframe src="about:blank"></iframe>
                """
        )

        await makeCoordinator().presentPlacement(
            response,
            input: makeInput(events: events, reporter: reporter, openPlacementExperience: true),
            onFetchFollowUpPlacement: { _ in
                throw NSError(domain: "UnusedFollowUp", code: 1)
            }
        )

        #expect(events.eventCount == 2)
        guard case .textClicked = events.events[0] else {
            Issue.record("Expected textClicked to be published first")
            return
        }
        guard case let .renderPopupView(view) = events.events[1] else {
            Issue.record("Expected popup controller to be published second")
            return
        }
        let popup = try #require(view as? PopupController)
        await popup.setupTask?.value
        guard case .product = popup.input.content else {
            Issue.record("Expected a product popup input")
            return
        }
        #expect(view.modalPresentationStyle == .overCurrentContext)
        #expect(view.modalTransitionStyle == .crossDissolve)
        #expect(await reporter.calls.isEmpty)

        #expect(events.eventCount == 3)
        guard case let .sdkError(error) = events.events[2] else {
            Issue.record("Expected the failed follow-up fetch error before popupClosed")
            return
        }
        #expect((error as NSError).code == 500)

        popup.callback(.popupClosed)
        #expect(events.eventCount == 4)
        guard case .popupClosed = events.events.last else {
            Issue.record("Expected the popup callback to be forwarded")
            return
        }
    }

    @Test(arguments: [nil, "text"] as [String?])
    func popupWithoutOverlayMetadataReportsParsingError(templateId: String?) async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()

        await makeCoordinator().presentPlacement(
            makeResponse(popupHTML: "<div data-overlay-metadata></div>", templateId: templateId),
            input: makeInput(events: events, reporter: reporter, openPlacementExperience: true),
            onFetchFollowUpPlacement: unusedFollowUpPlacementFetcher
        )

        let error = try #require(sdkError(from: events))
        #expect(events.eventCount == 1)
        #expect(error.code == 500)
        #expect(error.localizedDescription == Constants.popupPlacementParsingError)
        #expect(await reporter.calls.isEmpty)
    }

    @Test
    func emptyPlacementContentReportsParsingError() async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()
        let response = PlacementsResponse(placements: nil, placementContent: [])

        await makeCoordinator().presentPlacement(
            response,
            input: makeInput(events: events, reporter: reporter, openPlacementExperience: true),
            onFetchFollowUpPlacement: unusedFollowUpPlacementFetcher
        )

        let error = try #require(sdkError(from: events))
        #expect(events.eventCount == 1)
        #expect(error.domain.isEmpty)
        #expect(error.code == 500)
        #expect(error.localizedDescription == Constants.popupPlacementParsingError)
        #expect(await reporter.calls.isEmpty)
    }

    @Test
    func followUpResponseIsMappedBeforePopupReceivesIt() async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()
        let followUpResponse = PlacementsResponse(
            placements: nil,
            placementContent: [
                PlacementContentModel(
                    id: "follow-up",
                    contentType: "overlay",
                    contentData: ContentDataModel(
                        htmlContent: """
                            <div data-overlay-metadata data-overlay-type="EMBEDDED_OVERLAY"></div>
                            <div class="epjs-css-overlay-title">Fetched model</div>
                            <iframe src="https://application.test"></iframe>
                            """
                    ),
                    metadata: nil
                )
            ]
        )
        let fetcher = PlacementFollowUpResponseSpy(response: followUpResponse)
        let initialHTML = """
            <div data-overlay-metadata data-overlay-type="SINGLE_PRODUCT_OVERLAY"></div>
            <button class="action-button" data-content-fetch="cta-fetch-id"><span>Continue</span></button>
            """

        await makeCoordinator().presentPlacement(
            makeResponse(popupHTML: initialHTML),
            input: makeInput(events: events, reporter: reporter, openPlacementExperience: true),
            onFetchFollowUpPlacement: { id in await fetcher.fetch(id) }
        )

        guard case let .renderPopupView(view) = events.events.last else {
            Issue.record("Expected the initial placement popup to be rendered")
            return
        }
        let popup = try #require(view as? PopupController)
        popup.loadViewIfNeeded()
        await popup.setupTask?.value

        let requestedIDs = await fetcher.requestedIDs
        #expect(!requestedIDs.isEmpty)
        #expect(requestedIDs.allSatisfy { $0 == "cta-fetch-id" })
        #expect(popup.webViewContent?.webViewURL == "https://application.test")
    }

    @Test
    func followUpParserErrorReportsMappedAPIError() async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()
        let parsingError = NSError(
            domain: "PopupParser",
            code: 42,
            userInfo: [NSLocalizedDescriptionKey: "popup parsing failed"]
        )
        let fetcher = PlacementFollowUpResponseSpy(
            response: PlacementsResponse(
                placements: nil,
                placementContent: [
                    PlacementContentModel(
                        id: "follow-up",
                        contentType: "overlay",
                        contentData: ContentDataModel(htmlContent: "<div>follow-up</div>"),
                        metadata: nil
                    )
                ]
            )
        )
        let initialHTML = """
            <div data-overlay-metadata data-overlay-type="SINGLE_PRODUCT_OVERLAY"></div>
            <button class="action-button" data-content-fetch="cta-fetch-id"><span>Continue</span></button>
            """
        let coordinator = makeCoordinator(followUpPopupModelParser: { _ in
            throw parsingError
        })

        await coordinator.presentPlacement(
            makeResponse(popupHTML: initialHTML),
            input: makeInput(events: events, reporter: reporter, openPlacementExperience: true),
            onFetchFollowUpPlacement: { id in await fetcher.fetch(id) }
        )

        guard case let .renderPopupView(view) = events.events.last else {
            Issue.record("Expected the initial placement popup to be rendered")
            return
        }
        let popup = try #require(view as? PopupController)
        popup.loadViewIfNeeded()
        await popup.setupTask?.value

        let error = try #require(sdkError(from: events))
        #expect(error.localizedDescription == Constants.apiError(message: parsingError.localizedDescription))
        #expect(popup.webViewContent == nil)
    }

    @Test
    func malformedFollowUpResponseReportsPopupParsingErrorInUICoordinator() async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()
        let fetcher = PlacementFollowUpResponseSpy(
            response: PlacementsResponse(placements: nil, placementContent: [])
        )
        let initialHTML = """
            <div data-overlay-metadata data-overlay-type="SINGLE_PRODUCT_OVERLAY"></div>
            <button class="action-button" data-content-fetch="cta-fetch-id"><span>Continue</span></button>
            """

        await makeCoordinator().presentPlacement(
            makeResponse(popupHTML: initialHTML),
            input: makeInput(events: events, reporter: reporter, openPlacementExperience: true),
            onFetchFollowUpPlacement: { id in await fetcher.fetch(id) }
        )

        guard case let .renderPopupView(view) = events.events.last else {
            Issue.record("Expected the initial placement popup to be rendered")
            return
        }
        let popup = try #require(view as? PopupController)
        popup.loadViewIfNeeded()
        await popup.setupTask?.value

        let error = try #require(sdkError(from: events))
        #expect(error.localizedDescription == Constants.popupPlacementParsingError)
        #expect(popup.webViewContent == nil)
    }

    @Test
    func followUpContentWithoutHTMLUsesEmptyStringFallback() async throws {
        let reporter = AnalyticsReporterSpy()
        let events = EventCapture()
        let fetcher = PlacementFollowUpResponseSpy(
            response: PlacementsResponse(
                placements: nil,
                placementContent: [
                    PlacementContentModel(
                        id: "follow-up",
                        contentType: "overlay",
                        contentData: ContentDataModel(htmlContent: nil),
                        metadata: nil
                    )
                ]
            )
        )
        let initialHTML = """
            <div data-overlay-metadata data-overlay-type="SINGLE_PRODUCT_OVERLAY"></div>
            <button class="action-button" data-content-fetch="cta-fetch-id"><span>Continue</span></button>
            """

        await makeCoordinator().presentPlacement(
            makeResponse(popupHTML: initialHTML),
            input: makeInput(events: events, reporter: reporter, openPlacementExperience: true),
            onFetchFollowUpPlacement: { id in await fetcher.fetch(id) }
        )

        guard case let .renderPopupView(view) = events.events.last else {
            Issue.record("Expected the initial placement popup to be rendered")
            return
        }
        let popup = try #require(view as? PopupController)
        popup.loadViewIfNeeded()
        await popup.setupTask?.value

        #expect(!events.containsSDKError)
        #expect(popup.webViewContent?.webViewURL.isEmpty == true)
    }

    private func makeCoordinator(
        challengeFactory: PlacementChallengeFactorySpy = PlacementChallengeFactorySpy(
            controller: UIViewController()
        ),
        followUpPopupModelParser: (@Sendable (String) async throws -> PopupPlacementModel?)? = nil
    ) -> PlacementUICoordinator {
        guard let followUpPopupModelParser else {
            return PlacementUICoordinator(challengeFactory: challengeFactory)
        }
        return PlacementUICoordinator(
            challengeFactory: challengeFactory,
            followUpPopupModelParser: followUpPopupModelParser
        )
    }

    private var unusedFollowUpPlacementFetcher: @MainActor @Sendable (String?) async throws -> PlacementsResponse {
        { _ in PlacementsResponse(placements: nil, placementContent: []) }
    }

    private func makeInput(
        events: EventCapture,
        reporter: any AnalyticsReporting,
        splitTextAndAction: Bool = false,
        forSwiftUI: Bool = false,
        openPlacementExperience: Bool = false,
        placementsConfiguration: PlacementConfiguration = PlacementConfiguration()
            .withDefaultPopupStylingIfMissing()
    ) -> PlacementCoordinatorInput {
        PlacementCoordinatorInput(
            httpClient: HTTPClientSpy(outcomes: []),
            analyticsReporter: reporter,
            integrationKey: "integration-key",
            merchantConfiguration: MerchantConfiguration(),
            placementsConfiguration: placementsConfiguration,
            splitTextAndAction: splitTextAndAction,
            openPlacementExperience: openPlacementExperience,
            forSwiftUI: forSwiftUI,
            logger: Logger(),
            callback: events.record
        )
    }

    private func presentPopupStyle(
        _ configuration: PlacementConfiguration,
        using coordinator: PlacementUICoordinator
    ) async throws -> PopUpStyling {
        let events = EventCapture()
        let response = makeResponse(
            popupHTML: """
                <div data-overlay-metadata data-overlay-type="EMBEDDED_OVERLAY"></div>
                <iframe src="about:blank"></iframe>
                """
        )
        await coordinator.presentPlacement(
            response,
            input: makeInput(
                events: events,
                reporter: AnalyticsReporterSpy(),
                openPlacementExperience: true,
                placementsConfiguration: configuration
            ),
            onFetchFollowUpPlacement: unusedFollowUpPlacementFetcher
        )

        let popup = try #require(
            events.events.compactMap { event -> PopupController? in
                guard case let .renderPopupView(view) = event else { return nil }
                return view as? PopupController
            }.last
        )
        return popup.input.style
    }

    private func makeResponse(popupHTML: String? = nil, templateId: String? = "product-overlay") -> PlacementsResponse {
        var content = [
            PlacementContentModel(
                id: "text", contentType: "text",
                contentData: ContentDataModel(
                    htmlContent: """
                        <div class="ep-text-placement" data-action-type="SHOW_OVERLAY" data-action-content-id="popup">
                            <div class="epjs-body">Offer <span class="epjs-body-action"><a>Apply</a></span></div>
                        </div>
                        """
                ),
                metadata: nil
            )
        ]
        if let popupHTML {
            content.append(
                PlacementContentModel(
                    id: "popup", contentType: "overlay",
                    contentData: ContentDataModel(htmlContent: popupHTML),
                    metadata: MetadataModel(placementId: nil, productType: nil, messageId: nil, templateId: templateId)
                )
            )
        }
        return PlacementsResponse(placements: nil, placementContent: content)
    }

    private func sdkError(from events: EventCapture) -> NSError? {
        for event in events.events {
            if case let .sdkError(error) = event {
                return error as NSError
            }
        }
        Issue.record("Expected an SDK error event")
        return nil
    }
}

@MainActor
private final class PlacementChallengeFactorySpy: ChallengeControllerFactory, @unchecked Sendable {
    let controller: UIViewController
    private(set) var htmlContent: String?
    private(set) var originalURL: String?
    private(set) var logger: Logger?
    private(set) var onComplete: ((String) -> Void)?
    private(set) var callback: ((BreadPartnerEvents) -> Void)?

    init(controller: UIViewController) {
        self.controller = controller
    }

    func makeChallengeController(
        htmlContent: String,
        originalURL: String,
        callback: @escaping (BreadPartnerEvents) -> Void,
        onComplete: @escaping (String) -> Void,
        logger: Logger
    ) -> UIViewController {
        self.htmlContent = htmlContent
        self.originalURL = originalURL
        self.logger = logger
        self.onComplete = onComplete
        self.callback = callback
        return controller
    }
}

private actor PlacementFollowUpResponseSpy {
    private let response: PlacementsResponse
    private(set) var requestedIDs: [String?] = []

    init(response: PlacementsResponse) {
        self.response = response
    }

    func fetch(_ placementID: String?) -> PlacementsResponse {
        requestedIDs.append(placementID)
        return response
    }
}
