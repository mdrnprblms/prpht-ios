//
//  Sportsbook.swift
//  prpht
//
//  The board behind the Bet slip page: the fixtures open for betting, grouped
//  sport -> competition -> match.
//

import Foundation

// MARK: - Model

struct Sel {
    let name: String
    let odds: Double
    let line: String
}

struct Fixture {
    let id: String
    let sport: String
    let colorHex: String
    let league: String
    let time: String
    let match: String
    let market: String
    let selections: [Sel]
    let target: Int
}

/// A friend's open bet on a fixture.
struct FriendBet {
    let who: String
    let matchId: String
    let selection: String
    let match: String
    let odds: Double
}

/// One tappable price. `label` is what the button shows — short, so a
/// three-across row still fits. `sel` is what lands on the slip: derived
/// markets qualify the name with their market, both so the slip reads
/// unambiguously ("Bayern Munich (Draw No Bet)") and so two markets on the same
/// match cannot collide on a bet id, which is "\(fixtureId):\(sel.name)".
struct MarketPick: Identifiable {
    let label: String
    let sel: Sel
    var id: String { sel.name }
}

struct Market: Identifiable {
    let name: String
    let picks: [MarketPick]

    var id: String { name }
    /// Two- and three-way markets fit one row; anything longer wraps to a grid.
    var isRow: Bool { picks.count <= 3 }
}

struct SportsbookEvent: Identifiable {
    let fixture: Fixture
    let markets: [Market]

    var id: String { fixture.id }
    var extraMarketCount: Int { max(0, markets.count - 1) }
}

// MARK: - Fixtures from the server

private let sportColours = ["Football": "#61AD34", "Racing": "#A6BE47", "Tennis": "#C8563B",
                            "Cricket": "#55828B", "Basketball": "#B84A5A", "Love Island": "#D946EF"]

/// nil when nothing is priced yet. `time` holds the server's timestamp, which
/// KickoffParser reads.
func liveFixture(_ row: EventRow) -> Fixture? {
    guard !row.prices.isEmpty else { return nil }
    let outright = !(row.title ?? "").isEmpty
    let match = outright ? row.title! : "\(row.home ?? "") v \(row.away ?? "")"
    let order = { (name: String) -> Int in
        name == row.home ? 0 : name == "Draw" ? 1 : name == row.away ? 2 : 3
    }
    let prices = row.prices.sorted {
        (order($0.selection), $0.price) < (order($1.selection), $1.price)
    }
    let selections = prices.map { p in
        Sel(name: p.selection, odds: p.price,
            line: outright ? "\(match): \(p.selection)"
                : p.selection == "Draw" ? "It ends in a draw" : "\(p.selection) to win")
    }
    let favourite = selections.indices.min { selections[$0].odds < selections[$1].odds } ?? 0
    return Fixture(id: row.id, sport: row.sports.sport,
                   colorHex: sportColours[row.sports.sport] ?? "#A6BE47",
                   league: row.sports.title, time: row.commenceTime, match: match,
                   market: outright ? "Winner" : "Match result",
                   selections: selections, target: favourite)
}

// MARK: - Board assembly

struct LeagueGroup: Identifiable {
    let league: String
    let events: [SportsbookEvent]
    var id: String { league }
}

struct SportGroup: Identifiable {
    let sport: String
    let leagues: [LeagueGroup]
    var id: String { sport }
    var eventCount: Int { leagues.reduce(0) { $0 + $1.events.count } }
}

/// Sport -> league -> events, in the order of the first kickoff.
func sportsbookGroups(from feed: [Fixture]) -> [SportGroup] {
    var sports: [String] = []
    for f in feed where !sports.contains(f.sport) { sports.append(f.sport) }
    return sports.map { sport in
        var leagues: [String] = []
        var byLeague: [String: [SportsbookEvent]] = [:]
        for f in feed where f.sport == sport {
            if byLeague[f.league] == nil { leagues.append(f.league) }
            let market = Market(name: f.market,
                                picks: f.selections.map { MarketPick(label: $0.name, sel: $0) })
            byLeague[f.league, default: []].append(SportsbookEvent(fixture: f, markets: [market]))
        }
        return SportGroup(sport: sport,
                          leagues: leagues.map { LeagueGroup(league: $0, events: byLeague[$0] ?? []) })
    }
}
