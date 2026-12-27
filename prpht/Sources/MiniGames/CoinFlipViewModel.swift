//
//  CoinFlipViewModel.swift
//  prpht
//
//  Drives the £1 coin flip: dispatches the wager, then choreographs the spin
//  so it decelerates onto the face the server already chose.
//

import Foundation
import SwiftUI
import UIKit

@MainActor
final class CoinFlipViewModel: ObservableObject {

    enum Phase: Equatable {
        /// Nothing staked. The toggle is live.
        case idle
        /// Wager posted, awaiting the RGS payload.
        case committing
        /// Payload in hand, coin spinning toward the known result.
        case flipping
        /// Landed, summary showing.
        case settled
    }

    // MARK: State

    @Published var call: CoinFace = .heads
    @Published private(set) var phase: Phase = .idle
    /// Absolute rotation in degrees about the X axis. Monotonically increasing
    /// across rounds so consecutive flips carry on rather than rewinding.
    @Published private(set) var rotation: Double = 0
    @Published private(set) var result: CoinFlipPayload?
    @Published private(set) var showSummary = false
    @Published private(set) var note: String?

    /// Round-info strip: the commitment is shown while the round is live, and
    /// only the reveal makes it verifiable afterwards.
    @Published private(set) var commitment: RGSCommitment?

    // MARK: Config

    /// Whole turns the coin takes before landing.
    private let turns: Double = 5
    private let spinDuration: Double = 1.9

    private let bankroll: GameBankroll
    private let rgs: RGSService
    private var tickTask: Task<Void, Never>?

    init(bankroll: GameBankroll, rgs: RGSService) {
        self.bankroll = bankroll
        self.rgs = rgs
    }

    // MARK: Derived

    var isBusy: Bool { phase == .committing || phase == .flipping }
    var canFlip: Bool { !isBusy && bankroll.canCoverStake }
    var stake: Double { bankroll.stake }
    var potentialReturn: Double { (stake * MG.coinFlipMultiplier * 100).rounded() / 100 }

    var actionTitle: String {
        switch phase {
        case .idle, .settled: return "Flip for \(money(stake))"
        case .committing:     return "Contacting server…"
        case .flipping:       return "Flipping…"
        }
    }

    // MARK: Actions

    func select(_ face: CoinFace) {
        guard !isBusy, call != face else { return }
        MGHaptics.selection()
        call = face
        // A fresh pick clears the previous round's verdict rather than leaving
        // a stale win banner over a new call.
        dismissSummary()
    }

    func flip() async {
        guard !isBusy else { return }
        guard bankroll.debitStake() else {
            note = "Not enough balance for a \(money(stake)) stake."
            MGHaptics.failure()
            return
        }

        note = nil
        result = nil
        withAnimation(.easeOut(duration: 0.2)) { showSummary = false }
        phase = .committing

        let called = call
        let payload = await rgs.flip(call: called, stake: stake)
        commitment = payload.commitment
        result = payload
        phase = .flipping

        MGHaptics.thud()
        if UIAccessibility.isReduceMotionEnabled {
            rotation = landingAngle(for: payload.landed)
        } else {
            withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: spinDuration)) {
                rotation = landingAngle(for: payload.landed)
            }
            scheduleSpinTicks()
            try? await Task.sleep(nanoseconds: UInt64(spinDuration * 1_000_000_000))
        }

        bankroll.credit(payload.payout)
        bankroll.record(game: "Coin Flip",
                        detail: "Called \(called.label) · landed \(payload.landed.label)",
                        stake: payload.stake,
                        payout: payload.payout,
                        multiplier: payload.multiplier)

        phase = .settled
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { showSummary = true }
        payload.won ? MGHaptics.success() : MGHaptics.failure()
    }

    func dismissSummary() {
        guard showSummary else { return }
        withAnimation(.easeOut(duration: 0.22)) { showSummary = false }
    }

    func reset() {
        tickTask?.cancel()
        phase = .idle
        result = nil
        commitment = nil
        showSummary = false
        note = nil
    }

    // MARK: Landing maths

    /// Next angle past `turns` full spins that shows `face` upright.
    ///
    /// Heads is face-up at 0° (mod 360), tails at 180°, matching the flip
    /// container's `cos(angle) >= 0` face test.
    private func landingAngle(for face: CoinFace) -> Double {
        let target = rotation + turns * 360
        let want: Double = face == .heads ? 0 : 180
        var delta = (want - target).truncatingRemainder(dividingBy: 360)
        if delta < 0 { delta += 360 }
        return target + delta
    }

    /// One light tap per half-turn, spaced to match the spin's deceleration so
    /// the coin feels like it is slowing in the hand and not just on screen.
    ///
    /// Tap *k* fires when the animation has covered fraction `p` of its travel.
    /// The spin uses an expo-out curve, p ≈ 1 − 2^(−10t/d), so the time for a
    /// given p inverts to t = −(d/10)·log₂(1 − p).
    private func scheduleSpinTicks() {
        tickTask?.cancel()
        let halfTurns = Int(turns * 2)
        let duration = spinDuration
        tickTask = Task { [weak self] in
            var previous: Double = 0
            for k in 1...halfTurns {
                let p = min(0.999, Double(k) / Double(halfTurns))
                let t = -(duration / 10) * log2(1 - p)
                let wait = max(0, t - previous)
                previous = t
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                if Task.isCancelled { return }
                // Taps soften as the coin loses speed.
                await MainActor.run {
                    guard self != nil else { return }
                    MGHaptics.tick(CGFloat(0.75 - 0.5 * p))
                }
            }
        }
    }
}

// MARK: - Preview states

#if DEBUG
extension CoinFlipViewModel {
    /// Builds a view model parked in one of the states the previews cover.
    /// The pinned seeds below are chosen so the RGS returns the face named.
    static func preview(_ state: PreviewState) -> CoinFlipViewModel {
        let vm = CoinFlipViewModel(bankroll: AppState(),
                                   rgs: MockRGSService.pinned(seed: "preview"))
        let commitment = RGSCommitment(roundID: "preview0000000000000000000000ab",
                                       serverSeedHash: MockRGSService.sha256("preview"),
                                       clientSeed: "prpht-demo",
                                       nonce: 7)
        switch state {
        case .idle:
            break
        case .committing:
            vm.phase = .committing
        case .win:
            vm.apply(commitment: commitment, call: .heads, landed: .heads, settled: true)
        case .loss:
            vm.apply(commitment: commitment, call: .heads, landed: .tails, settled: true)
        }
        return vm
    }

    enum PreviewState { case idle, committing, win, loss }

    private func apply(commitment: RGSCommitment, call: CoinFace, landed: CoinFace, settled: Bool) {
        self.call = call
        self.commitment = commitment
        self.result = CoinFlipPayload(commitment: commitment,
                                      reveal: RGSReveal(serverSeed: "preview", roll: landed == .heads ? 0.21 : 0.78),
                                      call: call,
                                      landed: landed,
                                      stake: MG.stake,
                                      multiplier: MG.coinFlipMultiplier)
        self.rotation = landed == .heads ? 0 : 180
        self.phase = settled ? .settled : .flipping
        self.showSummary = settled
    }
}
#endif
