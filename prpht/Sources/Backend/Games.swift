//
//  Games.swift
//  prpht
//
//  Which games there are, what is waiting on you, and the calls that start,
//  answer and play them.
//

import Foundation

enum GameKind: String, CaseIterable, Identifiable {
    case coin, multiplier, roulette, blackjack, farkle
    case penalty, plinko, darts
    case hilo, dice, brag, mines, closest, react
    case liars

    var id: String { rawValue }

    enum Family { case house, duel, quick, match }

    var family: Family {
        switch self {
        case .coin, .multiplier, .roulette, .blackjack, .farkle: return .house
        case .penalty, .plinko, .darts: return .duel
        case .hilo, .dice, .brag, .mines, .closest, .react: return .quick
        case .liars: return .match
        }
    }

    var title: String {
        switch self {
        case .coin: return "Coin Flip"
        case .multiplier: return "Multiplier"
        case .roulette: return "Roulette"
        case .blackjack: return "Blackjack"
        case .farkle: return "Farkle"
        case .penalty: return "Penalty Shootout"
        case .plinko: return "Plinko"
        case .darts: return "Darts 101"
        case .hilo: return "Higher or Lower"
        case .dice: return "Dice Duel"
        case .brag: return "Three-Card Brag"
        case .mines: return "Mines"
        case .closest: return "Closest Call"
        case .react: return "Reaction Duel"
        case .liars: return "Liar's Dice"
        }
    }

    var line: String {
        switch self {
        case .coin: return "Heads or tails"
        case .multiplier: return "Cash out before it breaks"
        case .roulette: return "The full table"
        case .blackjack: return "Beat the dealer"
        case .farkle: return "Six dice, push your luck"
        case .penalty: return "Five kicks each"
        case .plinko: return "Three balls each"
        case .darts: return "Race down from 101"
        case .hilo: return "Longest streak wins"
        case .dice: return "Three dice, one re-roll"
        case .brag: return "Stick or swap once"
        case .mines: return "Stop before you hit one"
        case .closest: return "Guess the number"
        case .react: return "Best of your reflexes"
        case .liars: return "Bluff a friend"
        }
    }

    var rules: String {
        switch self {
        case .coin: return "Call it. £1 a flip, £1.96 back if you are right."
        case .multiplier: return "Watch it climb. Cash out before it breaks, up to £10."
        case .roulette: return "10p a tap, up to £1 a spin, on one spot or split. A number pays 36×, a dozen or column 3×, the rest 2×, your chip included."
        case .blackjack: return "Beat the dealer without going over 21. £2.50 for a natural."
        case .farkle: return "Keep the dice that score and throw the rest, or bank what you have. A throw with nothing loses the turn."
        case .penalty: return "Take turns: five shots each, with the other player in goal. A kick goes in if the keeper goes the other way."
        case .plinko: return "Choose where to let go. The ball bounces its own way down. Three balls each, highest total wins."
        case .darts: return "Stop the sight across, then down, to throw. Get from 101 to exactly nought in the fewest darts."
        case .hilo: return "Call whether the next card is higher or lower. Aces are high and the same rank counts as right. You both get the same deck."
        case .dice: return "Roll three dice, then keep them or re-roll any you like, once. Highest total wins, and three of a kind beats any total."
        case .brag: return "Three cards each from one deck. Stick, or swap any of them once. Prial beats running flush, then run, flush, pair and high card."
        case .mines: return "Five mines are hidden in 25 tiles, in the same places for both of you. Stop to keep your count. Hit a mine and you score nothing."
        case .closest: return "One question with a number for an answer, the same for both of you. 30 seconds. Nearest wins."
        case .react: return "Tap the moment the panel turns green. Five goes; the fastest average wins. Tapping early counts as a full second."
        case .liars: return "Bid on the hidden dice, or call the bluff. Ones are wild."
        }
    }

    var symbol: String {
        switch self {
        case .coin: return "sterlingsign.circle"
        case .multiplier: return "chart.line.uptrend.xyaxis"
        case .roulette: return "circle.hexagongrid"
        case .blackjack: return "suit.spade"
        case .farkle: return "die.face.5"
        case .penalty: return "soccerball"
        case .plinko: return "circle.grid.3x3"
        case .darts: return "target"
        case .hilo: return "arrow.up.arrow.down"
        case .dice: return "die.face.3"
        case .brag: return "suit.heart"
        case .mines: return "burst"
        case .closest: return "number"
        case .react: return "bolt"
        case .liars: return "dice"
        }
    }

    /// Games where no way of playing beats the house can be played alone.
    var solo: Bool {
        switch self {
        case .coin, .multiplier, .roulette, .blackjack, .farkle,
             .penalty, .plinko, .hilo, .dice, .mines: return true
        case .darts, .brag, .closest, .react, .liars: return false
        }
    }

