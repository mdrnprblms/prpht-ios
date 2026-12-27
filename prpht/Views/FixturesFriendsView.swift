//
//  FixturesFriendsView.swift
//  prpht
//
//  Fixtures timeline (bets grouped by match) + Friends split page
//  (friends' bets carousel on top, messages list below).
//

import SwiftUI

// MARK: - Fixtures list (league-grouped, with time headers and fractional odds)

struct FixturesView: View {
    @ObservedObject var state: AppState

    /// Real fixtures only: skip the "For You" duplicates (same matches re-tagged
    /// with a bet-builder market) and the Polymarket-style rows, which have no
    /// kickoff time to group under.
    private var fixtures: [Fixture] {
        demoFixtures.filter { $0.sport != "For You" && !marketSports.contains($0.sport) }
    }

    private var leagueGroups: [(league: String, items: [Fixture])] {
        var order: [String] = []
        var byLeague: [String: [Fixture]] = [:]
        for fx in fixtures {
            if byLeague[fx.league] == nil { order.append(fx.league) }
            byLeague[fx.league, default: []].append(fx)
        }
        return order.map { ($0, byLeague[$0] ?? []) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Fixtures").font(zalando(.heavy, 26))
                Spacer()
                BalancePill(state: state)
                AccountButton(state: state).padding(.leading, 10)
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(leagueGroups, id: \.league) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.league.uppercased())
                                .font(zalando(.bold, 11))
                                .kerning(1.2)
                                .foregroundStyle(.secondary)

                            ForEach(group.items, id: \.id) { fx in
                                FixtureRow(fixture: fx, state: state)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 70)
            }
        }
    }
}

struct FixtureRow: View {
    let fixture: Fixture
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(fixture.time)
                    .font(zalando(.bold, 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(fixture.market)
                    .font(zalando(.bold, 10))
                    .kerning(0.5)
                    .textCase(.uppercase)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }

            Text(fixture.match)
                .font(zalando(.bold, 15))
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            HStack(spacing: 8) {
                ForEach(fixture.selections, id: \.name) { sel in
                    FixtureOddsButton(fixture: fixture, sel: sel, state: state)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.045)))
    }
}

struct FixtureOddsButton: View {
    let fixture: Fixture
    let sel: Sel
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    private var placed: Bool { state.isPlaced(fixtureId: fixture.id, selName: sel.name) }

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                state.placeBet(fixtureId: fixture.id, sel: sel)
            }
        } label: {
            VStack(spacing: 2) {
                Text(sel.name)
                    .font(zalando(.semibold, 11))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(fractionalOdds(sel.odds))
                    .font(zalando(.black, 14))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(placed ? Brand.accent(scheme) : Color.primary.opacity(0.06))
            )
            .foregroundStyle(placed ? Brand.onAccent : Color.primary)
        }
        .buttonStyle(SquishButtonStyle())
        .accessibilityLabel("Bet £1 on \(sel.name) at \(fractionalOdds(sel.odds))")
    }
}

// MARK: - Friends split page

struct FriendsView: View {
    @ObservedObject var state: AppState
    /// Set by a tapped row. A NavigationLink needs a navigation container and
    /// there is none here — outside one it renders greyed out and does nothing,
    /// which is why the list looked disabled. The thread opens as an overlay
    /// rather than a sheet: RootView already owns a sheet on this branch of the
    /// hierarchy and a second one never presents.
    @State private var openConvo: Conversation? = nil

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                // Top pane: friends' bets, vertical snap carousel (~55%). It uses
                // the same manual pager as the For You feed — a plain ScrollView
                // free-scrolls on iOS 16 and left cards parked half off-screen.
                // Advances itself every 5s while this page is the one on
                // screen; any drag or tap restarts the countdown.
                VerticalPager(count: allFriendBets.count,
                              autoAdvance: state.page == .friends ? 5 : nil) { i in
                    FriendBetCard(bet: allFriendBets[i], state: state)
                }
                .frame(height: geo.size.height * 0.55)

