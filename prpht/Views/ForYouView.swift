//
//  ForYouView.swift
//  prpht
//
//  TikTok-style vertical swipe feed of bet cards + sport category dropdown.
//  Also hosts the Betslip page (traditional list) via the shared card row.
//

import SwiftUI

// MARK: - Sport category dropdown

/// SF Symbol stand-in for the menu rows. The Image assets used elsewhere are
/// vector artwork with a ~100pt intrinsic size, which UIKit renders at full
/// size inside a menu, so the rows use symbols instead.
func sportSymbolName(_ sport: String) -> String {
    switch sport {
    case "For You":     return "sparkles"
    case "Mini games":  return "dice"
    case "Politics":    return "building.columns"
    case "Gaming":      return "gamecontroller"
    case "Energy":      return "bolt"
    case "Tech":        return "cpu"
    case "Crypto":      return "bitcoinsign.circle"
    case "Football":    return "soccerball"
    case "Racing":      return "flag.checkered"
    case "Tennis":      return "tennisball"
    case "Cricket":     return "figure.cricket"
    case "Basketball":  return "basketball"
    case "Love Island": return "heart.fill"
    default:            return "circle"
    }
}

/// Shared closed-state look for the category and sport-filter dropdowns.
struct DropdownPillLabel: View {
    let title: String
    var iconAsset: String? = nil
    var symbol: String? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 7) {
            if let iconAsset {
                Image(iconAsset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 14, height: 14)
            } else if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
            }
            Text(title)
                .font(zalando(.bold, 13))
                .lineLimit(1)
                // "Love Island" is the long one: shrink it a shade rather than
                // truncating to "Love Is…".
                .minimumScaleFactor(0.8)
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .bold))
                .padding(.leading, 1)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(Brand.accent(scheme)))
        .foregroundStyle(Brand.onAccent)
    }
}

/// Bare menu with no row of its own: it lives in the For You header's left
/// corner, so the layout around it owns the spacing.
struct SportDropdown: View {
    @ObservedObject var state: AppState

    var body: some View {
        Menu {
            // A Picker inside the menu gets the selected-row checkmark and
            // the dismissal behaviour for free.
            Picker("Category", selection: $state.currentSport) {
                ForEach(["For You"] + state.sports + [FeedSlot.games], id: \.self) { sport in
                    Label(sport, systemImage: sportSymbolName(sport))
                        .tag(sport)
                }
            }
            .pickerStyle(.inline)
        } label: {
            DropdownPillLabel(title: state.currentSport,
                              iconAsset: sportIconAssetName(state.currentSport),
                              symbol: sportSymbolName(state.currentSport))
        }
        .accessibilityLabel("Category: \(state.currentSport)")
    }
}

// MARK: - For You (vertical snap feed)

@MainActor
struct ForYouView: View {
    @ObservedObject var state: AppState

    /// Friends' bets first, each as its own card, then what starts soonest.
    private var slots: [FeedSlot] {
        FeedSlot.feed(state: state)
    }

    var body: some View {
        VStack(spacing: 0) {
            // One header row instead of two: the dropdown takes the left
            // corner and the logo is centred across the whole width behind it,
            // which hands a full row of height back to the card.
            ZStack {
                Image(.logo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 20)

                HStack(spacing: 10) {
                    SportDropdown(state: state)
                        .frame(maxWidth: 152, alignment: .leading)
                    Spacer(minLength: 6)
                    BalancePill(state: state)
                    AccountButton(state: state)
                }
            }
            .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 4)
            // Bars stay compact, as system bars do; the content below scales.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)

            if state.currentSport == FeedSlot.games {
                GameMenu(state: state)
            } else if slots.isEmpty {
                Spacer()
                Text(state.loadingBoard ? "Loading fixtures" : "Nothing is open to bet on")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                // The centred card drives the ambient blob tint, the way the
                // web reads the colour off whichever card is in view.
                VerticalPager(count: slots.count, wraps: true, onIndex: { i in
                    guard slots.indices.contains(i) else { return }
                    state.focusColorHex = slots[i].colorHex
                }) { i in
                    card(for: slots[i])
                }
                .id(state.currentSport)
                .padding(.bottom, 70)
            }
        }
    }

    @ViewBuilder
    private func card(for slot: FeedSlot) -> some View {
        if let game = slot.game {
            GameCard(kind: game, state: state)
        } else if let fixture = slot.fixture {
            SwipeCard(fixture: fixture, state: state, selection: slot.selection, who: slot.who)
        }
    }
}

