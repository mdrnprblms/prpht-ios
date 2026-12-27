//
//  Sportsbook.swift
//  prpht
//
//  The traditional board behind the Betslip page: every fixture expanded from
//  its single headline market into the full set of markets a high-street book
//  would show on that game.
//
//  DemoData.swift is generated from index.html and stays untouched, so the
//  extra markets are derived here at runtime. Prices come from the headline
//  market's implied probabilities plus a seeded jitter, never Double.random —
//  the board has to price identically on every redraw or SwiftUI would reshuffle
//  the odds mid-scroll.
//

import Foundation

// MARK: - Model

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

/// Build a derived market, qualifying every selection name with the market.
private func market(_ name: String, _ items: [(label: String, odds: Double, line: String)]) -> Market {
    Market(name: name, picks: items.map {
        MarketPick(label: $0.label,
                   sel: Sel(name: "\($0.label) (\(name))", odds: $0.odds, line: $0.line))
    })
}

/// The fixture's own market keeps its selection names unqualified, so a bet
/// placed here is the same bet id as the one placed from the For You feed.
private func headlineMarket(_ fx: Fixture) -> Market {
    Market(name: fx.market, picks: fx.selections.map { MarketPick(label: $0.name, sel: $0) })
}

struct SportsbookEvent: Identifiable {
    let fixture: Fixture
    let markets: [Market]

    var id: String { fixture.id }
    /// Anything kicking off today reads as in-play on the board.
    var isLive: Bool {
        let t = fixture.time.lowercased()
        return t.contains("today") || t.contains("tonight")
    }
    var extraMarketCount: Int { max(0, markets.count - 1) }
}

// MARK: - Pricing helpers

private func hash64(_ s: String) -> UInt64 {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for b in s.utf8 { h ^= UInt64(b); h = h &* 0x0000_0100_0000_01b3 }
    return h
}

/// Deterministic value in 0..<1 for a fixture/market key.
private func seeded(_ key: String) -> Double {
    Double(hash64(key) >> 11) / Double(UInt64(1) << 53)
}

private func jitter(_ key: String, _ lo: Double, _ hi: Double) -> Double {
    lo + seeded(key) * (hi - lo)
}

/// Snap to the same odds ladder the rest of the app drifts along, so derived
/// prices are indistinguishable from the seeded ones.
func nearestLadderOdds(_ target: Double) -> Double {
    var best = oddsLadder[0]
    for o in oddsLadder where abs(o - target) < abs(best - target) { best = o }
    return best
}

private func prob(_ odds: Double) -> Double { 1 / odds }

/// Turn a true probability into a shown price, with the book's cut on top.
private func price(_ p: Double, margin: Double = 1.06) -> Double {
    nearestLadderOdds(1 / min(0.96, max(0.012, p * margin)))
}

// MARK: - Derived markets

private func footballMarkets(_ fx: Fixture) -> [Market] {
    guard fx.selections.count == 3 else { return [] }
    let h = fx.selections[0].name, a = fx.selections[2].name
    let ph = prob(fx.selections[0].odds)
    let pd = prob(fx.selections[1].odds)
    let pa = prob(fx.selections[2].odds)
    let homeShare = ph / (ph + pa)

    let pBtts = jitter(fx.id + "btts", 0.48, 0.63)
    let pOver = jitter(fx.id + "ou25", 0.46, 0.63)
    // The draw is a far bigger price at the break than it is at full time.
    let pHtDraw = jitter(fx.id + "ht", 0.38, 0.46)

    // label, base weight, lean: 1 home-favouring, 0 away-favouring, 0.5 neutral
    let scores: [(String, Double, Double)] = [
        ("1-0", 0.11, 1), ("2-0", 0.08, 1), ("2-1", 0.09, 1),
        ("1-1", 0.12, 0.5), ("0-0", 0.07, 0.5),
        ("0-1", 0.09, 0), ("1-2", 0.07, 0), ("0-2", 0.05, 0)
    ]

    return [
        market("Double Chance", [
            ("\(h) or Draw", price(ph + pd), "\(h) to win or draw against \(a)"),
            ("\(h) or \(a)", price(ph + pa), "\(h) or \(a) to win — the draw loses"),
            ("Draw or \(a)", price(pd + pa), "\(a) to win or draw against \(h)")
        ]),
        market("Both Teams to Score", [
            ("Yes", price(pBtts), "Both teams to score in \(fx.match)"),
            ("No", price(1 - pBtts), "At least one team to be kept out in \(fx.match)")
        ]),
        market("Total Goals", [
            ("Over 2.5", price(pOver), "Three or more goals in \(fx.match)"),
            ("Under 2.5", price(1 - pOver), "Two goals or fewer in \(fx.match)")
        ]),
        market("Draw No Bet", [
            (h, price(homeShare), "\(h) to beat \(a) — stake back on the draw"),
            (a, price(1 - homeShare), "\(a) to beat \(h) — stake back on the draw")
        ]),
        market("Half-Time Result", [
            (h, price((1 - pHtDraw) * homeShare), "\(h) to lead at half time"),
            ("Draw", price(pHtDraw), "\(fx.match) level at half time"),
            (a, price((1 - pHtDraw) * (1 - homeShare)), "\(a) to lead at half time")
        ]),
        market("Correct Score", scores.map { label, base, lean in
            let skew = lean == 0.5 ? 1 : (lean == 1 ? homeShare * 2 : (1 - homeShare) * 2)
            return (label, price(base * skew, margin: 1.18), "\(fx.match) to finish \(label)")
        })
    ]
}

