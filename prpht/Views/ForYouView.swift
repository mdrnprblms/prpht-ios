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
    case miniGamesCategory: return "dice"
    default:            return "circle"
    }
}

/// A category rather than a modal entry point. The dropdown is a Picker, and
/// anything presented straight out of a Menu selection is swallowed by the
/// menu's own dismissal, so the games are reached the way every other row in
/// that menu is reached: by filtering the feed.
let miniGamesCategory = "Mini Games"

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
                ForEach(sportsList, id: \.self) { sport in
                    Label(sport, systemImage: sportSymbolName(sport))
                        .tag(sport)
                }
                Label(miniGamesCategory, systemImage: sportSymbolName(miniGamesCategory))
                    .tag(miniGamesCategory)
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

    // The games are played in the feed, so their view models have to outlive
    // the pager's redraws. They live here, at the page level, rather than
    // inside the card: the pager rebuilds its content on every drag frame.
    @StateObject private var games: MiniGameModels
    init(state: AppState, rgs: RGSService = MockRGSService()) {
        self.state = state
        _games = StateObject(wrappedValue: MiniGameModels(bankroll: state, rgs: rgs))
    }

    private var cards: [Fixture] { state.fixtures(for: state.currentSport) }

    /// What the pager actually walks: the fixtures for the current category,
    /// with the mini-games dealt into the For You strand.
    private var slots: [FeedSlot] {
        FeedSlot.feed(cards: cards, sport: state.currentSport)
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

            if slots.isEmpty {
                Spacer()
                Text("Nothing here yet").foregroundStyle(.secondary)
                Spacer()
            } else {
                // The centred card drives the ambient blob tint, the way the
                // web reads the colour off whichever card is in view.
                VerticalPager(count: slots.count, wraps: true, onIndex: { i in
                    guard slots.indices.contains(i) else { return }
                    state.focusColorHex = slots[i].colorHex
                    // A live round has to be stood down when its card scrolls
                    // away — the pager keeps every page mounted, so nothing
                    // else would stop it. Done here rather than by handing the
                    // cards an `isActive` flag: that makes every page depend on
                    // the pager's index, and rebuilding them all mid-settle
                    // strands the scroll between two cards. `suspend` is a
                    // no-op unless a round is actually running, so this stays
                    // free on every other swipe.
                    if slots[i] != .game(.multiplier) { games.crash.suspend() }
                }) { i in
                    card(for: slots[i])
                }
                .id(state.currentSport)
                // The four pages all stay mounted, so leaving For You by the
                // nav bar hides a live round without stopping it — the display
                // link would otherwise keep ticking at sixty frames a second
                // behind a page nobody is looking at.
                .onChange(of: state.page) { page in
                    if page != .forYou { games.crash.suspend() }
                }
                .padding(.bottom, 70)
            }
        }
    }

    @ViewBuilder
    private func card(for slot: FeedSlot) -> some View {
        switch slot {
        case .fixture(let fixture):
            SwipeCard(fixture: fixture, state: state)
        case .game(let game):
            MiniGameCard(game: game, games: games, state: state)
        }
    }
}

// MARK: - Feed slots

/// The For You feed is no longer just fixtures, so the pager walks this
/// instead. Kept as an enum rather than a protocol: there are two cases, they
/// share no fields, and the pager needs to switch on them anyway.
enum FeedSlot: Identifiable, Equatable {
    case fixture(Fixture)
    case game(MiniGame)

    static func == (lhs: FeedSlot, rhs: FeedSlot) -> Bool { lhs.id == rhs.id }

    var id: String {
        switch self {
        case .fixture(let f): return "fx:\(f.id)"
        case .game(let g):    return "mg:\(g.rawValue)"
        }
    }

    /// Tint the ambient blob field eases toward while this card is centred.
    /// The games have no team, so they hold the brand stop.
    var colorHex: String {
        switch self {
        case .fixture(let f): return f.colorHex
        case .game:           return "#A6BE47"
        }
    }

    /// Where the games sit in the strand: far enough down that the feed still
    /// opens on a bet, near enough that the first few swipes reach one.
    /// Positions in the *unmixed* fixture list. Every other pair of bet cards,
    /// which with nine For You fixtures deals the four games out evenly rather
    /// than stacking them at the end.
    private static let placements: [(game: MiniGame, at: Int)] = [
        (.coinFlip, 2), (.roulette, 4), (.multiplier, 5), (.farkle, 7), (.blackjack, 8)
    ]

    static func feed(cards: [Fixture], sport: String) -> [FeedSlot] {
        // The dedicated category is nothing but the games.
        if sport == miniGamesCategory { return MiniGame.allCases.map(FeedSlot.game) }

        var out = cards.map(FeedSlot.fixture)
        guard sport == "For You", !out.isEmpty else { return out }
        for (dealt, placement) in placements.enumerated() {
            // Each insert shifts everything after it along, so later
            // placements are nudged by the number already dealt in.
            out.insert(.game(placement.game), at: min(placement.at + dealt, out.count))
        }
        return out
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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingInfo = false

    /// At large text sizes the selection gets more lines and may shrink; it
    /// must never truncate.
    private var isLargeText: Bool { typeSize >= .xxLarge }

    /// Prediction markets have no single featured pick, so they keep a £1 pill
    /// per runner in the middle of the card and drop Bet from the rail — the
    /// same split the web demo makes.
    private var isMarket: Bool { marketSports.contains(fixture.sport) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Category icon chip
            HStack(spacing: 8) {
                CategoryBadge(sport: fixture.sport == "For You"
                              ? (fyIcon[fixture.id] ?? "Football")
                              : fixture.sport,
                              colorHex: fixture.colorHex)
                Spacer()
                Text(fixture.market)
                    .font(zalando(.bold, 11))
                    .kerning(1)
                    .textCase(.uppercase)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
            // Chips are labels, not reading text: cap them before they break.
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.bottom, 14)

            // Just the match and kickoff here. The price history is a tap
            // away, which leaves the card to the bet and what it returns.
            PmHistoryPanel(fixtureId: fixture.id, showsChart: false)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.bottom, 10)

            Button { showingInfo = true } label: {
                Label("Odds history", systemImage: "chart.line.uptrend.xyaxis")
                    .font(zalando(.bold, 12))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    // A 44pt target around the smaller capsule.
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SquishButtonStyle())
            .foregroundStyle(Color.primary)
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

            if isMarket {
                // A pill per runner, as on the web's market cards.
                HStack(spacing: 10) {
                    ForEach(fixture.selections, id: \.name) { sel in
                        BetButton(fixture: fixture, sel: sel, state: state, style: .pill)
                    }
                }
                .padding(.bottom, 14)
            }

            Spacer(minLength: 8)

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
        .sheet(isPresented: $showingInfo) { infoSheet }
    }

    private var infoSheet: some View {
        NavigationStack {
            ScrollView {
                PmHistoryPanel(fixtureId: fixture.id)
                    .padding(24)
            }
            .navigationTitle("Odds history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingInfo = false }
                        .tint(Brand.winGreen)
                }
            }
        }
        .presentationDetents([.medium, .large])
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
            if !isMarket, let sel = headline.selection {
                BetButton(fixture: fixture, sel: sel, state: state, style: .tiktok)
                    .frame(width: 56)
            }
            RailLabel(systemImage: "heart", caption: "\(fixture.likes)")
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

    private var headline: (selection: Sel?, text: String) {
        let i = min(fixture.target, fixture.selections.count - 1)
        return (fixture.selections[i], fixture.match)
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
            } else if marketSports.contains(sport) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 10, weight: .bold))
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
