//
//  BlackjackViewModel.swift
//  prpht
//
//  Drives the £1 blackjack hand. Unlike the pure-chance games this one has
//  decisions in it, so the RGS hands over the whole shuffled shoe up front and
//  the model deals off the top: the player's hit/stand/split cannot change what
//  the next card is, and the revealed seed rebuilds the same shoe.
//
//  Table rules: dealer stands on all seventeens, a natural pays three to two,
//  double on any first two cards, split a pair once. No insurance, no
//  surrender, and no re-splitting — a second split needs a betting box the feed
//  card has no room for.
//

import Foundation
import SwiftUI

/// One box in front of the player. There are two of these only after a split.
struct PlayerHand: Identifiable, Equatable {
    let id: Int
    var cards: [Card] = []
    /// This box's own stake. Doubling raises it; the pot is the sum.
    var stake: Double
    var isDoubled = false
    var isStood = false
    /// Positions in `cards` of aces the player has chosen to count as one.
    var acesLow: Set<Int> = []
    /// Set when the hand settles.
    var result: BlackjackViewModel.Outcome?

    var score: (total: Int, soft: Bool) { Hand.score(cards, forcedLow: acesLow) }
    var total: Int { score.total }
    var isBust: Bool { total > 21 }
    /// A natural only counts on the two cards originally dealt — twenty-one
    /// off a split is an ordinary twenty-one.
    var isNatural: Bool { cards.count == 2 && total == 21 && !isSplit }
    var isSplit = false
    /// Finished with, one way or another.
    var isClosed: Bool { isStood || isBust }
}

@MainActor
final class BlackjackViewModel: ObservableObject {

    enum Phase: Equatable {
        /// Nothing staked.
        case idle
        /// Wager posted, awaiting the shoe.
        case committing
        /// Opening four cards going down.
        case dealing
        /// A player box is live.
        case playerTurn
        /// Hole card turned, second hand drawing.
        case dealerTurn
        /// Everything settled.
        case settled
    }

    enum Outcome: Equatable {
        case blackjack
        case win
        case dealerBust
        case push
        case bust
        case loss

        var isWin: Bool {
            switch self {
            case .blackjack, .win, .dealerBust: return true
            case .push, .bust, .loss:           return false
            }
        }

        var headline: String {
            switch self {
            case .blackjack:  return "Blackjack!"
            case .win:        return "You win"
            case .dealerBust: return "Dealer bust"
            case .push:       return "Push"
            case .bust:       return "Bust"
            case .loss:       return "Dealer wins"
            }
        }

        var short: String {
            switch self {
            case .blackjack:  return "BJ"
            case .win, .dealerBust: return "WON"
            case .push:       return "PUSH"
            case .bust:       return "BUST"
            case .loss:       return "LOST"
            }
        }
    }

    // MARK: State

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var hands: [PlayerHand] = []
    /// Box currently being played.
    @Published private(set) var activeHand = 0
    @Published private(set) var dealer: [Card] = []
    /// The dealer's second card stays face down until the player is done.
    @Published private(set) var holeHidden = true
    @Published private(set) var note: String?
    @Published private(set) var commitment: RGSCommitment?
    @Published private(set) var lastPayout: Double?
    /// Recent results, newest first.
    @Published private(set) var history: [Outcome] = []

    // MARK: Config

    /// A natural pays three to two; an ordinary win pays even money; a push
    /// returns the stake. The whole house edge is the player acting first.
    private let naturalMultiplier: Double = MG.blackjackNaturalMultiplier
    private let winMultiplier: Double = 2.0
    private let pushMultiplier: Double = 1.0
    /// Dealer stands on all seventeens, soft ones included.
    private let dealerStandsOn = 17
    /// Beat between cards, so a hand deals rather than appearing at once.
    private let dealBeat: Double = 0.28

    /// Set for a head-to-head. The second hand belongs to this friend rather
    /// than the house — which needs no new game logic, because "draw to
    /// seventeen, then compare" is exactly what the dealer already does.
    var opponent: String?
    /// Reports the finished hand to the match, which owns the money.
    var onMatchEnded: ((Int, Int) -> Void)?
    private var isMatchHand: Bool { onMatchEnded != nil }

    private let bankroll: GameBankroll
    private let rgs: RGSService
    private var shoe: [Card] = []
    private var drawn = 0
    private var nextHandID = 0