private func racingMarkets(_ fx: Fixture) -> [Market] {
    guard fx.selections.count >= 3 else { return [] }
    var out: [Market] = []

    // Place terms: a win chance roughly two and a half times over, capped well
    // short of certainty so the favourite still has a price.
    out.append(market("Top 3 Finish", fx.selections.map { sel in
        (sel.name,
         price(min(0.88, prob(sel.odds) * 2.45), margin: 1.04),
         "\(sel.name) to finish in the first three in the \(fx.match)")
    }))

    // Without the favourite: drop the shortest price and renormalise the rest.
    if let fav = fx.selections.min(by: { $0.odds < $1.odds }) {
        let rest = fx.selections.filter { $0.name != fav.name }
        let total = rest.reduce(0.0) { $0 + prob($1.odds) }
        if total > 0, rest.count >= 2 {
            out.append(market("Without \(fav.name)", rest.map { sel in
                (sel.name,
                 price(prob(sel.odds) / total),
                 "\(sel.name) to beat the field bar \(fav.name) in the \(fx.match)")
            }))
        }
    }

    let pNarrow = jitter(fx.id + "dist", 0.30, 0.40)
    let pMid = jitter(fx.id + "dist2", 0.30, 0.38)
    out.append(market("Winning Distance", [
        ("Under 1L", price(pNarrow), "The \(fx.match) to be won by under a length"),
        ("1L – 3L", price(pMid), "The \(fx.match) to be won by one to three lengths"),
        ("Over 3L", price(max(0.08, 1 - pNarrow - pMid)),
         "The \(fx.match) to be won by more than three lengths")
    ]))

    return out
}

private func tennisMarkets(_ fx: Fixture) -> [Market] {
    guard fx.selections.count == 2 else { return [] }
    let a = fx.selections[0].name, b = fx.selections[1].name
    let pa = prob(fx.selections[0].odds)
    let pb = prob(fx.selections[1].odds)
    let share = pa / (pa + pb)
    // A straight-sets win is the likelier half of any match win.
    let straight = jitter(fx.id + "sets", 0.58, 0.66)
    let pGames = jitter(fx.id + "games", 0.47, 0.58)

    return [
        market("Set Betting", [
            ("\(a) 2-0", price(share * straight), "\(a) to beat \(b) in straight sets"),
            ("\(a) 2-1", price(share * (1 - straight)), "\(a) to beat \(b) in three sets"),
            ("\(b) 2-1", price((1 - share) * (1 - straight)), "\(b) to beat \(a) in three sets"),
            ("\(b) 2-0", price((1 - share) * straight), "\(b) to beat \(a) in straight sets")
        ]),
        market("Total Games", [
            ("Over 22.5", price(pGames), "23 or more games in \(fx.match)"),
            ("Under 22.5", price(1 - pGames), "22 games or fewer in \(fx.match)")
        ]),
        // One set is closer to a coin toss than the match is: pull toward 0.5.
        market("First Set Winner", [
            (a, price(0.5 + (share - 0.5) * 0.75), "\(a) to take the first set against \(b)"),
            (b, price(0.5 - (share - 0.5) * 0.75), "\(b) to take the first set against \(a)")
        ])
    ]
}

private func basketballMarkets(_ fx: Fixture) -> [Market] {
    guard fx.selections.count == 2 else { return [] }
    let a = fx.selections[0].name, b = fx.selections[1].name
    let share = prob(fx.selections[0].odds) / (prob(fx.selections[0].odds) + prob(fx.selections[1].odds))

    // Line moves with the mismatch, rounded to the usual half point.
    let spread = fmtLine((abs(share - 0.5) * 44).rounded() + 0.5)
    let favIsHome = share >= 0.5
    let total = fmtLine((210 + (seeded(fx.id + "pts") * 22).rounded()) + 0.5)
    let pOver = jitter(fx.id + "tot", 0.48, 0.54)
    let pCover = jitter(fx.id + "hcp", 0.49, 0.53)

    return [
        market("Handicap", [
            ("\(a) \(favIsHome ? "-" : "+")\(spread)", price(pCover),
             "\(a) to cover a \(favIsHome ? "-" : "+")\(spread) handicap against \(b)"),
            ("\(b) \(favIsHome ? "+" : "-")\(spread)", price(1 - pCover),
             "\(b) to cover a \(favIsHome ? "+" : "-")\(spread) handicap against \(a)")
        ]),
        market("Total Points", [
            ("Over \(total)", price(pOver), "More than \(total) points in \(fx.match)"),
            ("Under \(total)", price(1 - pOver), "Fewer than \(total) points in \(fx.match)")
        ]),
        market("Race to 20 Points", [
            (a, price(0.5 + (share - 0.5) * 0.8), "\(a) to reach 20 points first against \(b)"),
            (b, price(0.5 - (share - 0.5) * 0.8), "\(b) to reach 20 points first against \(a)")
        ])
    ]
}