// MARK: - Feed slots

struct FeedSlot: Identifiable {
    static let games = "Mini games"

    var fixture: Fixture? = nil
    /// A game dealt in between the bets.
    var game: GameKind? = nil
    /// What the friends backed. nil on a fixture none of them has bet on.
    var selection: String? = nil
    var who: [String] = []

    var id: String { game.map { "game-\($0.rawValue)" } ?? "\(fixture?.id ?? ""):\(selection ?? "")" }
    var colorHex: String { fixture?.colorHex ?? "#A6BE47" }

    /// Dealt once a visit, so cards stay put while being scrolled.
    private static let deck = GameKind.allCases.shuffled()
    private static let gaps = (0..<24).map { _ in Int.random(in: 3...5) }

    @MainActor
    static func feed(state: AppState) -> [FeedSlot] {
        let sport = state.currentSport
        let fixtures = sport == "For You" ? state.feed : state.feed.filter { $0.sport == sport }
        var backed: [FeedSlot] = []
        var plain: [FeedSlot] = []
        for fixture in fixtures {
            let bets = state.backers(of: fixture.id).filter { bet in
                fixture.selections.contains { $0.name == bet.selection }
            }
            if bets.isEmpty {
                plain.append(FeedSlot(fixture: fixture))
            } else {
                backed += bets.map { FeedSlot(fixture: fixture, selection: $0.selection, who: $0.who) }
            }
        }
        let cards = Array((backed + plain).prefix(30))
        guard sport == "For You", !cards.isEmpty else { return cards }
        // a game every few cards, never first
        var mixed: [FeedSlot] = []
        var dealt = 0
        var next = gaps[0]
        for (i, card) in cards.enumerated() {
            mixed.append(card)
            if i + 1 == next && dealt < deck.count {
                mixed.append(FeedSlot(game: deck[dealt]))
                dealt += 1
                next += gaps[dealt % gaps.count]
            }
        }
        if dealt == 0 { mixed.append(FeedSlot(game: deck[0])) }
        return mixed
    }
}

/// A game in the For You feed.
struct GameCard: View {
    let kind: GameKind
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Mini game")
                    .font(zalando(.bold, 11))
                    .foregroundStyle(Brand.brandText(scheme))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Brand.sageLight))
                Spacer()
                Text(kind.solo ? (kind.friends ? "Computer or a friend" : "Against the house") : "Against a friend")
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: kind.symbol)
                .font(.system(size: 72, weight: .semibold))
                .foregroundStyle(Brand.brandText(scheme))
                .accessibilityHidden(true)
            Text(kind.title).font(zalando(.black, 30)).multilineTextAlignment(.center)
            RulesText(text: kind.rules)
            Spacer()
            GameButton(title: kind.solo ? "Play" : "Challenge a friend") { state.gameRoute = .game(kind) }
        }
        .padding(24)
    }
}

/// One shared second-hand for every pager, rather than a fresh publisher on
/// each redraw.
private let pagerTick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

// MARK: - Vertical one-card-per-swipe paging (iOS 16 compatible; ScrollView
// has no paging behaviour before iOS 17 and TabView's .page style only snaps
// horizontally, so paging is done manually with a drag that settles on the
// nearest card).

struct VerticalPager<Content: View>: View {
    let count: Int
    /// Fired with the card that is now in view, on settle and on first layout.
    /// Always a real slot index, even when the feed is wrapping.
    var onIndex: ((Int) -> Void)? = nil
    /// Seconds to sit on a card before moving to the next one, wrapping at the
    /// end. nil leaves the feed still — the For You page waits for the reader.
    var autoAdvance: TimeInterval? = nil
    /// When true the feed has no ends: swiping past the last card brings the
    /// first one round again, and the same backwards. Needs at least three
    /// slots — below that the on-screen window would show one slot twice.
    var wraps: Bool = false
    let content: (Int) -> Content

