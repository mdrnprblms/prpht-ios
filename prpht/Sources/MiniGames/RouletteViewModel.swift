//
//  RouletteViewModel.swift
//  prpht
//
//  Drives the £1 wheel: posts the wager, then choreographs the spin so the
//  ball decelerates into the pocket the server already picked.
//
//  Same shape as the coin flip, and for the same reason — the outcome is
//  settled before the first frame, and everything here is presentation running
//  against a number that is already fixed.
//

import Foundation
import SwiftUI
import UIKit

@MainActor
final class RouletteViewModel: ObservableObject {

    enum Phase: Equatable {
        /// Nothing staked. The bet picker is live.
        case idle
        /// Wager posted, awaiting the RGS payload.
        case committing
        /// Payload in hand, wheel running down to the known pocket.
        case spinning
        /// Ball in the pocket, summary showing.
        case settled
    }

    // MARK: State

    @Published var bet: RouletteBet = .red
    @Published private(set) var phase: Phase = .idle
    /// Wheel angle in degrees, monotonically increasing across rounds so a
    /// second spin carries on rather than rewinding.
    @Published private(set) var rotation: Double = 0
    /// Ball angle in the same (view) space. The ball runs the other way, which
    /// is how a real wheel is dealt.
    @Published private(set) var ballAngle: Double = 0
    @Published private(set) var result: RoulettePayload?
    @Published private(set) var showSummary = false
    @Published private(set) var note: String?
    @Published private(set) var commitment: RGSCommitment?
    /// Recent winning pockets, newest first — the usual board above the wheel.
    @Published private(set) var history: [Int] = []

    // MARK: Config

    /// Whole turns of the wheel, and of the ball the other way. The ball takes
    /// more of them so it visibly overtakes the wheel before it drops.
    private let wheelTurns: Double = 3
    private let ballTurns: Double = 6
    private let spinDuration: Double = 3.4

    private let bankroll: GameBankroll
    private let rgs: RGSService
    private var tickTask: Task<Void, Never>?

    init(bankroll: GameBankroll, rgs: RGSService) {
        self.bankroll = bankroll
        self.rgs = rgs
    }

    // MARK: Derived

    var isBusy: Bool { phase == .committing || phase == .spinning }
    var canSpin: Bool { !isBusy && bankroll.canCoverStake }
    var stake: Double { bankroll.stake }
    var potentialReturn: Double { (stake * bet.multiplier * 100).rounded() / 100 }

    var actionTitle: String {
        switch phase {
        case .idle, .settled: return "Spin for \(money(stake))"
        case .committing:     return "Contacting server…"
        case .spinning:       return "No more bets…"
        }
    }

    /// Number shown in the hub. Blank until the ball has actually dropped —
    /// showing it during the spin would hand the player the answer.
    var hubNumber: String? {
        guard phase == .settled, let result else { return nil }
        return String(result.pocket)
    }

    // MARK: Actions

    func select(_ bet: RouletteBet) {
        guard !isBusy, self.bet != bet else { return }
        MGHaptics.selection()
        self.bet = bet
        dismissSummary()
    }