private func cricketMarkets(_ fx: Fixture) -> [Market] {
    // Test matches carry a draw in the headline market; the two teams are the
    // first and last selections either way.
    guard let first = fx.selections.first, let last = fx.selections.last,
          first.name != last.name else { return [] }
    let a = first.name, b = last.name
    let share = prob(first.odds) / (prob(first.odds) + prob(last.odds))
    let sixes = fmtLine((8 + (seeded(fx.id + "six") * 10).rounded()) + 0.5)
    let pSixes = jitter(fx.id + "sixo", 0.47, 0.55)

    return [
        market("Toss Winner", [
            (a, price(0.5), "\(a) to win the toss against \(b)"),
            (b, price(0.5), "\(b) to win the toss against \(a)")
        ]),
        market("Total Match Sixes", [
            ("Over \(sixes)", price(pSixes), "More than \(sixes) sixes in \(fx.match)"),
            ("Under \(sixes)", price(1 - pSixes), "Fewer than \(sixes) sixes in \(fx.match)")
        ]),
        market("Highest Opening Partnership", [
            (a, price(0.5 + (share - 0.5) * 0.7), "\(a) to post the higher opening stand against \(b)"),
            (b, price(0.5 - (share - 0.5) * 0.7), "\(b) to post the higher opening stand against \(a)")
        ])
    ]
}

/// Drop a trailing .0 but keep the .5 that betting lines are quoted on.
private func fmtLine(_ v: Double) -> String {
    v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
}

private func derivedMarkets(_ fx: Fixture) -> [Market] {
    switch fx.sport {
    case "Football":   return footballMarkets(fx)
    case "Racing":     return racingMarkets(fx)
    case "Tennis":     return tennisMarkets(fx)
    case "Basketball": return basketballMarkets(fx)
    case "Cricket":    return cricketMarkets(fx)
    // Love Island runs as a novelty book: one market per special, as it would
    // be priced in real life.
    default:           return []
    }
}

// MARK: - Board assembly

/// Sports that get a board. The prediction-market strands have no fixture to
/// group under and live in the For You feed instead.
let sportsbookSports = sportsList.filter { $0 != "For You" && !marketSports.contains($0) }

func sportsbookEvents(from feed: [Fixture]) -> [SportsbookEvent] {
    // The For You strand prices bet builders and long shots on some of the same
    // games. Fold them in as their own market rather than hiding them here.
    var specials: [String: [Fixture]] = [:]
    for fx in feed where fx.sport == "For You" {
        specials[fx.match, default: []].append(fx)
    }

    return feed
        .filter { $0.sport != "For You" && !marketSports.contains($0.sport) }
        // `feed` is shuffled per session; the board reads as a fixture list, so
        // put it back in the order the data declares.
        .sorted { canonicalOrder($0.id) < canonicalOrder($1.id) }
        .map { fx in
            var markets = [headlineMarket(fx)]
            markets += derivedMarkets(fx)
            for special in specials[fx.match] ?? [] {
                markets.append(Market(name: special.market,
                                      picks: special.selections.map {
                                          MarketPick(label: $0.name, sel: $0)
                                      }))
            }
            return SportsbookEvent(fixture: fx, markets: markets)
        }
}

/// Position of a fixture in the generated data, for stable board ordering.
private let canonicalIndex: [String: Int] = {
    var out: [String: Int] = [:]
    for (i, fx) in demoFixtures.enumerated() { out[fx.id] = i }
    return out
}()

private func canonicalOrder(_ id: String) -> Int { canonicalIndex[id] ?? .max }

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

/// Sport -> league -> events, in sportsList order with leagues in the order
/// they first appear.
func sportsbookGroups(from feed: [Fixture], sport filter: String?) -> [SportGroup] {
    let events = sportsbookEvents(from: feed)
    return sportsbookSports
        .filter { filter == nil || filter == $0 }
        .compactMap { sport in
            let inSport = events.filter { $0.fixture.sport == sport }
            guard !inSport.isEmpty else { return nil }

            var order: [String] = []
            var byLeague: [String: [SportsbookEvent]] = [:]
            for e in inSport {
                if byLeague[e.fixture.league] == nil { order.append(e.fixture.league) }
                byLeague[e.fixture.league, default: []].append(e)
            }
            return SportGroup(sport: sport,
                              leagues: order.map { LeagueGroup(league: $0, events: byLeague[$0] ?? []) })
        }
}
