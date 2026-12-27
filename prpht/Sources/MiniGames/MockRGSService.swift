//
//  MockRGSService.swift
//  prpht
//
//  Headless mock of a certified Remote Game Server.
//
//  The point of this file is the seam, not the maths: no view or view model
//  ever decides an outcome. They post a wager and await a payload, exactly as
//  they would against a real RGS over the wire. Swapping in a live client means
//  writing another `RGSService` conformer and changing one initialiser.
//
//  Outcomes are derived from a commit-reveal seed pair the way real provably-
//  fair games do it: the server commits to a hashed seed before the round, and
//  reveals the seed with the result so the roll can be recomputed. That also
//  makes the service deterministic — pin the seed and you pin every outcome,
//  which is what the previews and any future tests rely on.
//

import Foundation
import CryptoKit

// MARK: - Wire types

enum CoinFace: String, CaseIterable, Identifiable, Sendable {
    case heads, tails

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var other: CoinFace { self == .heads ? .tails : .heads }
}

/// Published to the client *before* the round resolves.
struct RGSCommitment: Sendable, Equatable {
    let roundID: String
    let serverSeedHash: String
    let clientSeed: String
    let nonce: Int

    /// Short form for the round-info strip under each game.
    var shortRoundID: String { String(roundID.suffix(8)).uppercased() }
    var shortHash: String { String(serverSeedHash.prefix(10)) }
}

/// Returned with the result, so the client can verify the commitment.
struct RGSReveal: Sendable, Equatable {
    let serverSeed: String
    /// Uniform in [0, 1). The single random input every game reads.
    let roll: Double
}

struct CoinFlipPayload: Sendable, Equatable {
    let commitment: RGSCommitment
    let reveal: RGSReveal
    let call: CoinFace
    let landed: CoinFace
    let stake: Double
    let multiplier: Double

    var won: Bool { landed == call }
    var payout: Double { won ? (stake * multiplier * 100).rounded() / 100 : 0 }
    /// Signed change to the wallet across the whole round, stake included.
    var net: Double { payout - stake }
}

struct CrashPayload: Sendable, Equatable {
    let commitment: RGSCommitment
    let reveal: RGSReveal
    let stake: Double
    /// Multiplier at which this round busts, 1.00…10.00.
    let crashPoint: Double
}

// MARK: Roulette

/// The bets the demo wheel takes: the two colours, the green straight-up, and
/// the three spreads across the table. No straight-ups on the numbers — that
/// needs a full felt, and the feed card has room for a wheel or a grid but not
/// both.
///
/// The payouts are the real European ones, so the single zero is the entire
/// house edge and every bet here returns the same 97.3% a real single-zero
/// wheel pays.
///
/// The spreads are the true thirds — 1-12, 13-24, 25-36 — rather than
/// 0-11/12-23/24-36. Splitting that way leaves twelve, twelve and *thirteen*
/// pockets, and paying 3x on a thirteen-pocket bet returns 105%: a 5% edge to
/// the player on one third of the table. The zero losing to all three spreads
/// is what pays for the house edge here, exactly as it does on the colours.
enum RouletteBet: String, CaseIterable, Identifiable, Sendable {
    case red, black, zero
    case low, middle, high

    var id: String { rawValue }

    var label: String {
        switch self {
        case .red:    return "Red"
        case .black:  return "Black"
        case .zero:   return "Zero"
        case .low:    return "1-12"
        case .middle: return "13-24"
        case .high:   return "25-36"
        }
    }

    /// True for the three spreads, which share a look in the picker.
    var isSpread: Bool {
        switch self {
        case .low, .middle, .high: return true
        default:                   return false
        }
    }

    /// Pockets this bet covers, for the accessibility label.
    var coverage: Int {
        switch self {
        case .red, .black:         return 18
        case .zero:                return 1
        case .low, .middle, .high: return 12
        }
    }

    /// Total return per unit staked, stake included.
    var multiplier: Double {
        switch self {
        // Even money on eighteen of thirty-seven pockets.
        case .red, .black:         return 2.0
        // A straight-up on the green: 35 to 1.
        case .zero:                return 36.0
        // Two to one on twelve of thirty-seven.
        case .low, .middle, .high: return 3.0
        }
    }

