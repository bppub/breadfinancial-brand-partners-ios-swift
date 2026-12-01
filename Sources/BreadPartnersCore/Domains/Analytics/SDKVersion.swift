//------------------------------------------------------------------------------
//  File:          SDKVersion.swift
//  Author(s):     Bread Financial
//  Date:          31 October 2026
//
//  Descriptions:  This file is part of the BreadPartners SDK for iOS,
//  providing UI components and functionalities to integrate Bread Financial
//  services into partner applications.
//
//  © 2026 Bread Financial
//------------------------------------------------------------------------------

package enum SDKVersion {
    #if BREAD_DISTRIBUTION
        package static let current = DistributionVersion.value
    #else
        package static let current = "0.0.1"
    #endif
}