    func spin() async {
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

        let placed = bet
        let payload = await rgs.spinRoulette(bet: placed, stake: stake)
        commitment = payload.commitment
        result = payload
        phase = .spinning

        MGHaptics.thud()
        let wheelFinal = rotation + wheelTurns * 360
        let ballFinal = ballLanding(pocket: payload.pocket, wheelFinal: wheelFinal)
        // One curve for both, so the ball settles into its pocket rather than
        // sliding across the wheel after it has stopped.
        if UIAccessibility.isReduceMotionEnabled {
            rotation = wheelFinal
            ballAngle = ballFinal
        } else {
            withAnimation(.timingCurve(0.16, 1, 0.28, 1, duration: spinDuration)) {
                rotation = wheelFinal
                ballAngle = ballFinal
            }
            scheduleSpinTicks()
            try? await Task.sleep(nanoseconds: UInt64(spinDuration * 1_000_000_000))
        }

        bankroll.credit(payload.payout)
        bankroll.record(game: "Roulette",
                        detail: "\(placed.label) · landed \(payload.pocket) \(colourWord(payload.colour))",
                        stake: payload.stake,
                        payout: payload.payout,
                        multiplier: placed.multiplier)

        history.insert(payload.pocket, at: 0)
        if history.count > 8 { history.removeLast() }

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

    private func colourWord(_ colour: RouletteColour) -> String {
        switch colour {
        case .red:   return "red"
        case .black: return "black"
        case .green: return "green"
        }
    }

    // MARK: Landing maths

    /// Ball angle that leaves it sitting over `pocket` once the wheel has come
    /// to rest at `wheelFinal`.
    ///
    /// The pocket's angle is measured on the wheel, so the ball's absolute
    /// angle has to be the wheel's plus the pocket's — that is what makes the
    /// ball land in the arc carrying the winning number rather than at a fixed
    /// point on screen.
    private func ballLanding(pocket: Int, wheelFinal: Double) -> Double {
        let step = 360.0 / Double(RouletteWheel.pockets.count)
        let pocketAngle = Double(RouletteWheel.index(of: pocket)) * step
        let want = wheelFinal + pocketAngle
        // Travel backwards past the requested turns, then take up the slack to
        // the next congruent angle in the same direction.
        let approach = ballAngle - ballTurns * 360
        var delta = (want - approach).truncatingRemainder(dividingBy: 360)
        if delta > 0 { delta -= 360 }
        return approach + delta
    }

    /// A tap per pocket the ball passes, thinning out as it slows. Same inverse
    /// of the expo-out curve the coin's ticks use: p ≈ 1 − 2^(−10t/d).
    private func scheduleSpinTicks() {
        tickTask?.cancel()
        let taps = 22
        let duration = spinDuration
        tickTask = Task { [weak self] in
            var previous: Double = 0
            for k in 1...taps {
                let p = min(0.999, Double(k) / Double(taps))
                let t = -(duration / 10) * log2(1 - p)
                let wait = max(0, t - previous)
                previous = t
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                if Task.isCancelled { return }
                await MainActor.run {
                    guard self != nil else { return }
                    MGHaptics.tick(CGFloat(0.7 - 0.45 * p))
                }
            }
        }
    }
}

// MARK: - Preview states

#if DEBUG
extension RouletteViewModel {
    static func preview(_ state: PreviewState) -> RouletteViewModel {
        let vm = RouletteViewModel(bankroll: AppState(),
                                   rgs: MockRGSService.pinned(seed: "preview"))
        let commitment = RGSCommitment(roundID: "preview00000000000000000000rl",
                                       serverSeedHash: MockRGSService.sha256("preview"),
                                       clientSeed: "prpht-demo",
                                       nonce: 4)
        switch state {
        case .idle:
            vm.history = [17, 0, 32, 5, 26]
        case .committing:
            vm.phase = .committing
        case .win:
            vm.apply(commitment: commitment, bet: .red, pocket: 32)
            vm.history = [32, 17, 0, 5]
        case .loss:
            vm.apply(commitment: commitment, bet: .red, pocket: 26)
            vm.history = [26, 32, 17, 0]
        }
        return vm
    }

    enum PreviewState { case idle, committing, win, loss }

    private func apply(commitment: RGSCommitment, bet: RouletteBet, pocket: Int) {
        self.bet = bet
        self.commitment = commitment
        self.result = RoulettePayload(commitment: commitment,
                                      reveal: RGSReveal(serverSeed: "preview",
                                                        roll: Double(pocket) / 37),
                                      bet: bet,
                                      pocket: pocket,
                                      stake: MG.stake)
        let step = 360.0 / Double(RouletteWheel.pockets.count)
        self.ballAngle = Double(RouletteWheel.index(of: pocket)) * step
        self.phase = .settled
        self.showSummary = true
    }
}
#endif
