//
//  FixturesTimelineNodes.swift
//  prpht
//
//  Orb nodes, avatar rings, and the expanded fixture card (copy bet, watch
//  party, add to calendar).
//

import SwiftUI

// MARK: - Orb node

struct FixtureOrbNode: View {
    let cluster: FixtureCluster
    let isNext: Bool
    let party: Party?
    let expanded: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            orb
            VStack(spacing: 1) {
                Text(isNext ? "Next up" : KickoffParser.label(from: cluster.info.time))
                    .font(zalando(.bold, 10))
                    .kerning(1)
                    .textCase(.uppercase)
                    .foregroundStyle(isNext ? Brand.textBrand : Color.secondary)
                Text(cluster.match)
                    .font(zalando(.bold, 12))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 150)
                if party != nil {
                    HStack(spacing: 3) {
                        Circle().fill(Brand.textBrand).frame(width: 5, height: 5)
                        Text(party?.isOwnEvent == true ? "Event" : "Watch party").font(zalando(.bold, 9))
                            .foregroundStyle(Brand.textBrand)
                    }
                }
            }
        }
        .onAppear {
            guard isNext else { return }
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    private var orb: some View {
        let glow = Circle()
            .fill(RadialGradient(colors: [Color(hexString: "#D6E0A8"),
                                          Color(hexString: "#A6BE47"),
                                          Color(hexString: "#3E5210")],
                                 center: UnitPoint(x: 0.32, y: 0.28),
                                 startRadius: 2, endRadius: 46))
            .frame(width: 64, height: 64)
            .blur(radius: 16)
            .opacity(0.8)

        let pulseRing = Circle()
            .fill(Brand.accent(scheme).opacity(pulse ? 0.55 : 0.15))
            .frame(width: 66, height: 66)
            // Scaled rather than resized. The pulse repeats forever and every
            // page stays mounted, so an animated frame re-runs layout for this
            // node for as long as the app is open; a transform is handled on
            // the render side and costs nothing to keep going.
            .scaleEffect(pulse ? 78.0 / 66.0 : 1)

        let ring = Circle()
            .stroke(Brand.accent(scheme), lineWidth: expanded ? 4 : 2)
            .opacity(expanded ? 1 : 0.4)
            .frame(width: 64, height: 64)

        return ZStack {
            glow
            if isNext { pulseRing }
            ring
            orbCount
            avatars
        }
        .frame(width: 96, height: 96)
    }

    private var orbCount: some View {
        VStack(spacing: 1) {
            Text("\(cluster.bets.count)")
                .font(zalando(.black, 18))
                .foregroundStyle(Brand.orbInk)
            Text(cluster.bets.count == 1 ? "BET" : "BETS")
                .font(zalando(.bold, 8))
                .kerning(1)
                .foregroundStyle(Brand.orbInk.opacity(0.8))
        }
    }

    private var avatars: some View {
        ForEach(Array(orbitingPeople.enumerated()), id: \.offset) { k, who in
            orbitAvatar(who: who, index: k, total: orbitingPeople.count)
        }
    }

    private func orbitAvatar(who: String, index k: Int, total: Int) -> some View {
        let angle = (-140 + (Double(k) * (260.0 / Double(max(1, total - 1))))) * .pi / 180
        return FriendAvatar(who: who, size: 24)
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .offset(x: cos(angle) * 46, y: sin(angle) * 46)
    }

    private var orbitingPeople: [String] {
        Array(cluster.people.prefix(5))
    }
}

// MARK: - Expanded card

