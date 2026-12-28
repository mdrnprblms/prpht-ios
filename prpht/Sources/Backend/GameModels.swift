//
//  GameModels.swift
//  prpht
//
//  The games as the server returns them. It deals, rolls, spins, scores and
//  pays; the app only says what the player chose and draws the answer.
//

import Foundation

/// One of the house games: coin, roulette, multiplier, blackjack or farkle.
struct Round: Decodable, Equatable {
    let round: Int
    let game: String
    let status: String
    let step: Int
    let stake: Int
    let payout: Int?
    let balance: Int

    // coin and roulette
    let call: String?
    let landed: String?
    let pocket: Int?
    // multiplier
    let crashPoint: Double?
    let cashed: Double?
    // blackjack
    let hands: [Hand]?
    let active: Int?
    let dealer: [Int]?
    // farkle
    let dice: [Int]?
    let setAside: Int?
    let points: Int?

    struct Hand: Decodable, Equatable {
        let cards: [Int]
        let stake: Int
        let doubled: Bool?
        let stood: Bool?
        let split: Bool?
        let result: String?
    }

    var settled: Bool { status == "settled" }
}

/// What the three kinds of friend game have in common.
protocol Contest {
    var id: Int { get }
    var game: String { get }
    var status: String { get }
    var stake: Int { get }
    var withName: String { get }
    var challenger: Bool { get }
    var result: String? { get }
    var waitingOnMe: Bool { get }
}

extension Contest {
    var isOpen: Bool { status == "invited" || status == "active" }

    var statusLine: String {
        switch status {
        case "invited": return challenger ? "Challenge sent" : "Has challenged you"
        case "active": return waitingOnMe ? "Your turn" : "Waiting for \(withName)"
        case "settled": return result == "won" ? "You won" : result == "lost" ? "You lost" : "A tie"
        case "declined": return "Declined"
        case "cancelled": return "Called off"
        default: return "Ran out of time"
        }
    }
}

/// Blackjack, farkle and liar's dice against a friend.
struct ServerMatch: Decodable, Identifiable, Equatable, Contest {
    let id: Int
    let game: String
    let status: String
    let stake: Int
    let with: String?
    let withName: String
    let challenger: Bool
    let result: String?
    let started: Bool?
    let step: Int?
    let score: Double?
    let cards: [Int]?
    let dice: [Int]?
    let setAside: Int?
    let theirStarted: Bool?
    let theirDone: Bool?
    let theirScore: Double?
    let theirCards: [Int]?
    let target: Int?
    let total: Int?
    let theirTotal: Int?
    let myTurn: Bool?
    let last: Last?
    let bid: Bid?

    struct Last: Decodable, Equatable {
        // farkle
        let mine: LooseValue?
        let points: Int?
        let dice: [Int]?
        // blackjack
        let result: String?
        let theirs: LooseValue?
        // liar's dice
        let q: Int?
        let f: Int?
        let count: Int?
        let iCalled: Bool?
        let iLost: Bool?
    }

    struct Bid: Decodable, Equatable {
        let q: Int
        let f: Int
        let mine: Bool
    }

    /// A first-to match is taken in turns; a single one, each in their own time.
    var waitingOnMe: Bool {
        if status == "invited" { return !challenger }
        guard status == "active" else { return false }
        if game == "liars" || (game == "farkle" && (target ?? 0) > 0) { return myTurn == true }
        return score == nil
    }
}

/// The same key means different things between games: a yes or no, the dice
/// of a throw, or a whole hand.
enum LooseValue: Decodable, Equatable {
    case flag(Bool)
    case dice([Int])
    case hand(score: Double?, cards: [Int])
    case other

    private struct Hand: Decodable, Equatable {
        let score: Double?
        let cards: [Int]?
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if let b = try? box.decode(Bool.self) { self = .flag(b) }
        else if let d = try? box.decode([Int].self) { self = .dice(d) }
        else if let h = try? box.decode(Hand.self) { self = .hand(score: h.score, cards: h.cards ?? []) }
        else { self = .other }
    }

    var flag: Bool { if case .flag(let b) = self { return b } else { return false } }
    var dice: [Int] { if case .dice(let d) = self { return d } else { return [] } }
    var cards: [Int] { if case .hand(_, let c) = self { return c } else { return [] } }
    var score: Double? { if case .hand(let s, _) = self { return s } else { return nil } }
}

