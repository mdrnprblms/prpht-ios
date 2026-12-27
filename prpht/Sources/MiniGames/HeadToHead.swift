//
//  HeadToHead.swift
//  prpht
//
//  Playing a mini-game against a friend rather than the house.
//
//  There is no server behind the demo, so the friend's turn is played here, on
//  this device, by the same rules engine the player's turn uses — the opponent
//  is honest but simulated. What the seam does give is the shape a real
//  implementation wants: a match is created, a turn is taken and scored, and
//  settlement compares two scores. Swapping in a real opponent means filling
//  `theirScore` from the wire instead of from `HeadToHeadOpponent`.
//
//  Both stakes go in the pot, so a win pays two: the same 2x the other games
//  call an even-money result.
//

import Foundation

struct GameMatch: Identifiable, Equatable {
    enum Result: String { case won, lost, tied }

    let id: String
    /// Only `.farkle` and `.blackjack` — the rest are you against the house by
    /// nature, with no turn to hand over.
    let game: MiniGame
    let opponent: String
    let stake: Double
    var myScore: Int?
    var theirScore: Int?
    /// nil until the match settles.
    var payout: Double?
    var when: Date

    var pot: Double { stake * 2 }
    var isSettled: Bool { payout != nil }

    var result: Result? {
        guard let mine = myScore, let theirs = theirScore else { return nil }
        if mine > theirs { return .won }
        if mine < theirs { return .lost }
        return .tied
    }

    /// How the two scores read on the scoreboard. Farkle counts points, and a
    /// blackjack hand counts its total — with a bust shown as the bust rather
    /// than as the zero it is worth.
    func scoreText(_ score: Int?) -> String {
        guard let score else { return "—" }
        switch game {
        case .farkle:    return score == 0 ? "Farkle" : "\(score)"
        case .blackjack: return score == 0 ? "Bust" : "\(score)"
        default:         return "\(score)"
        }
    }
}

// MARK: - The friend's turn

enum HeadToHeadOpponent {

    /// A Farkle turn played to the same strategy the payout table was tuned
    /// against: take the best-scoring set on every throw, and bank once the
    /// turn is worth more than `bankAt`. Pushing further is worse, which is
    /// exactly the trap the player is being offered.
    static func farkleTurn(stream: [Int], bankAt: Int = 350) -> Int {
        var drawn = 0
        var remaining = 6
        var total = 0

        func draw() -> Int {
            defer { drawn += 1 }
            guard !stream.isEmpty else { return Int.random(in: 1...6) }
            return stream[drawn % stream.count]
        }

        // Bounded rather than `while true`: a pathological stream should not
        // be able to spin here forever.
        for _ in 0..<40 {
            let throwing = (0..<remaining).map { _ in draw() }
            let best = FarkleRules.bestKeep(throwing)
            guard best.score > 0 else { return 0 }   // farkle, turn worth nothing
            total += best.score
            remaining -= best.indices.count
            if remaining == 0 { remaining = 6 }      // hot dice
            if total >= bankAt { return total }
        }
        return total
    }
}

// MARK: - Store

extension AppState {

    /// The friends who can be challenged: whoever is betting in the demo feed,
    /// in a stable order.
    var friendNames: [String] {
        var seen = Set<String>()
        return allFriendBets.compactMap { seen.insert($0.who).inserted ? $0.who : nil }.sorted()
    }

    /// Opens a challenge and drops a line into that friend's thread, so the
    /// invite lands where the rest of the group's chat lives.
    /// nil when the balance cannot cover the stake. The stake is taken here,
    /// when the challenge is made, which is the same moment every other game
    /// takes it — and it means an unplayed challenge is a committed one you
    /// can come back to from the thread.
    @discardableResult
    func challenge(_ friend: String, to game: MiniGame) -> GameMatch? {
        guard debitStake() else {
            showToast("Not enough balance for a \(money(MG.stake)) stake")
            return nil
        }
        let match = GameMatch(id: UUID().uuidString,
                              game: game,
                              opponent: friend,
                              stake: MG.stake,
                              myScore: nil,
                              theirScore: nil,
                              payout: nil,
                              when: Date())
        matches.insert(match, at: 0)
        post("Challenged you to \(game.title) · \(money(match.stake)) each, winner takes \(money(match.pot))",
             to: friend, fromMe: true)
        showToast("\(game.title) challenge sent to \(friend)")
        return match
    }

    /// Appends a line to a friend's thread, starting one if there isn't a
    /// conversation with them yet.
    func post(_ text: String, to friend: String, fromMe: Bool) {
        let msg = ChatMsg(fromMe: fromMe, kindBet: false, matchId: "", selection: "",
                          match: "", odds: 0, line: "", text: text, t: "now")
        if let i = conversations.firstIndex(where: { $0.who == friend }) {
            let c = conversations[i]
            // Conversation's fields are all `let`, so appending means rebuilding
            // it rather than mutating in place.
            conversations[i] = Conversation(id: c.id, who: c.who,
                                            colorHex: c.colorHex, msgs: c.msgs + [msg])
            // Bring the thread that just moved to the top of the list.
            let moved = conversations.remove(at: i)
            conversations.insert(moved, at: 0)
        } else {
            conversations.insert(Conversation(id: "h2h-\(friend.lowercased())",
                                              who: friend,
                                              colorHex: "#A6BE47",
                                              msgs: [msg]), at: 0)
        }
    }

    /// Settles a finished match: pays the pot on a win, returns the stake on a
    /// tie, and posts the result back into the thread.
    func settle(_ match: GameMatch, myScore: Int, theirScore: Int) {
        guard let index = matches.firstIndex(where: { $0.id == match.id }),
              !matches[index].isSettled else { return }

        var settled = matches[index]
        settled.myScore = myScore
        settled.theirScore = theirScore

        let multiplier: Double
        switch settled.result {
        case .won:  multiplier = 2
        case .tied: multiplier = 1
        default:    multiplier = 0
        }
        let payout = (settled.stake * multiplier * 100).rounded() / 100
        settled.payout = payout
        matches[index] = settled
        if openMatch?.id == settled.id { openMatch = settled }

        credit(payout)
        record(game: "\(settled.game.title) · vs \(settled.opponent)",
               detail: "\(settled.scoreText(myScore)) v \(settled.scoreText(theirScore))",
               stake: settled.stake,
               payout: payout,
               multiplier: multiplier)

        let line: String
        switch settled.result {
        case .won:  line = "\(settled.scoreText(myScore)) plays \(settled.scoreText(theirScore)) — that's mine 🫡"
        case .lost: line = "\(settled.scoreText(myScore)) plays \(settled.scoreText(theirScore)) — all yours"
        default:    line = "\(settled.scoreText(myScore)) apiece. Tie, stakes back"
        }
        post(line, to: settled.opponent, fromMe: true)
    }

    /// Challenges still waiting to be played, for the badge in the thread.
    func openMatches(with friend: String) -> [GameMatch] {
        matches.filter { $0.opponent == friend && !$0.isSettled }
    }
}