                messagesPane
            }
        }
        .overlay {
            if let convo = openConvo {
                ThreadPane(convo: convo, state: state) {
                    withAnimation(.easeInOut(duration: 0.2)) { openConvo = nil }
                }
                .transition(.move(edge: .trailing))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: openConvo?.id)
    }

    /// Bottom half of the page. The frosted panel is doing real work: the blob
    /// field runs behind both halves, and on a pale or busy wash the message
    /// rows had nothing to sit on.
    private var messagesPane: some View {
        VStack(spacing: 0) {
            // Messages header with + Group bet.
            HStack {
                Text("MESSAGES")
                    .font(zalando(.bold, 10)).tracking(1.5)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                Button {
                    state.invitingGame = nil
                    state.showChallengePicker = true
                } label: {
                    Text("+ Game")
                        .font(zalando(.bold, 11))
                        .foregroundStyle(Brand.textBrand)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.whiteGrape))
                }
                .buttonStyle(.plain)
                Button {
                    state.newBet = NewGroupBetDraft()
                    state.showNewGroupBet = true
                } label: {
                    Text("+ Group bet")
                        .font(zalando(.bold, 11))
                        .foregroundStyle(Brand.textBrand)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.whiteGrape))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(state.conversations, id: \.id) { c in
                        ConversationRow(convo: c, lastLine: state.lastLine(c)) {
                            openConvo = c
                        }
                    }
                }
                // Clear the nav bar, which floats over every page.
                .padding(.bottom, 64)
            }
        }
        .background(
            Rectangle()
                .fill(.regularMaterial)
                .overlay(alignment: .top) { Divider() }
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

/// A conversation opened over the friends page, with its own back row. Bottom
/// padding clears the nav bar, which floats above every page.
struct ThreadPane: View {
    let convo: Conversation
    @ObservedObject var state: AppState
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme

    /// The thread is opened with a copy of the conversation, and `Conversation`
    /// is a value type — so anything appended to the store afterwards (a
    /// challenge, a result) would never show. Read it back by id instead.
    private var live: Conversation {
        state.conversations.first { $0.id == convo.id } ?? convo
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Brand.brandText(scheme))
                }
                .buttonStyle(.plain)
                ConvoAvatar(convo: live, size: 30)
                Text(live.who).font(zalando(.bold, 16))
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)

            Divider()

            ThreadGamesStrip(convo: live, state: state)

            ThreadView(convo: live, state: state)
                .padding(.bottom, 60)
        }
        .background(
            (scheme == .dark ? Color(white: 0.07) : Color.white)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

/// Games row inside a message thread: challenge this friend outright, and pick
/// up any challenge already open with them.
struct ThreadGamesStrip: View {
    let convo: Conversation
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    private var open: [GameMatch] { state.openMatches(with: convo.who) }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("PLAY")
                    .font(zalando(.bold, 9)).tracking(1.5)
                    .foregroundStyle(.secondary)
                ForEach(MiniGame.allCases.filter(\.playableWithFriend)) { game in
                    Button {
                        if let match = state.challenge(convo.who, to: game) {
                            state.openMatch = match
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: game.symbol)
                                .font(.system(size: 10, weight: .bold))
                            Text(game.title)
                                .font(zalando(.bold, 11))
                        }
                        .foregroundStyle(Brand.textBrand)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Brand.sageLight))
                        .overlay(Capsule().strokeBorder(Brand.whiteGrape))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Challenge \(convo.who) to \(game.title)")
                }
                Spacer(minLength: 0)
            }

            ForEach(open) { match in
                Button {
                    state.openMatch = match
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: match.game.symbol)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Brand.onAccent)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Brand.accent(scheme)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(match.game.title) · waiting on you")
                                .font(zalando(.bold, 12))
                                .foregroundStyle(Color.primary)
                            Text("\(money(match.stake)) each · pot \(money(match.pot))")
                                .font(zalando(.semibold, 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Text("Play")
                            .font(zalando(.bold, 12))
                            .foregroundStyle(Brand.onAccent)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Brand.accent(scheme)))
                    }
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Brand.sageLight)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}

struct FriendBetCard: View {
    let bet: FriendBet
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                FriendAvatar(who: bet.who, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(bet.who).font(zalando(.bold, 14))
                    Text(bet.ago).font(zalando(.regular, 11)).foregroundStyle(.secondary)
                }
                Spacer()
            }

            Spacer()

            Text(bet.line)
                .font(zalando(.heavy, 22))
                .lineSpacing(3)

            Text("“\(bet.note)”")
                .font(zalando(.semibold, 13))
                .italic()
                .foregroundStyle(.secondary)

            Spacer()

            HStack {
                Button {
                    let fx = state.fixture(id: bet.matchId)
                    let sel = fx?.selections.first(where: { $0.name == bet.selection })
                        ?? Sel(name: bet.selection, odds: bet.odds,
                               line: bet.line)
                    withAnimation { state.placeBet(fixtureId: bet.matchId, sel: sel) }
                } label: {
                    Label(state.isPlaced(fixtureId: bet.matchId, selName: bet.selection) ? "Placed" : "Copy £1",
                          systemImage: state.isPlaced(fixtureId: bet.matchId, selName: bet.selection) ? "checkmark" : "doc.on.doc")
                        .font(zalando(.bold, 13))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(Brand.accent(scheme)))
                        .foregroundStyle(Brand.onAccent)
                }
                .buttonStyle(SquishButtonStyle())
                Spacer()
                VStack(alignment: .trailing) {
                    Text(fractionalOdds(bet.odds)).font(zalando(.black, 15))
                    Text(bet.match).font(zalando(.regular, 10)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
    }
}

struct ConversationRow: View {
    let convo: Conversation
    let lastLine: (text: String, isBet: Bool)
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                ConvoAvatar(convo: convo)
                VStack(alignment: .leading, spacing: 2) {
                    Text(convo.who).font(zalando(.bold, 14))
                    HStack(spacing: 5) {
                        if lastLine.isBet {
                            // Marks a shared bet apart from plain chat.
                            Image(systemName: "target")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Brand.textBrand)
                        }
                        Text(lastLine.text)
                            .font(zalando(.regular, 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(zalando(.bold, 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            // Without this the row is only tappable on the avatar and the text
            // itself — the gap before the chevron swallowed the tap.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ConvoAvatar: View {
    let convo: Conversation
    var size: CGFloat = 44
    var body: some View {
        // The friends' photos are bundled — use them here too, and keep the
        // conversation's own colour for group threads that have no face.
        if let photo = AvatarAssets.photo(for: convo.who) {
            Image(uiImage: photo)
                .resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            ZCircle(letter: String(convo.who.prefix(1)), colorHex: convo.colorHex, size: size)
        }
    }
}

/// Coloured initials disc; uses the real avatar photo where one exists.
struct FriendAvatar: View {
    let who: String
    var size: CGFloat = 36

    var body: some View {
        if let asset = AvatarAssets.photo(for: who) {
            Image(uiImage: asset)
                .resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            ZCircle(letter: String(who.prefix(1)),
                    colorHex: "#A6BE47", size: size)
        }
    }
}

struct ZCircle: View {
    let letter: String
    let colorHex: String
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(Color(hexString: colorHex))
            .frame(width: size, height: size)
            .overlay(
                Text(letter)
                    .font(zalando(.black, size * 0.42))
                    .foregroundStyle(colorHex.uppercased() == "#A6BE47" ? Brand.onAccent : .white)
            )
    }
}