    init(bankroll: GameBankroll, rgs: RGSService) {
        self.bankroll = bankroll
        self.rgs = rgs
    }

    // MARK: Derived

    var isBusy: Bool { phase == .committing || phase == .dealing || phase == .dealerTurn }
    var isPlayerTurn: Bool { phase == .playerTurn }
    var stake: Double { bankroll.stake }
    var isSplit: Bool { hands.count > 1 }

    /// Who the second hand belongs to.
    var opponentLabel: String { opponent ?? "Dealer" }

    /// Cards in the box being played. Kept for the head-to-head, which only
    /// ever has one.
    var player: [Card] { hands.indices.contains(activeHand) ? hands[activeHand].cards : [] }
    var playerScore: Int { hands.indices.contains(activeHand) ? hands[activeHand].total : 0 }
    var playerSoft: Bool { hands.indices.contains(activeHand) ? hands[activeHand].score.soft : false }

    /// What the dealer is showing. With the hole card down that is the up card
    /// alone, which is all the player is entitled to know.
    var dealerScore: Int {
        holeHidden ? Hand.score(Array(dealer.prefix(1))).total : Hand.score(dealer).total
    }

    /// The overall verdict, which is the only one when there was no split.
    var outcome: Outcome? { phase == .settled ? hands.first?.result : nil }
    var isSettled: Bool { phase == .settled }

    /// Everything staked across the boxes.
    var atRisk: Double { hands.reduce(0) { $0 + $1.stake } }

    var canSplit: Bool {
        guard phase == .playerTurn, !isMatchHand, hands.count == 1,
              let hand = hands.first, hand.cards.count == 2 else { return false }
        return hand.cards[0].rank == hand.cards[1].rank && bankroll.canCoverStake
    }

    var canDouble: Bool {
        guard phase == .playerTurn, !isMatchHand,
              hands.indices.contains(activeHand) else { return false }
        return hands[activeHand].cards.count == 2 && bankroll.canCoverStake
    }

    var actionTitle: String {
        switch phase {
        case .idle:        return isMatchHand ? "Deal" : "Deal for \(money(stake))"
        case .committing:  return "Contacting server…"
        case .dealing:     return "Dealing…"
        case .playerTurn:  return "Stand"
        case .dealerTurn:  return "\(opponentLabel) plays…"
        case .settled:     return isMatchHand ? "Hand over" : "Deal again"
        }
    }

    var canAct: Bool {
        switch phase {
        case .idle:       return bankroll.canCoverStake
        case .settled:    return !isMatchHand
        case .playerTurn: return true
        default:          return false
        }
    }

    // MARK: Actions

    /// The one primary button: deal, then stand, then deal again.
    func primaryAction() async {
        switch phase {
        case .idle:       await deal()
        case .playerTurn: await stand()
        case .settled:    reset(); await deal()
        default:          break
        }
    }

    private func deal() async {
        // In a match the stake went into the pot when the challenge opened.
        if !isMatchHand, !bankroll.debitStake() {
            note = "Not enough balance for a \(money(stake)) stake."
            MGHaptics.failure()
            return
        }

        note = nil
        lastPayout = nil
        dealer = []
        holeHidden = true
        drawn = 0
        nextHandID = 0
        hands = [PlayerHand(id: nextHandID, stake: stake)]
        activeHand = 0
        phase = .committing

        let payload = await rgs.openBlackjackRound(stake: stake)
        commitment = payload.commitment
        shoe = payload.shoe
        phase = .dealing

        // Player, dealer, player, dealer — the way it is actually dealt.
        for step in 0..<4 {
            try? await Task.sleep(nanoseconds: UInt64(dealBeat * 1_000_000_000))
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                if step.isMultiple(of: 2) { hands[0].cards.append(draw()) }
                else { dealer.append(draw()) }
            }
            MGHaptics.tick(0.55)
        }

        // Naturals resolve before anyone acts.
        if hands[0].isNatural || Hand.isNatural(dealer) {
            revealHole()
            await settleAll()
            return
        }

