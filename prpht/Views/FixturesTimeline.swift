//
//  FixturesTimeline.swift
//  prpht
//
//  Port of the web "run-in" level-map: a snaking SVG-style pathway climbed
//  bottom-to-top chronologically, glowing fixture orbs with orbiting friend
//  avatars, tap-to-expand cards with copy-bet, watch parties and calendar.
//

import SwiftUI
import EventKit

// MARK: - Model

struct FixtureCluster: Identifiable {
    let id: String            // matchId / fixture id
    let info: Fixture         // full fixture (league, venue-ish, time)
    let match: String
    let bets: [FriendBet]

    var people: [String] {
        var seen: [String] = []
        for b in bets where !seen.contains(b.who) { seen.append(b.who) }
        return seen
    }
}

struct WatchParty {
    let venue: String
    let when: String
    var going: [String]
    let match: String
    let invited: [String]
}

let partyVenues = ["The Crown & Anchor", "Mine – big telly",
                   "The Dog House", "Priya’s place", "The Railway Tavern"]

// MARK: - Clustering

extension FriendBet {
    static func runInClusters() -> [FixtureCluster] {
        var byMatch: [String: [FriendBet]] = [:]
        for b in allFriendBets { byMatch[b.matchId, default: []].append(b) }

        let fixtures = demoFixtures.filter { $0.sport != "For You" && !marketSports.contains($0.sport) }
        var out: [FixtureCluster] = []
        var seenMatches: Set<String> = []

        // Bets first (they define the popular fixtures), then any remaining
        // fixtures that had no bets, deduped on match name + time like the web.
        func push(_ id: String, _ fx: Fixture?, _ bets: [FriendBet]) {
            let matchName = bets.first?.match ?? fx?.match ?? id
            let when = fx?.time ?? ""
            if out.contains(where: { $0.match == matchName && $0.info.time == when }) { return }
            guard let fx else { return }
            out.append(FixtureCluster(id: id, info: fx, match: matchName, bets: bets))
        }

        for b in allFriendBets where !seenMatches.contains(b.matchId) {
            seenMatches.insert(b.matchId)
            push(b.matchId, statelessFixture(b.matchId), byMatch[b.matchId] ?? [])
        }
        for fx in fixtures where !seenMatches.contains(fx.id) {
            seenMatches.insert(fx.id)
            push(fx.id, fx, [])
        }
        // Chronological: soonest kickoff first, which the map draws at the
        // bottom and climbs from.
        return out.sorted { KickoffParser.sortKey(from: $0.info.time)
                              < KickoffParser.sortKey(from: $1.info.time) }
    }
}

private func statelessFixture(_ id: String) -> Fixture? {
    demoFixtures.first { $0.id == id }
}

// MARK: - View

struct FixturesTimelineView: View {
    @ObservedObject var state: AppState
    @State private var expanded: String? = nil
    @State private var watchParties: [String: WatchParty] = [:]
    @Environment(\.colorScheme) private var scheme

    private var clusters: [FixtureCluster] { FriendBet.runInClusters() }

    private let bottomAnchor = "run-in-foot"
    @State private var didAnchor = false

    /// Jump to the foot of the map without animating — the user should find the
    /// page already there rather than watch it travel.
    private func anchorToNextUp(_ proxy: ScrollViewProxy) {
        func jump() { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
        jump()
        // Second pass after layout: the map's width comes from a GeometryReader
        // and the first pass can run against a half-built content size.
        DispatchQueue.main.async(execute: jump)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            jump()
            if state.page == .fixtures { didAnchor = true }
        }
    }

    var body: some View {
        // No header at all: the map is the page, and the nav bar names it. The
        // scroll view sits flush against the top safe area, so the map runs on
        // up under the status bar, which is the look we want here.
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        TimelineMap(clusters: clusters, watchParties: watchParties,
                                    expanded: $expanded)
                        footerHint
                    }
                    .padding(.bottom, 70)
                    // Anchor target. Scrolling to the first cluster's own id
                    // lands it mid-screen; the page should open on the foot of
                    // the map, with the week stacked above it.
                    .overlay(alignment: .bottom) {
                        Color.clear.frame(height: 1).id(bottomAnchor)
                    }
                }
                .onAppear { anchorToNextUp(proxy) }
                // The page is mounted from launch behind the others, so its
                // onAppear can fire before the map has a height. Re-anchor the
                // first time it is actually opened, then leave the scroll alone.
                .onChange(of: state.page) { page in
                    if page == .fixtures && !didAnchor { anchorToNextUp(proxy) }
                }
            }
        }
        .overlay {
            if let id = expanded, let row = cluster(id) {
                ExpandedFixtureCard(
                    cluster: row,
                    party: watchParties[id],
                    state: state,
                    organise: { organiseParty(id) },
                    toggleGoing: { toggleGoing(id) },
                    close: { withAnimation { expanded = nil } }
                )
                .transition(.opacity)
            }
        }
    }

    /// Sits under the foot of the map, which is where the page opens, and
    /// explains the (+) in the nav bar.
    private var footerHint: some View {
        HStack(spacing: 6) {
            Image(systemName: "plus.circle")
                .font(.system(size: 11, weight: .bold))
            Text("Add a custom bet to create a private event")
                .font(zalando(.semibold, 11))
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private func cluster(_ id: String) -> FixtureCluster? {
        clusters.first { $0.id == id }
    }

    // Watch-party actions -------------------------------------------------

    private func organiseParty(_ id: String) {
        guard let row = cluster(id) else { return }
        let venue = partyVenues.randomElement() ?? "The Crown & Anchor"
        watchParties[id] = WatchParty(venue: venue, when: row.info.time,
                                      going: ["You"], match: row.match,
                                      invited: row.people)
        createPartyChat(id, row: row)
        state.showToast("Watch party created · \(row.people.count) invited")
    }

    private func toggleGoing(_ id: String) {
        guard var p = watchParties[id] else { return }
        if let i = p.going.firstIndex(of: "You") {
            p.going.remove(at: i)
            state.showToast("Left the watch party")
        } else {
            p.going.append("You")
            state.showToast("You're going")
        }
        watchParties[id] = p
    }

    private func createPartyChat(_ id: String, row: FixtureCluster) {
        let chatId = "wp-\(id)"
        guard !state.conversations.contains(where: { $0.id == chatId }) else { return }
        let sys = ChatMsg(fromMe: false, kindBet: false, matchId: "", selection: "",
                          match: "", odds: 0, line: "",
                          text: "Watch party at \(watchParties[id]?.venue ?? "") · \(row.info.time)",
                          t: "now")
        let reply = ChatMsg(fromMe: false, kindBet: false, matchId: "", selection: "",
                            match: "", odds: 0, line: "",
                            text: row.people.first.map { "\($0): in" } ?? "in", t: "now")
        let convo = Conversation(id: chatId, who: row.match,
                                 colorHex: row.info.colorHex,
                                 msgs: [sys, reply])
        state.conversations.insert(convo, at: 0)
    }
}
