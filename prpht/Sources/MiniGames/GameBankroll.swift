//
//  GameBankroll.swift
//  prpht
//
//  The money seam for the mini-games.
//
//  The games never touch a balance directly — they ask a bankroll for a stake,
//  get a yes or a no, and hand back a payout. In the app that bankroll is
//  `AppState`, so a £1 coin flip moves the same balance the feed and the
//  betslip read, and lands in the same history as a settled bet. There is no
//  separate mini-game wallet: two balances on one screen would be a bug the
//  moment either changed.
//
//  NOTE ON OBSERVATION: the brief this started from asked for `@Observable`,
//  which requires iOS 17. This target ships iOS 16 (project.yml, deliberately),
//  so the games observe `AppState` the same way every other view does.
//

import Foundation

@MainActor
protocol GameBankroll: AnyObject {
    var balance: Double { get }
    /// Fixed micro-stake. Nothing in the demo lets the player change it.
    var stake: Double { get }

    /// Takes the stake if it is there. Returns false — without moving money —
    /// if it is not, which is the caller's cue to refuse the round.
    func debitStake() -> Bool
    func credit(_ amount: Double)
    func record(game: String, detail: String, stake: Double, payout: Double, multiplier: Double)
}

extension GameBankroll {
    var canCoverStake: Bool { balance + 1e-9 >= stake }
}

// MARK: - AppState as the house bankroll

extension AppState: GameBankroll {
    var stake: Double { MG.stake }

    func debitStake() -> Bool {
        guard canCoverStake else { return false }
        balance = ((balance - stake) * 100).rounded() / 100
        return true
    }

    func credit(_ amount: Double) {
        guard amount > 0 else { return }
        balance = ((balance + amount) * 100).rounded() / 100
    }

    /// Mini-game rounds share the account history with settled bets, so the
    /// Account sheet totals — placed, win rate, P/L — count them too.
    func record(game: String, detail: String, stake: Double, payout: Double, multiplier: Double) {
        betHistory.insert(HistoryEntry(label: game,
                                       match: detail,
                                       odds: multiplier,
                                       stake: stake,
                                       won: payout > stake,
                                       returns: payout,
                                       type: "Mini Game",
                                       when: Date()),
                          at: 0)
    }
}