        phase = .playerTurn
    }

    func hit() async {
        guard phase == .playerTurn, hands.indices.contains(activeHand) else { return }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            hands[activeHand].cards.append(draw())
        }
        MGHaptics.tick(0.7)

        if hands[activeHand].isBust {
            hands[activeHand].isStood = true
            await advance()
        } else if hands[activeHand].total == 21 {
            // Twenty-one needs no decision.
            await stand()
        }
    }

    private func stand() async {
        guard phase == .playerTurn, hands.indices.contains(activeHand) else { return }
        hands[activeHand].isStood = true
        await advance()
    }

    /// Doubles this box's stake for exactly one more card, then closes it.
    func double() async {
        guard canDouble, bankroll.debitStake() else { return }
        hands[activeHand].stake += stake
        hands[activeHand].isDoubled = true
        MGHaptics.thud()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            hands[activeHand].cards.append(draw())
        }
        try? await Task.sleep(nanoseconds: UInt64(0.35 * 1_000_000_000))
        hands[activeHand].isStood = true
        await advance()
    }

    /// Splits a pair into two boxes, each taking one of the cards and a fresh
    /// card on top, with a second stake behind the new one.
    func split() async {
        guard canSplit, bankroll.debitStake() else { return }
        MGHaptics.thud()

        nextHandID += 1
        let moved = hands[0].cards.removeLast()
        var second = PlayerHand(id: nextHandID, stake: stake)
        second.cards = [moved]
        second.isSplit = true

        withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) {
            hands[0].isSplit = true
            // A forced-low ace on the original hand no longer refers to a card
            // that is still there, so the choice is cleared with the split.
            hands[0].acesLow = []
            hands.append(second)
        }

        // One fresh card onto each box, in order.
        for index in hands.indices {
            try? await Task.sleep(nanoseconds: UInt64(dealBeat * 1_000_000_000))
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                hands[index].cards.append(draw())
            }
            MGHaptics.tick(0.55)
        }
        activeHand = 0
    }

    /// Flips one ace in the active box between eleven and one.
    func toggleAce(_ index: Int) {
        guard phase == .playerTurn, hands.indices.contains(activeHand),
              hands[activeHand].cards.indices.contains(index),
              hands[activeHand].cards[index].rank == 1 else { return }

        var hand = hands[activeHand]
        if hand.acesLow.contains(index) {
            // Going back up to eleven is only offered when it does not bust —
            // there is no reading of the rules where busting yourself on
            // purpose is the move.
            var raised = hand
            raised.acesLow.remove(index)
            guard !raised.isBust else {
                MGHaptics.failure()
                return
            }
            hand = raised
        } else {
            hand.acesLow.insert(index)
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
            hands[activeHand] = hand
        }
        MGHaptics.selection()
    }

    /// Value an ace is currently counting as, for the badge on the card.
    func aceValue(handIndex: Int, cardIndex: Int) -> Int? {
        guard hands.indices.contains(handIndex) else { return nil }
        let hand = hands[handIndex]
        guard hand.cards.indices.contains(cardIndex),
              hand.cards[cardIndex].rank == 1 else { return nil }
        return Hand.aceValues(hand.cards, forcedLow: hand.acesLow)[cardIndex]
    }

    func reset() {
        phase = .idle
        hands = []
        dealer = []
        holeHidden = true
        commitment = nil
        lastPayout = nil
        note = nil
        activeHand = 0
    }

    // MARK: Round plumbing

    /// Moves to the next unfinished box, or hands over to the dealer.
    private func advance() async {
        if let next = hands.indices.first(where: { $0 > activeHand && !hands[$0].isClosed }) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { activeHand = next }
            MGHaptics.tick(0.5)
            return
        }
        await dealerTurn()
    }

    private func dealerTurn() async {
        phase = .dealerTurn
        try? await Task.sleep(nanoseconds: UInt64(0.25 * 1_000_000_000))
        revealHole()
        MGHaptics.tick(0.7)

        // No live box left to beat: the dealer does not need to draw.
        if hands.contains(where: { !$0.isBust }) {
            while Hand.score(dealer).total < dealerStandsOn {
                try? await Task.sleep(nanoseconds: UInt64(dealBeat * 1_000_000_000))
                withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                    dealer.append(draw())
                }
                MGHaptics.tick(0.55)
            }
        }

        try? await Task.sleep(nanoseconds: UInt64(0.2 * 1_000_000_000))
        await settleAll()
    }

    private func draw() -> Card {
        defer { drawn += 1 }
        // The shoe is a full deck and a hand cannot get near the end of it, so
        // the wrap is belt and braces rather than a real shuffle point.
        return shoe[drawn % shoe.count]
    }

    private func revealHole() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { holeHidden = false }
    }

    /// Scores every box against the dealer and pays out.
    private func settleAll() async {
        let theirs = Hand.score(dealer).total
        let dealerNatural = Hand.isNatural(dealer)
        var payout: Double = 0

        for index in hands.indices {
            let hand = hands[index]
            let outcome: Outcome
            if hand.isBust                         { outcome = .bust }
            else if hand.isNatural && !dealerNatural { outcome = .blackjack }
            else if dealerNatural && !hand.isNatural { outcome = .loss }
            else if theirs > 21                    { outcome = .dealerBust }
            else if theirs > hand.total            { outcome = .loss }
            else if theirs < hand.total            { outcome = .win }
            else                                   { outcome = .push }

            hands[index].result = outcome

            let multiplier: Double
            switch outcome {
            case .blackjack:        multiplier = naturalMultiplier
            case .win, .dealerBust: multiplier = winMultiplier
            case .push:             multiplier = pushMultiplier
            case .bust, .loss:      multiplier = 0
            }
            payout += (hand.stake * multiplier * 100).rounded() / 100
        }

        history.insert(contentsOf: hands.compactMap(\.result), at: 0)
        if history.count > 6 { history.removeLast(history.count - 6) }

        // Not inside `withAnimation`: the hole-card reveal spring is still in
        // flight, and nothing here interpolates — the verdict and the button
        // label are text. Overlapping transactions on the same object once left
        // the button showing the opponent's turn after the hand had settled.
        phase = .settled
        lastPayout = payout
        (payout > atRisk) ? MGHaptics.success() : MGHaptics.failure()

        // A match hand reports its totals and leaves the pot to the match. A
        // bust reports zero so the scoreboard reads it as a bust rather than as
        // a total that might still beat something.
        if let handOff = onMatchEnded {
            let mine = hands[0]
            handOff(mine.isBust ? 0 : mine.total, theirs > 21 ? 0 : theirs)
            return
        }

        bankroll.credit(payout)
        let staked = atRisk
        bankroll.record(game: "Blackjack",
                        detail: hands.count > 1
                            ? "Split · \(hands.map { $0.result?.short ?? "—" }.joined(separator: " / "))"
                            : "\(hands[0].result?.headline ?? "") · \(hands[0].total) v \(theirs)",
                        stake: staked,
                        payout: payout,
                        multiplier: staked > 0 ? (payout / staked * 100).rounded() / 100 : 0)
    }
}