struct ExpandedFixtureCard: View {
    let cluster: FixtureCluster
    let parties: [Party]
    @ObservedObject var state: AppState
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var own: Bool { parties.contains { $0.isOwnEvent } }
    private var fixture: Fixture? { state.fixture(id: cluster.id) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture(perform: close)

            VStack(alignment: .leading, spacing: 12) {
                headerRow
                Text(cluster.match).font(zalando(.heavy, 17))
                ForEach(parties) { partyCard($0) }
                if let fixture { oddsSection(fixture) }
                if !own {
                    betsSection
                    if !parties.contains(where: \.hosting), fixture != nil {
                        outlined("Organise watch party") { state.groupSheet = .newParty(event: cluster.id) }
                    }
                }
                calendarButton
                Button(action: close) {
                    Text("Close").font(zalando(.bold, 11))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(scheme == .dark ? Color(white: 0.13) : .white)
                    .overlay(RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Brand.accent(scheme).opacity(0.5)))
                    .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
            )
            .padding(.horizontal, 20)
        }
    }

    private var headerRow: some View {
        HStack {
            Text(cluster.info.league)
                .font(zalando(.semibold, 10))
                .foregroundStyle(.secondary)
            Spacer()
            Text(KickoffParser.label(from: cluster.info.time))
                .font(zalando(.semibold, 10))
                .foregroundStyle(Brand.textBrand)
        }
    }

    private func partyCard(_ party: Party) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let path = party.photo {
                EventPicture(url: state.photoURLs[path])
                    .frame(height: 100).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Text("\(party.isOwnEvent ? "Event" : "Watch party") · \(party.hosting ? "yours" : party.host)")
                .font(zalando(.bold, 10))
                .foregroundStyle(Brand.textBrand)
            if !party.venue.isEmpty { Text(party.venue).font(zalando(.bold, 14)) }
            Text("\(party.going.count) going")
                .font(zalando(.regular, 11)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                SmallButton(title: party.meGoing == true ? "You're going" : "I'm in",
                            filled: party.meGoing != true) { state.rsvp(party) }
                SmallButton(title: "Details") { state.groupSheet = .party(party.id) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(Brand.accent(scheme).opacity(0.08)))
    }

    private func oddsSection(_ fixture: Fixture) -> some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6),
                                     count: min(3, max(1, fixture.selections.count))), spacing: 6) {
                ForEach(fixture.selections.prefix(6), id: \.name) { sel in
                    let placed = state.isPlaced(fixtureId: fixture.id, selName: sel.name)
                    Button {
                        state.placeBet(fixtureId: fixture.id, sel: sel)
                    } label: {
                        VStack(spacing: 2) {
                            Text(sel.name).font(zalando(.semibold, 11)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(fractionalOdds(sel.odds)).font(zalando(.black, 14))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(placed ? Brand.accent(scheme) : Color.primary.opacity(0.06)))
                        .foregroundStyle(placed ? Brand.onAccent : Color.primary)
                    }
                    .buttonStyle(SquishButtonStyle())
                    .accessibilityLabel("Bet £1 on \(sel.name) at \(fractionalOdds(sel.odds))")
                }
            }
            outlined("Start a group bet on this") { state.groupSheet = .newSweep(event: fixture.id) }
        }
    }

    private func outlined(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(zalando(.bold, 12))
                .foregroundStyle(Brand.textBrand)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.whiteGrape))
        }
        .buttonStyle(SquishButtonStyle())
    }

    @ViewBuilder
    private var betsSection: some View {
        if cluster.bets.isEmpty {
            Text("No bets from your friends yet")
                .font(zalando(.regular, 12)).foregroundStyle(.secondary)
        } else {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(Array(cluster.bets.enumerated()), id: \.offset) { _, b in
                        betRow(b)
                    }
                }
            }
            .frame(maxHeight: 210)
        }
    }

    private func betRow(_ b: FriendBet) -> some View {
        HStack(spacing: 10) {
            FriendAvatar(who: b.who, size: 24)
            Text("\(b.who) · \(b.selection)")
                .font(zalando(.bold, 11)).lineLimit(1)
            Spacer(minLength: 4)
            Text(fractionalOdds(b.odds))
                .font(zalando(.semibold, 11))
                .foregroundStyle(Color(hexString: "#61AD34"))
            Button {
                copyBet(b)
            } label: {
                Text(state.isPlaced(fixtureId: b.matchId, selName: b.selection) ? "Copied" : "Copy")
                    .font(zalando(.bold, 10))
                    .foregroundStyle(state.isPlaced(fixtureId: b.matchId, selName: b.selection) ? Color.secondary : Brand.textBrand)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(state.isPlaced(fixtureId: b.matchId, selName: b.selection) ? Color.secondary.opacity(0.4) : Brand.whiteGrape))
            }
            .buttonStyle(SquishButtonStyle())
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color.primary.opacity(0.05)))
    }

    /// At today's price, if the fixture is still open.
    private func copyBet(_ b: FriendBet) {
        guard let sel = fixture?.selections.first(where: { $0.name == b.selection }) else {
            return state.showToast("Betting on that has closed")
        }
        if !state.isPlaced(fixtureId: b.matchId, selName: b.selection) {
            state.placeBet(fixtureId: b.matchId, sel: sel)
        }
        state.showToast("Added to your bet slip")
    }

    private var calendarButton: some View {
        Button {
            guard let start = serverDate(cluster.info.time) else { return }
            addToCalendar(title: cluster.match + (parties.isEmpty || own ? "" : " — watch party"),
                          start: start, state: state)
        } label: {
            Label("Add to calendar", systemImage: "calendar.badge.plus")
                .font(zalando(.bold, 11))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(SquishButtonStyle())
    }
}

// Kickoffs and event times as the app shows them: "17:30 - Sat 26 Jul".
enum KickoffParser {
    static func date(from s: String) -> Date? { serverDate(s) }

    static func label(from s: String) -> String {
        guard let day = date(from: s) else { return s }
        let cal = Calendar.current
        let clock = String(format: "%02d:%02d", cal.component(.hour, from: day),
                           cal.component(.minute, from: day))
        if cal.isDateInToday(day) { return "\(clock) - Today" }
        if cal.isDateInTomorrow(day) { return "\(clock) - Tomorrow" }
        return "\(clock) - \(dayStamp.string(from: day))"
    }

    private static let dayStamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEE d MMM"
        return f
    }()
}