    var friends: Bool {
        switch self {
        case .coin, .multiplier, .roulette: return false
        default: return true
        }
    }
}

/// The game on screen over the app.
enum GameRoute: Identifiable, Equatable {
    /// Its own screen: playing alone, or the list to challenge from.
    case game(GameKind)
    /// Choose a game to play with this friend.
    case pick(friend: String)
    case duel(Int)
    case quick(Int)
    case match(Int)

    var id: String {
        switch self {
        case .game(let k): return "game-\(k.rawValue)"
        case .pick(let f): return "pick-\(f)"
        case .duel(let i): return "duel-\(i)"
        case .quick(let i): return "quick-\(i)"
        case .match(let i): return "match-\(i)"
        }
    }
}

struct ContestItem: Identifiable {
    let id: String
    let contest: any Contest
}

@MainActor
extension AppState {

    func loadGames() async throws {
        let q = try await api.rpc("quick_list", as: QuickList.self)
        if q.games != quickGames { quickGames = q.games }
        let d = try await api.rpc("duel_list", as: [Duel].self)
        if d != duels { duels = d }
    }

    /// How many games of one kind are waiting on you.
    func due(_ kind: GameKind) -> Int {
        contests.filter { $0.game == kind.rawValue && $0.waitingOnMe }.count
    }

    var contests: [any Contest] {
        var all: [any Contest] = []
        for m in inbox.matches ?? [] { all.append(m) }
        for d in duels { all.append(d) }
        for q in quickGames { all.append(q) }
        return all
    }

    /// Ready to list: the three kinds of game number theirs separately.
    func items(_ contests: [any Contest]) -> [ContestItem] {
        contests.map { ContestItem(id: route(to: $0).id, contest: $0) }
    }

    func route(to contest: any Contest) -> GameRoute {
        if contest is Duel { return .duel(contest.id) }
        if contest is QuickGame { return .quick(contest.id) }
        return .match(contest.id)
    }

    func put(_ v: QuickGame) {
        if let i = quickGames.firstIndex(where: { $0.id == v.id }) { quickGames[i] = v }
        else { quickGames.insert(v, at: 0) }
    }

    func put(_ v: Duel) {
        if let i = duels.firstIndex(where: { $0.id == v.id }) { duels[i] = v }
        else { duels.insert(v, at: 0) }
    }

    func put(_ v: ServerMatch) {
        var all = inbox.matches ?? []
        if let i = all.firstIndex(where: { $0.id == v.id }) { all[i] = v } else { all.insert(v, at: 0) }
        inbox.matches = all
    }

    /// Sends a challenge and returns where to watch it.
    func challenge(_ friend: String, to kind: GameKind, stake: Int, target: Int = 0) async throws -> GameRoute {
        let key = UUID().uuidString
        let route: GameRoute
        switch kind.family {
        case .quick:
            let id = try await api.ask("quick_challenge", ["p_user": friend, "p_game": kind.rawValue,
                                                           "p_stake": stake, "p_key": key], as: Int.self)
            route = .quick(id)
            try await loadGames()
        case .duel:
            let id = try await api.ask("duel_challenge", ["p_user": friend, "p_game": kind.rawValue,
                                                          "p_key": key], as: Int.self)
            route = .duel(id)
            try await loadGames()
        default:
            let id: Int
            if kind == .liars {
                id = try await api.ask("liar_challenge", ["p_user": friend, "p_key": key,
                                                          "p_target": target, "p_stake": stake], as: Int.self)
            } else {
                id = try await api.ask("challenge", ["p_user": friend, "p_game": kind.rawValue, "p_key": key,
                                                     "p_target": target, "p_stake": stake], as: Int.self)
            }
            route = .match(id)
            try await loadInbox()
        }
        return route
    }

    /// Starts a paid game against the computer: penalty, plinko or a quick one.
    func startSolo(_ kind: GameKind, stake: Int) async throws -> GameRoute {
        let id = try await api.ask("solo_start", ["p_game": kind.rawValue, "p_stake": stake,
                                                  "p_key": UUID().uuidString], as: Int.self)
        try await loadGames()
        try? await refreshAccount()
        return kind.family == .duel ? .duel(id) : .quick(id)
    }

    /// Accept, decline or call off.
    func answer(_ contest: any Contest, accept: Bool?) async throws {
        let prefix = contest is Duel ? "duel" : contest is QuickGame ? "quick" : "match"
        if let accept {
            try await api.raw(prefix + "_respond", ["p_id": contest.id, "p_accept": accept])
        } else {
            try await api.raw(prefix + "_cancel", ["p_id": contest.id])
        }
        if contest is ServerMatch { try await loadInbox() } else { try await loadGames() }
        try? await refreshAccount()
    }
}