// MARK: - Preview states

#if DEBUG
extension BlackjackViewModel {
    static func preview(_ state: PreviewState) -> BlackjackViewModel {
        let vm = BlackjackViewModel(bankroll: AppState(),
                                    rgs: MockRGSService.pinned(seed: "preview"))
        vm.commitment = RGSCommitment(roundID: "preview00000000000000000000bj",
                                      serverSeedHash: MockRGSService.sha256("preview"),
                                      clientSeed: "prpht-demo",
                                      nonce: 9)
        func box(_ cards: [Card], stake: Double = MG.stake,
                 split: Bool = false, result: Outcome? = nil, id: Int = 0) -> PlayerHand {
            var hand = PlayerHand(id: id, stake: stake)
            hand.cards = cards
            hand.isSplit = split
            hand.result = result
            return hand
        }

        switch state {
        case .idle:
            break
        case .playerTurn:
            vm.hands = [box([Card(rank: 1, suit: .spades), Card(rank: 6, suit: .hearts)])]
            vm.dealer = [Card(rank: 9, suit: .clubs), Card(rank: 4, suit: .diamonds)]
            vm.phase = .playerTurn
        case .split:
            vm.hands = [box([Card(rank: 8, suit: .hearts), Card(rank: 3, suit: .clubs)], split: true, id: 0),
                        box([Card(rank: 8, suit: .spades), Card(rank: 10, suit: .diamonds)], split: true, id: 1)]
            vm.dealer = [Card(rank: 9, suit: .clubs), Card(rank: 4, suit: .diamonds)]
            vm.phase = .playerTurn
        case .blackjack:
            vm.hands = [box([Card(rank: 1, suit: .spades), Card(rank: 13, suit: .hearts)], result: .blackjack)]
            vm.dealer = [Card(rank: 9, suit: .clubs), Card(rank: 7, suit: .diamonds)]
            vm.holeHidden = false
            vm.lastPayout = 2.50
            vm.phase = .settled
            vm.history = [.blackjack, .loss, .win]
        }
        return vm
    }

    enum PreviewState { case idle, playerTurn, split, blackjack }
}
#endif
