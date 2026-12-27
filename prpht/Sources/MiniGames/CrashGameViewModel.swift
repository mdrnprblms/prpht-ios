//
//  CrashGameViewModel.swift
//  prpht
//
//  Drives the multiplier game. The RGS hands back the bust point before the
//  first frame is drawn; everything after that is presentation running against
//  a number that is already settled.
//

import Foundation
import SwiftUI

@MainActor
final class CrashGameViewModel: ObservableObject {

    enum Phase: Equatable {
        /// Nothing staked.
        case idle
        /// Stake committed, awaiting the round payload.
        case arming
        /// Curve climbing.
        case running
        /// Player got out at `multiplier`.
        case cashedOut(Double)
        /// Round busted at the server's crash point.
        case crashed
    }

    // MARK: State

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var multiplier: Double = 1.00
    /// Curve samples, x = seconds elapsed, y = multiplier.
    @Published private(set) var samples: [CGPoint] = [.zero]
    @Published private(set) var commitment: RGSCommitment?
    @Published private(set) var note: String?
    @Published private(set) var lastPayout: Double?
    /// 0…1 progress for the crash shake and the red wash. Animated, not ticked.
    @Published private(set) var shake: CGFloat = 0
    @Published private(set) var flash: CGFloat = 0
    /// Most recent bust points, newest first — the usual history strip.
    @Published private(set) var history: [Double] = []

    // MARK: Config

    /// Exponential rate. e^(0.1733·t) reaches 2x at ~4s and the 10x ceiling at
    /// ~13.3s, which keeps a full round inside a demo attention span.
    private let growth: Double = 0.1733
    /// One sample per ~33ms is already finer than the ~350pt-wide plot can
    /// resolve, and the curve is smooth between samples.
    private let baseSampleInterval: CFTimeInterval = 1.0 / 30
    /// Past this the stored curve is thinned in place and the interval doubled,
    /// so a long round costs the same per frame as a short one. Without it a
    /// 13-second round ends up re-projecting eight hundred points every frame.
    private let maxSamples = 240
    private var sampleInterval: CFTimeInterval = 1.0 / 30

    private let bankroll: GameBankroll
    private let rgs: RGSService
    private let driver = DisplayLinkDriver()
    private var round: CrashPayload?
    private var lastSampleAt: CFTimeInterval = -1

    init(bankroll: GameBankroll, rgs: RGSService) {
        self.bankroll = bankroll
        self.rgs = rgs
    }

    // MARK: Derived

    var isRunning: Bool { phase == .running }
    var isArming: Bool { phase == .arming }
    var stake: Double { bankroll.stake }
    /// What a cash-out is worth at this instant.
    var payout: Double { (stake * multiplier * 100).rounded() / 100 }

    var crashPoint: Double? {
        // Only ever surfaced once the round is over — showing it live would
        // hand the player the answer.
        guard phase == .crashed || isCashedOut else { return nil }
        return round?.crashPoint
    }

    var isCashedOut: Bool {
        if case .cashedOut = phase { return true }
        return false
    }

    var actionTitle: String {
        switch phase {
        case .idle:               return "Commit \(money(stake))"
        case .arming:             return "Opening round…"
        case .running:            return "Cash Out @ \(money(payout))"
        // Both terminal states offer the same action; the readout under the
        // curve is what says which one you are looking at.
        case .cashedOut, .crashed: return "Play again"
        }
    }

    var actionEnabled: Bool {
        switch phase {
        case .idle:              return bankroll.canCoverStake
        case .running:           return true
        case .cashedOut, .crashed: return true
        case .arming:            return false
        }
    }

    func multiplierText(_ value: Double) -> String {
        String(format: "%.2fx", value)
    }

    // MARK: Actions

    /// Single entry point behind the one button, which changes meaning with
    /// the phase: commit, then cash out, then play again.
    func primaryAction() async {
        switch phase {
        case .idle:               await commit()
        case .running:            cashOut()
        case .cashedOut, .crashed: reset()
        case .arming:             break
        }
    }

    private func commit() async {
        guard bankroll.debitStake() else {
            note = "Not enough balance for a \(money(stake)) stake."
            MGHaptics.failure()
            return
        }

        note = nil
        lastPayout = nil
        multiplier = 1.00
        samples = [CGPoint(x: 0, y: 1)]
        withAnimation(.easeOut(duration: 0.2)) { flash = 0 }
        sampleInterval = baseSampleInterval
        phase = .arming

        let payload = await rgs.openCrashRound(stake: stake)
        round = payload
        commitment = payload.commitment
        phase = .running
        MGHaptics.thud()
        lastSampleAt = -1

        driver.start { [weak self] elapsed in
            self?.tick(elapsed)
        }
    }

