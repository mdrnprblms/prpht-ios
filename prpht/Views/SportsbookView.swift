//
//  SportsbookView.swift
//  prpht
//
//  The Betslip page: a high-street bookmaker's front page. Events grouped
//  sport -> competition -> match, each match showing its headline market with
//  the rest a tap away. The slip itself is the bar pinned above the nav, which
//  opens the full slip as a sheet from the bottom (port of the web demo's
//  collapsed/expanded slip pair).
//

import SwiftUI

struct SportsbookView: View {
    @ObservedObject var state: AppState

    /// nil shows every sport, the way a bookmaker's front page opens.
    @State private var filter: String? = nil

    private var groups: [SportGroup] {
        state.board.filter { filter == nil || $0.sport == filter }
    }

    var body: some View {
        VStack(spacing: 0) {
            // No page title: the nav bar already says BETSLIP, so the filter
            // takes that row and the board starts higher.
            sportFilter

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(groups) { group in
                        SportSection(group: group, state: state)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
                // Clear the nav bar, plus the slip bar when it is up.
                .padding(.bottom, state.slipBarVisible ? 132 : 78)
            }
        }
    }

    private var sportFilter: some View {
        HStack {
            Menu {
                Picker("Sport", selection: $filter) {
                    Text("All sports").tag(String?.none)
                    ForEach(sportsbookSports, id: \.self) { sport in
                        Label(sport, systemImage: sportSymbolName(sport))
                            .tag(String?.some(sport))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                DropdownPillLabel(title: filter ?? "All sports",
                                  iconAsset: filter.flatMap(sportIconAssetName),
                                  symbol: filter.map(sportSymbolName) ?? "trophy")
            }
            .accessibilityLabel("Sport filter: \(filter ?? "All sports")")

            Spacer(minLength: 6)

            Text("\(groups.reduce(0) { $0 + $1.eventCount }) events")
                .font(zalando(.bold, 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            BalancePill(state: state).padding(.leading, 10)
            AccountButton(state: state).padding(.leading, 10)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.vertical, 6)
    }
}

// MARK: - Sport / competition sections

struct SportSection: View {
    let group: SportGroup
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let asset = sportIconAssetName(group.sport) {
                    Image(asset).resizable().scaledToFit().frame(width: 16, height: 16)
                } else {
                    Image(systemName: sportSymbolName(group.sport))
                        .font(.system(size: 14, weight: .bold))
                }
                Text(group.sport.uppercased())
                    .font(zalando(.black, 14))
                    .kerning(1.2)
                Spacer()
                Text("\(group.eventCount)")
                    .font(zalando(.bold, 11))
                    .foregroundStyle(.secondary)
            }

            ForEach(group.leagues) { league in
                VStack(alignment: .leading, spacing: 8) {
                    Text(league.league.uppercased())
                        .font(zalando(.bold, 10))
                        .kerning(1.4)
                        .foregroundStyle(.secondary)

                    ForEach(league.events) { event in
                        MatchCard(event: event, state: state)
                    }
                }
            }
        }
    }
}

// MARK: - Match card

struct MatchCard: View {
    let event: SportsbookEvent
    @ObservedObject var state: AppState
    @State private var expanded = false

    private var headline: Market? { event.markets.first }
    private var extras: [Market] { Array(event.markets.dropFirst()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if event.isLive { LiveBadge() }
                // Same re-anchored day the run-in map shows, so the two pages
                // do not name the same kickoff differently.
                Text(KickoffParser.label(from: event.fixture.time))
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(event.markets.count) markets")
                    .font(zalando(.semibold, 10))
                    .foregroundStyle(.tertiary)
            }

            Text(event.fixture.match)
                .font(zalando(.bold, 15))
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            if let headline {
                MarketBlock(market: headline, fixtureId: event.fixture.id, state: state)
            }

            if expanded {
                ForEach(extras) { market in
                    MarketBlock(market: market, fixtureId: event.fixture.id, state: state)
                }
            }

            if !extras.isEmpty {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(expanded ? "Fewer markets" : "+\(extras.count) more markets")
                            .font(zalando(.bold, 11))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                        Spacer()
                    }
                    .foregroundStyle(Brand.textBrand)
                    .padding(.top, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }
}

struct LiveBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(Color.red).frame(width: 5, height: 5)
            Text("IN-PLAY")
                .font(zalando(.black, 9))
                .kerning(0.8)
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(Capsule().fill(Color.red.opacity(0.12)))
        .foregroundStyle(Color.red)
    }
}

// MARK: - Market block

struct MarketBlock: View {
    let market: Market
    let fixtureId: String
    @ObservedObject var state: AppState

    private let grid = [GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(market.name.uppercased())
                .font(zalando(.bold, 9))
                .kerning(1.1)
                .foregroundStyle(.secondary)

            if market.isRow {
                HStack(spacing: 8) {
                    ForEach(market.picks) { pick in
                        OddsButton(fixtureId: fixtureId, pick: pick, state: state)
                    }
                }
            } else {
                LazyVGrid(columns: grid, spacing: 8) {
                    ForEach(market.picks) { pick in
                        OddsButton(fixtureId: fixtureId, pick: pick, state: state)
                    }
                }
            }
        }
    }
}

struct OddsButton: View {
    let fixtureId: String
    let pick: MarketPick
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    private var placed: Bool { state.isPlaced(fixtureId: fixtureId, selName: pick.sel.name) }

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                state.placeBet(fixtureId: fixtureId, sel: pick.sel)
            }
        } label: {
            VStack(spacing: 2) {
                Text(pick.label)
                    .font(zalando(.semibold, 10))
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
                    .multilineTextAlignment(.center)
                Text(fractionalOdds(pick.sel.odds))
                    .font(zalando(.black, 14))
            }
            .frame(maxWidth: .infinity, minHeight: 32)
            .padding(.horizontal, 4).padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(placed ? Brand.accent(scheme) : Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(placed ? 0 : 0.07))
            )
            .foregroundStyle(placed ? Brand.onAccent : Color.primary)
        }
        .buttonStyle(SquishButtonStyle())
        .accessibilityLabel("Bet £1 on \(pick.sel.name) at \(fractionalOdds(pick.sel.odds))")
    }
}

// MARK: - Collapsed slip bar

/// Rounded on the top edge only: it sits flush on the nav bar.
struct TopRoundedRectangle: Shape {
    var radius: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
        p.addQuadCurve(to: CGPoint(x: r.minX + radius, y: r.minY),
                       control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + radius),
                       control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct BetSlipBar: View {
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button { state.slipExpanded = true } label: {
            HStack(spacing: 10) {
                Text("\(state.bets.count)")
                    .font(zalando(.black, 13))
                    .foregroundStyle(Brand.accent(scheme))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Brand.onAccent))
                Text("Bet Slip")
                    .font(zalando(.bold, 17))
                Spacer(minLength: 8)
                Text("\(money(state.totalStake)) · Returns \(money(state.totalReturns))")
                    .font(zalando(.semibold, 11))
                    .opacity(0.9)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.up")
                    .font(.system(size: 14, weight: .bold))
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .foregroundStyle(Brand.onAccent)
            .background(TopRoundedRectangle(radius: 18).fill(Brand.accent(scheme)))
            .shadow(color: .black.opacity(0.12), radius: 10, y: -3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Bet slip, \(state.bets.count) selections, returns \(money(state.totalReturns))")
    }
}