    func wins(on pocket: Int) -> Bool {
        switch self {
        case .red:    return RouletteWheel.colour(of: pocket) == .red
        case .black:  return RouletteWheel.colour(of: pocket) == .black
        case .zero:   return pocket == 0
        // The zero is in no spread, which is where the edge comes from.
        case .low:    return (1...12).contains(pocket)
        case .middle: return (13...24).contains(pocket)
        case .high:   return (25...36).contains(pocket)
        }
    }
}

enum RouletteColour: Sendable { case red, black, green }

enum RouletteWheel {
    /// Pocket order on a single-zero wheel, clockwise from the green. The
    /// sequence matters: the ball has to land in the arc that actually carries
    /// the winning number, not at `number × (360/37)`.
    static let pockets: [Int] = [0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27,
                                 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1,
                                 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26]

    private static let reds: Set<Int> = [1, 3, 5, 7, 9, 12, 14, 16, 18,
                                         19, 21, 23, 25, 27, 30, 32, 34, 36]

    static func colour(of pocket: Int) -> RouletteColour {
        if pocket == 0 { return .green }
        return reds.contains(pocket) ? .red : .black
    }

    /// Index of a pocket in the wheel order, for the landing angle.
    static func index(of pocket: Int) -> Int {
        pockets.firstIndex(of: pocket) ?? 0
    }
}

struct RoulettePayload: Sendable, Equatable {
    let commitment: RGSCommitment
    let reveal: RGSReveal
    let bet: RouletteBet
    /// Winning pocket, 0…36.
    let pocket: Int
    let stake: Double

    var colour: RouletteColour { RouletteWheel.colour(of: pocket) }
    var won: Bool { bet.wins(on: pocket) }
    var payout: Double { won ? (stake * bet.multiplier * 100).rounded() / 100 : 0 }
    var net: Double { payout - stake }
}

// MARK: Blackjack

struct Card: Sendable, Equatable, Hashable {
    enum Suit: String, Sendable, CaseIterable {
        case spades, hearts, diamonds, clubs

        /// SF Symbols ships the four pips, so the card faces need no artwork.
        var symbol: String { "suit.\(rawValue.dropLast()).fill" }
        var isRed: Bool { self == .hearts || self == .diamonds }
    }

    /// 1 = ace, 11/12/13 = jack/queen/king.
    let rank: Int
    let suit: Suit

    var label: String {
        switch rank {
        case 1:  return "A"
        case 11: return "J"
        case 12: return "Q"
        case 13: return "K"
        default: return String(rank)
        }
    }

    /// Face cards are ten; the ace is counted high here and demoted by `Hand`.
    var highValue: Int { rank == 1 ? 11 : min(rank, 10) }

    static let deck: [Card] = Suit.allCases.flatMap { suit in
        (1...13).map { Card(rank: $0, suit: suit) }
    }
}

/// Hand arithmetic, kept out of the view model so the dealer and the player
/// are scored by exactly the same code.
enum Hand {
    /// Best total that is not bust, plus whether an ace is still counted high.
    ///
    /// `forcedLow` holds the positions of aces the player has chosen to count
    /// as one. Everything else is automatic: any remaining high ace is still
    /// demoted rather than allowed to bust the hand, which is what makes the
    /// default (an empty set) the ordinary blackjack reading.
    static func score(_ cards: [Card], forcedLow: Set<Int> = []) -> (total: Int, soft: Bool) {
        var total = 0
        var high = 0
        for (i, card) in cards.enumerated() {
            guard card.rank == 1 else { total += card.highValue; continue }
            if forcedLow.contains(i) {
                total += 1
            } else {
                total += 11
                high += 1
            }
        }
        while total > 21 && high > 0 {
            total -= 10
            high -= 1
        }
        return (total, high > 0)
    }

    static func isBust(_ cards: [Card], forcedLow: Set<Int> = []) -> Bool {
        score(cards, forcedLow: forcedLow).total > 21
    }

