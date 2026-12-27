//
//  FarkleViewModel.swift
//  prpht
//
//  Drives one turn of Farkle. Throw six, set aside the dice that score, then
//  decide: throw what's left for more, or bank what you have. Throw nothing
//  that scores and the turn is worth nothing.
//
//  Like blackjack, the RGS hands over the whole roll stream before the first
//  die is drawn, so choosing to throw again cannot change what comes up.
//

import Foundation
import SwiftUI

struct FarkleDie: Identifiable, Equatable {
    /// Rises across the turn so a fresh throw animates in rather than being
    /// diffed against the dice it replaced.
    let id: Int
    var face: Int
}

@MainActor
final class FarkleViewModel: ObservableObject {

    enum Phase: Equatable {
        /// Nothing staked.
        case idle
        /// Wager posted, awaiting the roll stream.
        case committing
        /// Dice on the table, player choosing what to keep.
        case choosing
        /// Threw nothing that scores. Turn over, stake gone.
        case farkled
        /// Banked, at this many points.
        case banked(Int)
    }

    // MARK: State

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var dice: [FarkleDie] = []
    @Published private(set) var selection: Set<Int> = []
    /// Points already set aside earlier in this turn, before the current throw.
    @Published private(set) var setAside: Int = 0
    /// True while the dice are tumbling, which is presentation only — the faces
    /// underneath were fixed by the server.
    @Published private(set) var tumbling = false
    @Published private(set) var note: String?
    @Published private(set) var commitment: RGSCommitment?
    @Published private(set) var lastPayout: Double?
    /// Recent banked scores, newest first. 0 is a farkle.
    @Published private(set) var history: [Int] = []

    // MARK: Config

    private let tumbleDuration: Double = 0.5

    private let bankroll: GameBankroll
    private let rgs: RGSService
    private var stream: [Int] = []
    private var drawn = 0
    private var nextDieID = 0
    private var stakeInPlay: Double = 0
    private var tumbleTask: Task<Void, Never>?

    /// Set by the head-to-head match, which wants the turn's score rather than
    /// a payout. When present the model neither debits nor credits the wallet.
    var onTurnEnded: ((Int) -> Void)?
    private var isMatchTurn: Bool { onTurnEnded != nil }

    init(bankroll: GameBankroll, rgs: RGSService) {
        self.bankroll = bankroll
        self.rgs = rgs
    }

    // MARK: Derived

    var stake: Double { bankroll.stake }
    var isBusy: Bool { phase == .committing || tumbling }
    var isChoosing: Bool { phase == .choosing }

    var selectedFaces: [Int] {
        selection.sorted().compactMap { index in
            dice.indices.contains(index) ? dice[index].face : nil
        }
    }

    /// Score for what is currently picked, or nil when the picked dice do not
    /// form a legal set — which is what greys out both actions.
    var selectionScore: Int? {
        guard !selection.isEmpty else { return nil }
        return FarkleRules.score(selectedFaces)
    }

    /// Everything this turn is worth if banked right now.
    var turnTotal: Int { setAside + (selectionScore ?? 0) }

    var bankValue: Double {
        (stake * FarkleRules.multiplier(for: turnTotal) * 100).rounded() / 100
    }

    var canAct: Bool { phase == .choosing && !tumbling && selectionScore != nil }

    /// Throwing on with nothing left means all six scored — a fresh six.
    var isHotDice: Bool { phase == .choosing && selection.count == dice.count && !dice.isEmpty }

    var outcome: Int? {
        switch phase {
        case .banked(let points): return points
        case .farkled:            return 0
        default:                  return nil
        }
    }

    var actionTitle: String {
        switch phase {
        case .idle:       return isMatchTurn ? "Throw" : "Throw for \(money(stake))"
        case .committing: return "Contacting server…"
        case .choosing:   return isHotDice ? "Hot dice — throw six" : "Throw on"
        case .farkled:    return isMatchTurn ? "Turn over" : "Throw again"
        case .banked:     return isMatchTurn ? "Turn over" : "Throw again"
        }
    }

    var statusLine: String {
        switch phase {
        case .idle:
            return "Six dice. Set aside what scores, then push or bank."
        case .committing:
            return "Opening the turn…"
        case .choosing:
            if tumbling { return "Rolling…" }
            guard selectionScore != nil else {
                return selection.isEmpty ? "Pick the dice you're keeping"
                                         : "That set doesn't score — every die has to count"
            }
            return isHotDice ? "All six scored — throw the lot again"
                             : "\(turnTotal) points on the table"
        case .farkled:
            return "Farkle. Nothing in that throw scored."
        case .banked(let points):
            return "Banked \(points) points"
        }
    }

    // MARK: Actions

    func primaryAction() async {
        switch phase {
        case .idle:              await start()
        case .choosing:          throwOn()
        case .farkled, .banked:  reset(); if !isMatchTurn { await start() }
        case .committing:        break
        }
    }

    func start() async {
        guard phase == .idle else { return }
        if !isMatchTurn {
            guard bankroll.debitStake() else {
                note = "Not enough balance for a \(money(stake)) stake."
                MGHaptics.failure()
                return
            }
        }

        note = nil
        lastPayout = nil
        setAside = 0
        selection = []
        stakeInPlay = stake
        phase = .committing

        let payload = await rgs.openFarkleRound(stake: stake)
        commitment = payload.commitment
        stream = payload.stream
        drawn = 0
        phase = .choosing
        throwDice(6)
    }

