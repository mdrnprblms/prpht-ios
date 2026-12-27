//
//  MiniGameTheme.swift
//  prpht
//
//  Mini-game constants and the few shared bits of chrome the two games need.
//
//  Colour and type come from `Brand` and `zalando()` in Theme.swift — the same
//  tokens the rest of the app draws with — so the games inherit the White Grape
//  palette, the Zalando Sans Expanded ramp and the light/dark pairs for free.
//  Nothing game-specific is defined here beyond the stake, the payout and the
//  card/shake/haptic helpers.
//

import SwiftUI
import UIKit

enum MG {

    // MARK: Metrics

    /// Every game in the demo is locked to a £1 micro-stake.
    static let stake: Double = 1.00
    /// Fixed coin-flip return, i.e. a 2% margin on an even-money proposition.
    static let coinFlipMultiplier: Double = 1.96
    /// Blackjack natural: three to two, the standard table rule.
    static let blackjackNaturalMultiplier: Double = 2.5
    /// Wallet the demo session opens with, matching `AppState.startingBalance`.
    static let openingBalance: Double = 10.00

    /// Corner radii used across the app's cards and controls.
    static let cardRadius: CGFloat = 14
    static let controlRadius: CGFloat = 14
}

// MARK: - Surfaces

/// The app's standard card: a faint primary wash inside a hairline of the same
/// colour, so it reads on both the light and the dark blob field.
struct MGCard: ViewModifier {
    var radius: CGFloat = MG.cardRadius
    var padding: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06))
            )
    }
}

extension View {
    func mgCard(radius: CGFloat = MG.cardRadius, padding: CGFloat = 14) -> some View {
        modifier(MGCard(radius: radius, padding: padding))
    }
}

// MARK: - Shake

/// Decaying horizontal oscillation, driven by an animatable 0…1 progress.
/// Used for the crash feedback. `travel` is the peak offset in points.
struct MGShake: GeometryEffect {
    var progress: CGFloat
    var travel: CGFloat = 9
    var shakes: CGFloat = 4

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        // Amplitude decays linearly to zero so the shake settles rather than
        // stopping dead on the last swing.
        let decay = max(0, 1 - progress)
        let dx = sin(progress * .pi * 2 * shakes) * travel * decay
        return ProjectionTransform(CGAffineTransform(translationX: dx, y: 0))
    }
}

// MARK: - Haptics

/// Thin wrapper so the view models can speak in intent rather than in
/// generator types, and so the whole thing is one no-op away from being muted.
enum MGHaptics {
    static func tick(_ intensity: CGFloat = 0.5) {
        let g = UIImpactFeedbackGenerator(style: .light)
        g.prepare()
        g.impactOccurred(intensity: intensity)
    }

    static func thud() {
        let g = UIImpactFeedbackGenerator(style: .medium)
        g.prepare()
        g.impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func failure() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