    /// Absolute page number. Unbounded while wrapping: it is the *slot* that
    /// wraps, not the counter, which is what keeps the scroll continuous
    /// instead of jumping back through the whole feed at the seam.
    @State private var index = 0
    @State private var lastTouch = Date()
    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(count: Int,
         wraps: Bool = false,
         onIndex: ((Int) -> Void)? = nil,
         autoAdvance: TimeInterval? = nil,
         @ViewBuilder content: @escaping (Int) -> Content) {
        self.count = count
        self.wraps = wraps
        self.onIndex = onIndex
        self.autoAdvance = autoAdvance
        self.content = content
    }

    private var settle: Animation {
        reduceMotion ? .easeOut(duration: 0.15)
                     : .interactiveSpring(response: 0.35, dampingFraction: 0.86)
    }

    private var wrapping: Bool { wraps && count >= 3 }

    /// Slot shown by absolute page `i`.
    private func slot(_ i: Int) -> Int {
        guard count > 0 else { return 0 }
        guard wrapping else { return min(max(i, 0), count - 1) }
        return ((i % count) + count) % count
    }

    /// Only the current card and its two neighbours are built. A wrapping feed
    /// has no finite page list to lay out, and it means the feed no longer
    /// keeps every card alive at once either.
    private var window: [Int] {
        guard count > 0 else { return [] }
        let range = [index - 1, index, index + 1]
        return wrapping ? range : range.filter { $0 >= 0 && $0 < count }
    }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .top) {
                ForEach(window, id: \.self) { i in
                    content(slot(i))
                        // Top-aligned: a page whose content runs taller than
                        // the viewport would otherwise be centred, and the
                        // half that disappears is the head of the card.
                        .frame(width: geo.size.width, height: h, alignment: .top)
                        // Placed relative to the current page rather than
                        // stacked, so pages entering and leaving the window do
                        // so off screen.
                        .offset(y: CGFloat(i - index) * h + resisted(drag, h: h))
                }
            }
            .frame(width: geo.size.width, height: h, alignment: .top)
            .animation(settle, value: index)
            .animation(settle, value: drag)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6)
                    .updating($drag) { value, out, _ in out = value.translation.height }
                    .onChanged { _ in lastTouch = Date() }
                    .onEnded { value in
                        lastTouch = value.time
                        // Settle on the neighbour when the drag either travelled
                        // far enough or was a quick flick that hadn't yet.
                        let travel = value.translation.height
                        let flick = value.predictedEndTranslation.height
                        let threshold = h * 0.18
                        if travel < -threshold || flick < -h * 0.5 {
                            index = wrapping ? index + 1 : min(index + 1, count - 1)
                        } else if travel > threshold || flick > h * 0.5 {
                            index = wrapping ? index - 1 : max(index - 1, 0)
                        }
                    }
            )
        }
        .clipped()
        // A tap counts as interest too: copying a bet should not be followed by
        // the card sliding away a second later.
        .simultaneousGesture(TapGesture().onEnded { lastTouch = Date() })
        .onReceive(pagerTick) { now in
            guard !reduceMotion, let wait = autoAdvance, count > 1,
                  now.timeIntervalSince(lastTouch) >= wait else { return }
            lastTouch = now
            index = wrapping ? index + 1 : (index + 1) % count
        }
        .onAppear { onIndex?(slot(index)) }
        .onChange(of: index) { onIndex?(slot($0)) }
        .onChange(of: count) { n in
            guard n > 0 else { index = 0; return }
            index = wraps && n >= 3 ? ((index % n) + n) % n : min(index, n - 1)
        }
    }

    /// Damp the drag at the ends so the first/last card resists instead of
    /// tearing off to reveal empty space. A wrapping feed has no ends.
    private func resisted(_ dy: CGFloat, h: CGFloat) -> CGFloat {
        guard !wrapping else { return dy }
        let atTop = index == 0 && dy > 0
        let atEnd = index >= count - 1 && dy < 0
        return (atTop || atEnd) ? dy / 3 : dy
    }
}

