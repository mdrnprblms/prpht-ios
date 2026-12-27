//
//  Appearance.swift
//  prpht
//
//  Theme override. The web demo carries an explicit light/dark switch rather
//  than only following the OS, so the port keeps one and persists the choice.
//

import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light:  return "Light"
        case .dark:   return "Dark"
        }
    }

    /// nil hands the decision back to the OS.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

/// Shared defaults key, so the app root and the settings control stay in sync
/// without the mode having to travel through AppState.
let appearanceStorageKey = "appearanceMode"