    /// What each ace ends up counting as, keyed by its position — which is not
    /// the same question as whether the hand is soft. Two aces make a soft
    /// twelve, and printing "11" on both of them would claim twenty-two.
    /// Demotes in the same order `score` does, so the badges always add up to
    /// the total on the chip.
    static func aceValues(_ cards: [Card], forcedLow: Set<Int> = []) -> [Int: Int] {
        var values: [Int: Int] = [:]
        var total = 0
        var high: [Int] = []
        for (i, card) in cards.enumerated() {
            guard card.rank == 1 else { total += card.highValue; continue }
            if forcedLow.contains(i) {
                values[i] = 1
                total += 1
            } else {
                values[i] = 11
                total += 11
                high.append(i)
            }
        }
        while total > 21, let i = high.popLast() {
            values[i] = 1
            total -= 10
        }
        return values
    }

    /// Twenty-one on the first two cards — pays more, and ends the hand at once.
    static func isNatural(_ cards: [Card]) -> Bool {
        cards.count == 2 && score(cards).total == 21
    }
}

struct BlackjackPayload: Sendable, Equatable {
    let commitment: RGSCommitment
    let reveal: RGSReveal
    let stake: Double
    /// The whole shuffled deck, dealt from the top. Handing over the shoe
    /// rather than one card at a time is what keeps the round verifiable: the
    /// client's hit/stand decisions cannot change what the next card is, and
    /// the same reveal reproduces the same shoe.
    let shoe: [Card]
}

// MARK: Farkle

struct FarklePayload: Sendable, Equatable {
    let commitment: RGSCommitment
    let reveal: RGSReveal
    let stake: Double
    /// Pre-rolled faces, consumed in order as dice are thrown. Handed over up
    /// front for the same reason as the blackjack shoe: deciding to roll again
    /// cannot change what the next die is going to show, and the revealed seed
    /// reproduces the whole turn.
    let stream: [Int]
}

// MARK: - Service

protocol RGSService: Sendable {
    func flip(call: CoinFace, stake: Double) async -> CoinFlipPayload
    func openCrashRound(stake: Double) async -> CrashPayload
    func spinRoulette(bet: RouletteBet, stake: Double) async -> RoulettePayload
    func openBlackjackRound(stake: Double) async -> BlackjackPayload
    func openFarkleRound(stake: Double) async -> FarklePayload
}