// MARK: - Swipe card

struct SwipeCard: View {
    let fixture: Fixture
    @ObservedObject var state: AppState
    var selection: String? = nil
    var who: [String] = []
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var liked = false

    /// At large text sizes the selection gets more lines and may shrink; it
    /// must never truncate.
    private var isLargeText: Bool { typeSize >= .xxLarge }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Category icon chip
            HStack(spacing: 8) {
                CategoryBadge(sport: fixture.sport, colorHex: fixture.colorHex)
                Spacer()
                Text(fixture.league)
                    .font(zalando(.bold, 11))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
            // Chips are labels, not reading text: cap them before they break.
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.bottom, 14)

            VStack(alignment: .leading, spacing: 7) {
                Text(fixture.match)
                    .font(zalando(.black, 15))
                    .lineLimit(2)
                    .minimumScaleFactor(0.4)
                Text(KickoffParser.label(from: fixture.time))
                    .font(zalando(.regular, 11))
                    .foregroundStyle(.secondary)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)

            Spacer(minLength: 8)

            // Headline
            Text(headline.selection?.line ?? headline.text)
                .font(zalando(.heavy, 28))
                .lineLimit(isLargeText ? nil : 4)
                .minimumScaleFactor(isLargeText ? 0.3 : 0.6)
                .layoutPriority(1)
                .padding(.bottom, 10)

            Spacer(minLength: 8)

            if let sel = headline.selection {
                ReturnHero(amount: sel.odds, band: Brand.accent(scheme))
                    .padding(.bottom, 10)
            }

            Spacer(minLength: 8)

            // Like a repost mark: whose bet this is, small, bottom left.
            if !who.isEmpty {
                HStack(spacing: 8) {
                    HStack(spacing: -8) {
                        ForEach(who.prefix(3), id: \.self) { FriendAvatar(who: $0, size: 28) }
                    }
                    Image(systemName: "arrow.2.squarepath")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Brand.brandText(scheme))
                    Text("\(names) bet this")
                        .font(zalando(.bold, 12))
                        .lineLimit(1)
                }
                .padding(.bottom, 10)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(names) bet this")
            }

            // Bottom row: the price on the left, the actions on the right,
            // or stacked when large text leaves no room for both.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    oddsLabel
                    Spacer(minLength: 8)
                    actionRail
                }
                VStack(spacing: 10) {
                    oddsLabel
                    actionRail
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(24)
    }

    @ViewBuilder
    private var oddsLabel: some View {
        if let sel = headline.selection {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(fractionalOdds(sel.odds))
                    .font(zalando(.bold, 22))
                    .foregroundStyle(Brand.brandText(scheme))
                Text("odds")
                    .font(zalando(.regular, 12))
                    .foregroundStyle(.secondary)
            }
            // The price is never cut short.
            .lineLimit(1)
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    /// Bet, Like, Share, in a row so the return has the full width above. Fixed
    /// width so "Placed" swapping in for "£1 bet" cannot shift them sideways.
    private var actionRail: some View {
        HStack(alignment: .bottom, spacing: 4) {
            if let sel = headline.selection {
                BetButton(fixture: fixture, sel: sel, state: state, style: .tiktok)
                    .frame(width: 56)
            }
            Button { liked.toggle() } label: {
                RailLabel(systemImage: liked ? "heart.fill" : "heart", caption: "Like")
            }
            .buttonStyle(SquishButtonStyle())
            .frame(width: 56)
            ShareLink(item: shareText) {
                RailLabel(systemImage: "square.and.arrow.up", caption: "Share")
            }
            .frame(width: 56)
        }
        // Fixed-width slots, so the captions stop growing before they clip.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var shareText: String {
        "\(fixture.match) · \(fixture.market) on prpht"
    }

    private var names: String {
        who.count < 3 ? who.joined(separator: " and ") : "\(who[0]) and \(who.count - 1) others"
    }

    private var headline: (selection: Sel?, text: String) {
        let backed = fixture.selections.first { $0.name == selection }
        let i = min(fixture.target, fixture.selections.count - 1)
        return (backed ?? fixture.selections[i], fixture.match)
    }
}

