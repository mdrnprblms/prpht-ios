//
//  prphtApp.swift
//  prpht
//

import SwiftUI

@main
struct prphtApp: App {
    /// Applied at the scene root so the override reaches sheets too — they are
    /// hosted in the same window, which is what preferredColorScheme restyles.
    @AppStorage(appearanceStorageKey) private var appearance: AppearanceMode = .system

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Brand.whiteGrape)
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}