/// Penalty Shootout, Plinko and Darts.
struct Duel: Decodable, Identifiable, Equatable, Contest {
    let id: Int
    let game: String
    let status: String
    let stake: Int
    let withName: String
    let challenger: Bool
    let result: String?
    let step: Int
    let state: State?
    let done: Bool?
    let score: Double?
    let theirDone: Bool?
    let theirScore: Double?
    let theirState: State?
    let solo: Bool?
    let pen: Penalties?

    struct State: Decodable, Equatable {
        let balls: [Ball]?
        let throwsMade: [Dart]?
        let left: Int?

        enum CodingKeys: String, CodingKey {
            case balls, left
            case throwsMade = "throws"
        }
    }

    struct Ball: Decodable, Equatable {
        let x: Double?
        let slot: Int
        let points: Int
        let path: [[Double]]?
    }

    struct Dart: Decodable, Equatable {
        let x: Double
        let y: Double
        let points: Int
        let label: String
        let bust: Bool?
    }

    struct Penalties: Decodable, Equatable {
        /// "shots" or "dives" when it is your go.
        let turn: String?
        let mine: [Kick]
        let faced: [Kick]
        let waitingOn: String?
    }

    struct Kick: Decodable, Equatable {
        let shot: Int?
        let dive: Int?
        var taken: Bool { shot != nil && dive != nil }
        var goal: Bool { taken && shot != dive }
    }

    var waitingOnMe: Bool {
        if status == "invited" { return !challenger }
        guard status == "active" else { return false }
        if game == "penalty" { return pen?.turn != nil }
        return done != true
    }
}

/// Higher or Lower, Dice Duel, Brag, Mines, Closest Call and Reaction Duel.
struct QuickGame: Decodable, Identifiable, Equatable, Contest {
    let id: Int
    let game: String
    let status: String
    let stake: Int
    let with: String?
    let withName: String
    let challenger: Bool
    let result: String?
    let step: Int
    let state: State?
    let score: Double?
    let theirDone: Bool?
    let theirState: State?
    let theirScore: Double?
    let myTurn: Bool?
    let solo: Bool?

    struct State: Decodable, Equatable {
        let cards: [Int]?
        let streak: Int?
        let out: Bool?
        let dice: [Int]?
        let open: [Int]?
        let mines: [Int]?
        let hit: Int?
        let question: String?
        let answer: Int?
        let guess: Int?
        let asked: Double?
        let times: [Int]?
    }

    var waitingOnMe: Bool {
        if status == "invited" { return !challenger }
        return status == "active" && myTurn == true
    }
}

struct QuickList: Decodable {
    let games: [QuickGame]
}

// MARK: - Cards and dice

/// Cards arrive as 0 to 51: thirteen ranks, then the next suit.
enum CardFace {
    static let ranks = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]
    static let suits = ["♠", "♥", "♦", "♣"]
    static let suitNames = ["spades", "hearts", "diamonds", "clubs"]

    static func rank(_ c: Int) -> String { ranks[c % 13] }
    static func suit(_ c: Int) -> String { suits[(c / 13) % 4] }
    static func isRed(_ c: Int) -> Bool { [1, 2].contains((c / 13) % 4) }
    static func label(_ c: Int) -> String { "\(rank(c)) of \(suitNames[(c / 13) % 4])" }

    /// The best a blackjack hand can count without going over.
    static func total(_ cards: [Int]) -> Int {
        var total = 0, aces = 0
        for c in cards {
            let r = c % 13 + 1
            if r == 1 { aces += 1; total += 11 } else { total += min(r, 10) }
        }
        while total > 21 && aces > 0 { total -= 10; aces -= 1 }
        return total
    }
}

enum FarkleScore {
    /// Points for a chosen set of dice, nil when one of them takes no part.
    /// Shown while choosing; the server scores it again and decides.
    static func of(_ dice: [Int]) -> Int? {
        guard !dice.isEmpty, dice.allSatisfy({ (1...6).contains($0) }) else { return nil }
        var counts = [Int](repeating: 0, count: 6)
        for d in dice { counts[d - 1] += 1 }
        if dice.count == 6 {
            let shape = counts.filter { $0 > 0 }.sorted()
            if shape == [1, 1, 1, 1, 1, 1] || shape == [2, 2, 2] { return 1500 }
            if shape == [3, 3] { return 2500 }
        }
        var total = 0
        for face in 1...6 {
            let k = counts[face - 1]
            guard k > 0 else { continue }
            if k >= 3 {
                total += (face == 1 ? 1000 : face * 100) * (1 << (k - 3))
            } else if face == 1 {
                total += 100 * k
            } else if face == 5 {
                total += 50 * k
            } else {
                return nil
            }
        }
        return total
    }
}