actor MockRGSService: RGSService {

    /// Artificial network latency, in seconds.
    private let latency: ClosedRange<Double>
    /// Injectable so previews and tests can pin outcomes.
    private let serverSeedProvider: @Sendable () -> String
    private let clientSeed: String
    private var nonce: Int = 0

    init(latency: ClosedRange<Double> = 0.150...0.300,
         clientSeed: String = "prpht-demo",
         serverSeedProvider: @escaping @Sendable () -> String = { MockRGSService.randomSeed() }) {
        self.latency = latency
        self.clientSeed = clientSeed
        self.serverSeedProvider = serverSeedProvider
    }

    /// Zero-latency service pinned to one seed. Every round it serves is the
    /// same round, which is what makes the state previews reproducible.
    static func pinned(seed: String) -> MockRGSService {
        MockRGSService(latency: 0...0, serverSeedProvider: { seed })
    }

    // MARK: Games

    func flip(call: CoinFace, stake: Double) async -> CoinFlipPayload {
        let round = await settle()
        // Below the halfway line is heads. A 1.96x return on an even-money
        // proposition is where the margin lives, not in a biased coin.
        let landed: CoinFace = round.reveal.roll < 0.5 ? .heads : .tails
        return CoinFlipPayload(commitment: round.commitment,
                               reveal: round.reveal,
                               call: call,
                               landed: landed,
                               stake: stake,
                               multiplier: MG.coinFlipMultiplier)
    }

    func openCrashRound(stake: Double) async -> CrashPayload {
        let round = await settle()
        return CrashPayload(commitment: round.commitment,
                            reveal: round.reveal,
                            stake: stake,
                            crashPoint: MockRGSService.crashPoint(from: round.reveal.roll))
    }

    func spinRoulette(bet: RouletteBet, stake: Double) async -> RoulettePayload {
        let round = await settle()
        // Thirty-seven equal arcs of the unit interval, one per pocket.
        let pocket = min(36, Int(round.reveal.roll * 37))
        return RoulettePayload(commitment: round.commitment,
                               reveal: round.reveal,
                               bet: bet,
                               pocket: pocket,
                               stake: stake)
    }

    func openBlackjackRound(stake: Double) async -> BlackjackPayload {
        let round = await settle()
        var rng = SeededRNG(seed: "\(round.reveal.serverSeed):\(clientSeed):\(nonce)")
        return BlackjackPayload(commitment: round.commitment,
                                reveal: round.reveal,
                                stake: stake,
                                shoe: Card.deck.shuffled(using: &rng))
    }

    func openFarkleRound(stake: Double) async -> FarklePayload {
        let round = await settle()
        var rng = SeededRNG(seed: "\(round.reveal.serverSeed):\(clientSeed):\(nonce):farkle")
        // Long enough that no turn can reach the end: each throw takes at most
        // six, and a turn that survived forty throws would have banked out.
        let stream = (0..<240).map { _ in Int.random(in: 1...6, using: &rng) }
        return FarklePayload(commitment: round.commitment,
                             reveal: round.reveal,
                             stake: stake,
                             stream: stream)
    }

    // MARK: Round plumbing

    private func settle() async -> (commitment: RGSCommitment, reveal: RGSReveal) {
        let serverSeed = serverSeedProvider()
        nonce += 1
        let commitment = RGSCommitment(roundID: UUID().uuidString.replacingOccurrences(of: "-", with: ""),
                                       serverSeedHash: MockRGSService.sha256(serverSeed),
                                       clientSeed: clientSeed,
                                       nonce: nonce)
        let reveal = RGSReveal(serverSeed: serverSeed,
                               roll: MockRGSService.roll(serverSeed: serverSeed,
                                                         clientSeed: clientSeed,
                                                         nonce: nonce))
        await sleepForLatency()
        return (commitment, reveal)
    }

    private func sleepForLatency() async {
        let seconds = latency.lowerBound == latency.upperBound
            ? latency.lowerBound
            : Double.random(in: latency)
        guard seconds > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    // MARK: Maths

    static func randomSeed() -> String {
        (0..<32).map { _ in String(format: "%02x", Int.random(in: 0..<256)) }.joined()
    }

    static func sha256(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The verifiable roll: HMAC-style digest of the seed triple, folded into
    /// the unit interval off the top 53 bits.
    static func roll(serverSeed: String, clientSeed: String, nonce: Int) -> Double {
        let digest = SHA256.hash(data: Data("\(serverSeed):\(clientSeed):\(nonce)".utf8))
        var bits: UInt64 = 0
        for byte in digest.prefix(8) { bits = (bits << 8) | UInt64(byte) }
        return Double(bits >> 11) * 0x1p-53
    }

    /// Standard crash curve: a 1/(1-u) tail trimmed by the house edge, then
    /// clamped to the 1.00…10.00 band the demo advertises.
    static func crashPoint(from roll: Double, houseEdge: Double = 0.04) -> Double {
        let raw = (1 - houseEdge) / max(1 - roll, .leastNormalMagnitude)
        return min(10.00, max(1.00, (raw * 100).rounded(.down) / 100))
    }
}


/// Deterministic random stream for anything that needs more than one number
/// out of a round — the blackjack shuffle, in practice.
///
/// A shuffle cannot come from `SystemRandomNumberGenerator`: the whole point of
/// the commit-reveal is that a player holding the revealed seed can rebuild the
/// shoe and check it was not stacked. This is the usual construction — SHA-256
/// in counter mode over the seed — which gives a reproducible stream from the
/// same three inputs the single-roll games use.
struct SeededRNG: RandomNumberGenerator {
    private let seed: String
    private var counter: UInt64 = 0
    /// Words left over from the last digest, consumed from the back so taking
    /// one is O(1).
    private var spare: [UInt64] = []

    init(seed: String) { self.seed = seed }

    mutating func next() -> UInt64 {
        if spare.isEmpty {
            let digest = SHA256.hash(data: Data("\(seed):\(counter)".utf8))
            counter += 1
            var words: [UInt64] = []
            var word: UInt64 = 0
            for (i, byte) in digest.enumerated() {
                word = (word << 8) | UInt64(byte)
                if i % 8 == 7 { words.append(word); word = 0 }
            }
            spare = words
        }
        return spare.removeLast()
    }
}
