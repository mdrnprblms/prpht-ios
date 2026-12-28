//
//  FixturesTimelineNodes.swift
//  prpht
//
//  Orb nodes, avatar rings, and the expanded fixture card (copy bet, watch
//  party, add to calendar).
//

import SwiftUI
import EventKit

// MARK: - Orb node

struct FixtureOrbNode: View {
    let cluster: FixtureCluster
    let isNext: Bool
    let party: WatchParty?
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
                        Text("Watch party").font(zalando(.bold, 9))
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
    let party: WatchParty?
    @ObservedObject var state: AppState
    let organise: () -> Void
    let toggleGoing: () -> Void
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var calendarToast: String? = nil
    /// Same story as the friends list: a NavigationLink here had no navigation
    /// container to push into, so the group chat row was inert.
    @State private var openConvo: Conversation? = nil

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture(perform: close)

            if let convo = openConvo {
                ThreadPane(convo: convo, state: state) { openConvo = nil }
                    .zIndex(2)
                    .transition(.move(edge: .trailing))
            }

            VStack(alignment: .leading, spacing: 12) {
                headerRow
                Text(cluster.match).font(zalando(.heavy, 17))
                watchPartySection
                betsSection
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

    @ViewBuilder
    private var watchPartySection: some View {
        if let p = party {
            VStack(alignment: .leading, spacing: 6) {
                Text("WATCH PARTY")
                    .font(zalando(.bold, 9)).kerning(1.2)
                    .foregroundStyle(Brand.textBrand)
                Text(p.venue).font(zalando(.bold, 14))
                Text("\(p.when) · \(p.going.count) going")
                    .font(zalando(.regular, 11)).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button(action: toggleGoing) {
                        Text(p.going.contains("You") ? "You're going" : "I'm in")
                            .font(zalando(.bold, 11))
                            .foregroundStyle(p.going.contains("You") ? Color.primary : Brand.onAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .fill(p.going.contains("You") ? Color.primary.opacity(0.12) : Brand.accent(scheme)))
                    }
                    .buttonStyle(SquishButtonStyle())
                    Button {
                        openConvo = state.conversations
                            .first { $0.id == "wp-\(cluster.id)" }
                    } label: {
                        Text("Group chat")
                            .font(zalando(.bold, 11))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .overlay(RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.primary.opacity(0.15)))
                    }
                    .buttonStyle(SquishButtonStyle())
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(Brand.accent(scheme).opacity(0.08)))
        } else {
            Button(action: organise) {
                Text("Organise watch party")
                    .font(zalando(.bold, 12))
                    .foregroundStyle(Brand.textBrand)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Brand.whiteGrape))
            }
            .buttonStyle(SquishButtonStyle())
        }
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
            VStack(alignment: .leading, spacing: 1) {
                Text("\(b.who) · \(b.selection)")
                    .font(zalando(.bold, 11)).lineLimit(1)
                Text(b.line)
                    .font(zalando(.regular, 10)).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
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

    private func copyBet(_ b: FriendBet) {
        let fx = state.fixture(id: b.matchId)
        let sel = fx?.selections.first { $0.name == b.selection }
            ?? Sel(name: b.selection, odds: b.odds, line: b.line)
        withAnimation { state.placeBet(fixtureId: b.matchId, sel: sel) }
        state.showToast("Copied \(b.who)'s bet")
    }

    // MARK: Calendar (iOS enhancement)

    private var calendarButton: some View {
        Button {
            addToCalendar()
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

    private func addToCalendar() {
        let store = EKEventStore()
        if #available(iOS 17.0, *) {
            store.requestFullAccessToEvents { granted, _ in
                self.finishCalendarRequest(granted: granted, store: store)
            }
        } else {
            store.requestAccess(to: .event) { granted, _ in
                self.finishCalendarRequest(granted: granted, store: store)
            }
        }
    }

    private func finishCalendarRequest(granted: Bool, store: EKEventStore) {
        DispatchQueue.main.async {
            guard granted else {
                state.showToast("Calendar access denied")
                return
            }
            let event = EKEvent(eventStore: store)
            event.title = "\(cluster.match)\(party != nil ? " — watch party" : "")"
            event.startDate = KickoffParser.date(from: cluster.info.time) ?? Date().addingTimeInterval(3600)
            event.endDate = event.startDate.addingTimeInterval(2 * 3600)
            event.calendar = store.defaultCalendarForNewEvents
            do {
                try store.save(event, span: .thisEvent)
                state.showToast("Added to calendar")
            } catch {
                state.showToast("Couldn't save event")
            }
        }
    }
}

// Parses kickoff strings like "17:30 - Sat 26 Jul" or "16:00 - Tomorrow".
enum KickoffParser {
    /// Kickoff labels mix relative days ("Today", "Tonight", "Tomorrow") with
    /// fixed ones ("Sat 26 Jul") written when the web demo was built. Read
    /// literally the fixed ones have since fallen into the past, which ran the
    /// timeline backwards — July fixtures below tonight's. The named dates are
    /// re-anchored as a block instead: the earliest in the data becomes the day
    /// after tomorrow and the rest keep their original spacing, which is the
    /// schedule the demo was written to show.
    private static let namedAnchorDays = 2

    /// Absolute kickoff, re-anchored. nil when the label parses as neither a
    /// relative day nor a date.
    static func date(from s: String) -> Date? {
        // Fixtures from the server carry a full timestamp.
        if let exact = serverDate(s) { return exact }
        guard let (h, m, rest) = split(s) else { return nil }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func clock(_ day: Date) -> Date? {
            cal.date(bySettingHour: h, minute: m, second: 0, of: day)
        }

        let label = rest.lowercased()
        if label.contains("today") || label.contains("tonight") { return clock(today) }
        if label.contains("tomorrow") {
            return cal.date(byAdding: .day, value: 1, to: today).flatMap(clock)
        }
        guard let raw = namedDate(rest), let earliest = earliestNamed,
              let offset = cal.dateComponents([.day], from: earliest, to: raw).day,
              let day = cal.date(byAdding: .day, value: namedAnchorDays + offset, to: today)
        else { return nil }
        return clock(day)
    }

    /// Kickoff as the map shows it: clock time plus the re-anchored day, so an
    /// orb never contradicts the date rule ruled underneath it. Falls back to
    /// the raw label when the string parses as neither.
    static func label(from s: String) -> String {
        guard let day = date(from: s) else { return s }
        let cal = Calendar.current
        let clock = String(format: "%02d:%02d", cal.component(.hour, from: day),
                           cal.component(.minute, from: day))
        if cal.isDateInToday(day) {
            // Keep the demo's own word for a late kickoff today.
            return s.lowercased().contains("tonight") ? "\(clock) - Tonight" : "\(clock) - Today"
        }
        if cal.isDateInTomorrow(day) { return "\(clock) - Tomorrow" }
        return "\(clock) - \(dayStamp.string(from: day))"
    }

    private static let dayStamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEE d MMM"
        return f
    }()

    /// Sort key with a single fallback for both operands — mixing .distantPast
    /// and .distantFuture in the comparator is not a valid ordering and shuffled
    /// the unparseable rows to the front.
    static func sortKey(from s: String) -> TimeInterval {
        date(from: s)?.timeIntervalSinceReferenceDate ?? .greatestFiniteMagnitude
    }

    /// "HH:mm - <day>"
    private static func split(_ s: String) -> (h: Int, m: Int, rest: String)? {
        let parts = s.components(separatedBy: " - ")
        guard parts.count == 2 else { return nil }
        let hm = parts[0].components(separatedBy: ":")
        guard hm.count == 2, let h = Int(hm[0]), let m = Int(hm[1]) else { return nil }
        return (h, m, parts[1])
    }

    /// Raw "EEE d MMM" parse. The year is whatever the formatter defaults to;
    /// these dates are only ever compared against each other.
    private static func namedDate(_ rest: String) -> Date? {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_GB")
        df.dateFormat = "EEE d MMM"
        return df.date(from: rest.trimmingCharacters(in: .whitespaces))
    }

    /// Earliest named date across the whole card, the anchor everything else
    /// is measured from.
    private static let earliestNamed: Date? = {
        demoFixtures.compactMap { fx -> Date? in
            guard let (_, _, rest) = split(fx.time) else { return nil }
            let label = rest.lowercased()
            guard !label.contains("today"), !label.contains("tonight"),
                  !label.contains("tomorrow") else { return nil }
            return namedDate(rest)
        }.min()
    }()
}