// MARK: - Return

/// What £1 brings back, centred: one coin going in, one big figure coming out.
struct ReturnHero: View {
    let amount: Double
    /// Colour of the ring around the stake coin.
    let band: Color

    private var figure: String {
        let pence = Int((amount * 100).rounded())
        return pence % 100 == 0 ? "£\(pence / 100)" : money(amount)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                StakeCoin(band: band)
                Text("returns")
                    .font(zalando(.semibold, 17))
                    .foregroundStyle(.secondary)
            }
            Text(figure)
                // Already display size, so it stays put as text size grows.
                .font(.custom(ZFont.black, fixedSize: 96))
                .foregroundStyle(Brand.winGreen)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
        }
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("£1 bet returns \(money(amount))")
    }
}

/// A £1 coin: twelve sides and a silver centre, like the real one.
struct StakeCoin: View {
    let band: Color

    var body: some View {
        ZStack {
            CoinPolygon(sides: 12).fill(band)
            Circle().fill(Color(hex: 0xD5D8DC)).padding(6)
            Text("£1")
                .font(.custom(ZFont.black, fixedSize: 14))
                .foregroundStyle(Brand.onAccent)
        }
        .frame(width: 42, height: 42)
    }
}

struct CoinPolygon: Shape {
    let sides: Int

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for i in 0..<sides {
            let a = Double(i) / Double(sides) * 2 * .pi - .pi / 2
            let point = CGPoint(x: rect.midX + rect.width / 2 * cos(a),
                                y: rect.midY + rect.height / 2 * sin(a))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// One rung of the action rail: icon over caption, sized so the four line up.
struct RailLabel: View {
    let systemImage: String
    let caption: String
    var tint: Color? = nil

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 21, weight: .regular))
            Text(caption)
                .font(zalando(.bold, 10))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(tint ?? Color.secondary)
    }
}

struct CategoryBadge: View {
    let sport: String
    let colorHex: String
    /// Overrides the artwork for categories with no sport icon of their own.
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
            } else if let iconName = sportIconAssetName(sport) {
                Image(iconName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 12)
            } else {
                Circle()
                    .fill(Color(hexString: colorHex))
                    .frame(width: 8, height: 8)
            }
            Text(sport)
                .font(zalando(.black, 12))
                .textCase(.uppercase)
                .kerning(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(Color(hexString: colorHex).opacity(0.15)))
        .foregroundStyle(Color(hexString: colorHex))
    }
}

// MARK: - Bet button (pill + tiktok styles)

struct BetButton: View {
    let fixture: Fixture
    let sel: Sel
    @ObservedObject var state: AppState
    var style: Style = .pill
    @Environment(\.colorScheme) private var scheme

    enum Style { case pill, tiktok }

    private var placed: Bool { state.isPlaced(fixtureId: fixture.id, selName: sel.name) }

    var body: some View {
        Group {
            switch style {
            case .pill:
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        state.placeBet(fixtureId: fixture.id, sel: sel)
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text(placed ? sel.name : "£1 bet \(sel.name)")
                            .font(zalando(.bold, 11))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("→ \(money(sel.odds))")
                            .font(zalando(.black, 16))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(placed ? Brand.accent(scheme) : Color.primary.opacity(0.06))
                    )
                    .foregroundStyle(placed ? Brand.onAccent : Color.primary)
                }
                .buttonStyle(SquishButtonStyle())
                .accessibilityLabel("Bet £1 on \(sel.name) at \(fractionalOdds(sel.odds))")
            case .tiktok:
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        state.placeBet(fixtureId: fixture.id, sel: sel)
                    }
                } label: {
                    RailLabel(systemImage: placed ? "checkmark.circle.fill" : "sterlingsign.circle",
                              caption: placed ? "Placed" : "£1 bet",
                              tint: placed ? Brand.brandText(scheme) : nil)
                }
                .buttonStyle(SquishButtonStyle())
            }
        }
    }
}