    private func tick(_ elapsed: CFTimeInterval) {
        guard phase == .running, let round else { return }

        let value = exp(growth * elapsed)

        if value >= round.crashPoint {
            multiplier = round.crashPoint
            appendSample(at: elapsed, value: round.crashPoint, force: true)
            crash()
            return
        }

        // Everything on screen renders the multiplier to two decimals, so
        // publishing a change finer than that spends a whole SwiftUI pass on
        // something the display cannot show. A cash-out therefore pays the
        // value that was actually on screen when the button was hit.
        if Int(value * 100) != Int(multiplier * 100) { multiplier = value }
        appendSample(at: elapsed, value: value, force: false)
    }

    private func appendSample(at elapsed: CFTimeInterval, value: Double, force: Bool) {
        guard force || elapsed - lastSampleAt >= sampleInterval else { return }
        lastSampleAt = elapsed
        samples.append(CGPoint(x: elapsed, y: value))
        guard samples.count > maxSamples else { return }
        // Halve the stored resolution and sample half as often from here on.
        // The curve is exponential and smooth, so dropping every other point
        // is invisible at this scale.
        samples = stride(from: 0, to: samples.count, by: 2).map { samples[$0] }
        sampleInterval *= 2
    }

    private func crash() {
        driver.stop()
        phase = .crashed
        record(payout: 0,
               detail: "Crashed at \(multiplierText(round?.crashPoint ?? multiplier))",
               multiplier: round?.crashPoint ?? multiplier)
        pushHistory()
        MGHaptics.failure()

        // Shake and red wash are one-shot animations, not per-frame state.
        shake = 0
        withAnimation(.linear(duration: 0.45)) { shake = 1 }
        flash = 1
        withAnimation(.easeOut(duration: 0.65)) { flash = 0 }
    }

    private func cashOut() {
        guard phase == .running else { return }
        driver.stop()
        let taken = multiplier
        let won = payout
        bankroll.credit(won)
        lastPayout = won
        phase = .cashedOut(taken)
        record(payout: won, detail: "Cashed out at \(multiplierText(taken))", multiplier: taken)
        pushHistory()
        MGHaptics.success()
    }

    private func record(payout: Double, detail: String, multiplier: Double) {
        bankroll.record(game: "Multiplier", detail: detail, stake: stake,
                        payout: payout, multiplier: multiplier)
    }

    private func pushHistory() {
        guard let point = round?.crashPoint else { return }
        history.insert(point, at: 0)
        if history.count > 8 { history.removeLast() }
    }

    func reset() {
        driver.stop()
        phase = .idle
        multiplier = 1.00
        samples = [CGPoint(x: 0, y: 1)]
        sampleInterval = baseSampleInterval
        round = nil
        commitment = nil
        lastPayout = nil
        note = nil
        shake = 0
        flash = 0
    }

    /// Views must call this when they go away — a live display link would
    /// otherwise keep ticking a round nobody can see.
    func suspend() {
        guard phase == .running else { return }
        driver.stop()
        crash()
    }
}

// MARK: - Preview states

#if DEBUG
extension CrashGameViewModel {
    static func preview(_ state: PreviewState) -> CrashGameViewModel {
        let vm = CrashGameViewModel(bankroll: AppState(),
                                    rgs: MockRGSService.pinned(seed: "preview"))
        vm.commitment = RGSCommitment(roundID: "preview0000000000000000000000cd",
                                      serverSeedHash: MockRGSService.sha256("preview"),
                                      clientSeed: "prpht-demo",
                                      nonce: 3)
        switch state {
        case .idle:
            vm.history = [1.42, 3.86, 1.01, 7.55, 2.10]
        case .running:
            vm.fill(to: 2.45)
            vm.phase = .running
        case .cashedOut:
            vm.round = vm.previewRound(crashPoint: 4.02)
            vm.fill(to: 3.18)
            vm.phase = .cashedOut(3.18)
            vm.lastPayout = 3.18
            vm.history = [3.94, 1.42, 3.86]
        case .crashed:
            vm.round = vm.previewRound(crashPoint: 1.87)
            vm.fill(to: 1.87)
            vm.phase = .crashed
            vm.history = [1.87, 1.42, 3.86, 1.01]
        }
        return vm
    }

    enum PreviewState { case idle, running, cashedOut, crashed }

    private func previewRound(crashPoint: Double) -> CrashPayload {
        CrashPayload(commitment: commitment!,
                     reveal: RGSReveal(serverSeed: "preview", roll: 0.5),
                     stake: MG.stake,
                     crashPoint: crashPoint)
    }

    /// Replays the growth curve up to `value` so previews show a real path
    /// rather than a straight line between two invented points.
    private func fill(to value: Double) {
        let end = log(value) / growth
        var points: [CGPoint] = []
        var t: Double = 0
        while t < end {
            points.append(CGPoint(x: t, y: exp(growth * t)))
            t += sampleInterval
        }
        points.append(CGPoint(x: end, y: value))
        samples = points
        multiplier = value
    }
}
#endif