    func toggle(_ index: Int) {
        guard phase == .choosing, !tumbling, dice.indices.contains(index) else { return }
        if selection.contains(index) { selection.remove(index) } else { selection.insert(index) }
        MGHaptics.selection()
    }

    /// Picks the highest-scoring legal set on the table.
    func takeAll() {
        guard phase == .choosing, !tumbling else { return }
        let best = FarkleRules.bestKeep(dice.map(\.face))
        guard !best.indices.isEmpty else { return }
        selection = Set(best.indices)
        MGHaptics.tick(0.6)
    }

    private func throwOn() {
        guard let picked = selectionScore else { return }
        setAside += picked
        let keptIndices = selection
        var remaining = dice.enumerated()
            .filter { !keptIndices.contains($0.offset) }
            .map(\.element)
        // All six scored: the table clears and the whole set comes back.
        if remaining.isEmpty { remaining = [] }
        selection = []
        MGHaptics.thud()
        throwDice(remaining.isEmpty ? 6 : remaining.count)
    }

    func bank() {
        guard let picked = selectionScore else { return }
        let points = setAside + picked
        setAside = points
        selection = []
        phase = .banked(points)
        settle(points: points)
    }

    func reset() {
        tumbleTask?.cancel()
        tumbling = false
        phase = .idle
        dice = []
        selection = []
        setAside = 0
        commitment = nil
        lastPayout = nil
        note = nil
    }

    // MARK: Throwing

    private func throwDice(_ count: Int) {
        guard count > 0 else { return }
        let faces = (0..<count).map { _ in draw() }
        dice = faces.map { face in
            nextDieID += 1
            return FarkleDie(id: nextDieID, face: face)
        }
        selection = []

        tumbleTask?.cancel()
        tumbling = true
        tumbleTask = Task { [weak self] in
            guard let self else { return }
            // Cosmetic tumble. The landed faces came from the server stream
            // above; these intermediate ones are just the dice in the air.
            let steps = 6
            for _ in 0..<steps {
                try? await Task.sleep(nanoseconds: UInt64(self.tumbleDuration / Double(steps) * 1_000_000_000))
                if Task.isCancelled { return }
                for i in self.dice.indices { self.dice[i].face = Int.random(in: 1...6) }
                MGHaptics.tick(0.35)
            }
            if Task.isCancelled { return }
            for (i, face) in faces.enumerated() where self.dice.indices.contains(i) {
                self.dice[i].face = face
            }
            self.tumbling = false
            self.settleThrow(faces)
        }
    }

    private func settleThrow(_ faces: [Int]) {
        guard FarkleRules.hasScoring(faces) else {
            phase = .farkled
            settle(points: 0)
            return
        }
        MGHaptics.tick(0.7)
    }

    private func draw() -> Int {
        defer { drawn += 1 }
        guard !stream.isEmpty else { return Int.random(in: 1...6) }
        return stream[drawn % stream.count]
    }

    private func settle(points: Int) {
        // A match turn reports its score and leaves the money to the match.
        if let handOff = onTurnEnded {
            history.insert(points, at: 0)
            if history.count > 6 { history.removeLast() }
            points > 0 ? MGHaptics.success() : MGHaptics.failure()
            handOff(points)
            return
        }

        let multiplier = FarkleRules.multiplier(for: points)
        let payout = (stakeInPlay * multiplier * 100).rounded() / 100
        bankroll.credit(payout)
        lastPayout = payout
        bankroll.record(game: "Farkle",
                        detail: points > 0 ? "Banked \(points) points" : "Farkled",
                        stake: stakeInPlay,
                        payout: payout,
                        multiplier: multiplier)

        history.insert(points, at: 0)
        if history.count > 6 { history.removeLast() }
        points > 0 ? MGHaptics.success() : MGHaptics.failure()
    }
}

// MARK: - Preview states

#if DEBUG
extension FarkleViewModel {
    static func preview(_ state: PreviewState) -> FarkleViewModel {
        let vm = FarkleViewModel(bankroll: AppState(),
                                 rgs: MockRGSService.pinned(seed: "preview"))
        vm.commitment = RGSCommitment(roundID: "preview00000000000000000000fk",
                                      serverSeedHash: MockRGSService.sha256("preview"),
                                      clientSeed: "prpht-demo",
                                      nonce: 11)
        func table(_ faces: [Int]) {
            vm.dice = faces.enumerated().map { FarkleDie(id: $0.offset, face: $0.element) }
        }
        switch state {
        case .idle:
            vm.history = [750, 0, 1250, 300]
        case .choosing:
            table([1, 5, 3, 3, 2, 6])
            vm.selection = [0, 1]
            vm.setAside = 300
            vm.phase = .choosing
        case .farkled:
            table([2, 3, 3, 4, 6, 6])
            vm.setAside = 450
            vm.phase = .farkled
            vm.history = [0, 750, 300]
        case .banked:
            table([1, 1, 1, 4, 2, 6])
            vm.selection = [0, 1, 2]
            vm.setAside = 0
            vm.phase = .banked(1000)
            vm.lastPayout = 2.00
            vm.history = [1000, 0, 550]
        }
        return vm
    }

    enum PreviewState { case idle, choosing, farkled, banked }
}
#endif
