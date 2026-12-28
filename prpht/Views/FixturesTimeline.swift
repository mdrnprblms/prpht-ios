//
//  FixturesTimeline.swift
//  prpht
//
//  Port of the web "run-in" level-map: a snaking SVG-style pathway climbed
//  bottom-to-top chronologically, glowing fixture orbs with orbiting friend
//  avatars, tap-to-expand cards with copy-bet, watch parties and calendar.
//

import SwiftUI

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

// MARK: - Clustering

/// The next fixtures to kick off and any a friend has bet on, soonest first,
/// which the map draws at the bottom and climbs from. Your own events sit among them.
@MainActor
func runInClusters(_ state: AppState) -> [FixtureCluster] {
    let now = Date()
    var out: [FixtureCluster] = []
    for (i, fixture) in state.feed.prefix(300).enumerated() {
        let bets = state.friendBets.filter { $0.event == fixture.id }.map {
            FriendBet(who: $0.name, matchId: fixture.id, selection: $0.selection,
                      match: fixture.match, odds: $0.price)
        }
        let party = state.parties.contains { $0.event == fixture.id }
        if i < 12 || !bets.isEmpty || party {
            out.append(FixtureCluster(id: fixture.id, info: fixture, match: fixture.match, bets: bets))
        }
    }
    for party in state.parties where !out.contains(where: { $0.id == party.event }) {
        guard let starts = serverDate(party.starts), starts > now else { continue }
        let info = Fixture(id: party.event, sport: "", colorHex: "#A6BE47", league: "", time: party.starts,
                           match: party.match, market: "", selections: [], target: 0)
        out.append(FixtureCluster(id: party.event, info: info, match: party.match, bets: []))
    }
    return out.sorted {
        (serverDate($0.info.time) ?? .distantFuture) < (serverDate($1.info.time) ?? .distantFuture)
    }
}

// MARK: - View

struct FixturesTimelineView: View {
    @ObservedObject var state: AppState
    @State private var expanded: String? = nil
    @Environment(\.colorScheme) private var scheme

    private var clusters: [FixtureCluster] { runInClusters(state) }
    private var watchParties: [String: Party] {
        Dictionary(state.parties.map { ($0.event, $0) }, uniquingKeysWith: { first, _ in first })
    }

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
                .onChange(of: state.feed.count) { _ in
                    if !didAnchor { anchorToNextUp(proxy) }
                }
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
                    parties: state.parties.filter { $0.event == id },
                    state: state,
                    close: { withAnimation { expanded = nil } }
                )
                .transition(.opacity)
            }
        }
    }

    /// Sits under the foot of the map, which is where the page opens.
    private var footerHint: some View {
        Button {
            state.groupSheet = .newParty(event: nil)
        } label: {
            Label("Add an event", systemImage: "plus.circle")
                .font(zalando(.semibold, 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    private func cluster(_ id: String) -> FixtureCluster? {
        clusters.first { $0.id == id }
    }

}
