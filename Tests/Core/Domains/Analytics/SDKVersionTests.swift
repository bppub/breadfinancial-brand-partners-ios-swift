//------------------------------------------------------------------------------
//  File:          SDKVersionTests.swift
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
import Testing

@Suite
struct SDKVersionTests {
    @Test
    func sourceBuildUsesDevelopmentVersion() {
        #expect(SDKVersion.current == "0.0.1")
    }
}
