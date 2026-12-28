//
//  AppState.swift
//  prpht
//
//  Central observable state: fixtures, bet slip and account from the server.
//  Friends, group bets and games still run on the built-in demo data.
//

import Foundation
import SwiftUI

// MARK: - Odds

func fractionalOdds(_ decimal: Double) -> String {
    let profit = decimal - 1
    guard profit > 0 else { return "1/1" }
    var n = Int((profit * 100).rounded()), d = 100
    func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
    let cd = gcd(max(n, 1), d)
    return "\(n / cd)/\(d / cd)"
}

// MARK: - Bet slip

struct SlipBet: Identifiable, Equatable {
    let id: String
    let matchId: String
    let selection: String
    let match: String
    let odds: Double
    /// nil until chosen: a lone bet is then £1, and in an accumulator it is left out.
    var stake: Double? = nil
}

struct HistoryEntry: Identifiable {
    let id = UUID()
    let label: String
    let match: String
    let odds: Double
    let stake: Double
    let won: Bool
    let returns: Double
    let type: String
    let when: Date
}

enum FeedPage: Int, CaseIterable {
    case forYou = 0, betslip, fixtures, friends

    var label: String {
        switch self {
        case .forYou:   return "For You"
        case .betslip:  return "Bet slip"
        case .fixtures: return "Fixtures"
        case .friends:  return "Friends"
        }
    }
}

// MARK: - Group bets (sweepstakes)

struct NewGroupBetDraft {
    var name = ""
    var customMode = false
    var customQuestion = ""
    var customResponses: [String] = []
    var selectedEvent = 0
    var invitedFriends: Set<String> = []
    var phoneNumbers: [String] = []
    /// Copy of a clip picked from the photo library, in the temp directory.
    var videoURL: URL? = nil
}

// MARK: - App state

@MainActor
final class AppState: ObservableObject {
    // Feed
    @Published var currentSport = "For You"
    @Published private(set) var feed: [Fixture] = []
    @Published private(set) var sports: [String] = []
    @Published private(set) var loadingBoard = true
    @Published var page: FeedPage = .forYou
    /// Sportsbook board, derived from `feed` once per load.
    @Published private(set) var board: [SportGroup] = []
    /// Colour of the card currently in view on For You. The ambient blob field
    /// eases toward it; nil before the feed has laid out.
    @Published var focusColorHex: String? = nil

    // Bet slip
    @Published var bets: [SlipBet] = []
    @Published var accaStake: Double? = nil
    @Published var slipExpanded = false
    @Published var placing = false
    @Published var toast: String? = nil

    // Account
    @Published private(set) var account: MyAccount
    @Published private(set) var placedBets: [MyBet] = []
    @Published private(set) var record: MyRecord? = nil
    @Published var balance: Double
    /// Rounds of the games that still run on the phone alone.
    @Published var betHistory: [HistoryEntry] = []

    // Social
    @Published var conversations: [Conversation] = conversationsData

    // MARK: Head-to-head games (see HeadToHead.swift)

    /// Challenges played against a friend, newest first.
    @Published var matches: [GameMatch] = []
    /// The match currently open in the head-to-head sheet.
    @Published var openMatch: GameMatch?
    /// Drives the "pick a friend" panel.
    @Published var showChallengePicker = false
    /// Game the panel opens on, when it was reached from a game card. nil when
    /// reached from Messages, where the game is picked in the panel too.
    @Published var invitingGame: MiniGame?
    @Published var sweepstakes: [Sweepstake] = sweepstakesSeed
    @Published var joinedSweeps: Set<String> = []
    @Published var sweepPicks: [String: String] = [:]   // sweepId -> runner

    // New group bet sheet
    @Published var showNewGroupBet = false
    /// Clips attached to group bets, by sweep id. Kept here rather than on
    /// Sweepstake, which lives in the generated DemoData.
    @Published var sweepVideos: [String: URL] = [:]
    @Published var newBet = NewGroupBetDraft()

    private var toastTask: Task<Void, Never>? = nil
    private let api = API.shared
    private let onSignedOut: () -> Void
    /// Reused while the same slip is being retried, so it cannot charge twice.
    private var slipKey: (slip: String, key: String)? = nil

    /// The slip bar rides above the nav on the Bet slip page only.
    var slipBarVisible: Bool { page == .betslip && !bets.isEmpty }

    init(account: MyAccount, onSignedOut: @escaping () -> Void) {
        self.account = account
        self.balance = Double(account.balance) / 100
        self.onSignedOut = onSignedOut
    }

    /// A signed-out stand-in with £10, for screen previews only.
    convenience init() {
        self.init(account: MyAccount(username: "preview", displayName: "Preview", joined: "",
                                     suspended: false, admin: false, balance: 1000, history: []),
                  onSignedOut: {})
    }

    // MARK: Loading

    /// On opening, and each time the app is returned to.
    func refresh() async {
        do {
            async let fixtures: Void = loadBoard()
            try await refreshAccount()
            try await fixtures
        } catch {
            if api.session == nil { return onSignedOut() }
            showToast(explain(error))
        }
        loadingBoard = false
    }

    func refreshAccount() async throws {
        guard let mine = try await api.rpc("my_account", as: MyAccount?.self), !mine.suspended else {
            return await signOut()
        }
        account = mine
        balance = Double(mine.balance) / 100
        placedBets = try await api.rpc("my_bets")
        record = try? await api.rpc("my_record", as: MyRecord.self)
    }

    func loadBoard() async throws {
        let now = ISO8601DateFormatter().string(from: Date())
        let rows: [EventRow] = try await api.get(
            "events?select=id,title,home,away,commence_time,sports(title,sport),prices(selection,price)"
            + "&winner=is.null&voided=is.false&commence_time=gt.\(now)&order=commence_time")
        feed = rows.compactMap(liveFixture)
        var seen: [String] = []
        for f in feed where !seen.contains(f.sport) { seen.append(f.sport) }
        sports = seen
        board = sportsbookGroups(from: feed)
        if currentSport != "For You" && !seen.contains(currentSport) { currentSport = "For You" }
        // drop selections that have closed or changed price
        let live = Set(feed.flatMap { f in f.selections.map { "\(f.id):\($0.name):\($0.odds)" } })
        bets.removeAll { !live.contains("\($0.id):\($0.odds)") }
    }

    /// For You is everything, soonest first.
    func fixtures(for sport: String) -> [Fixture] {
        sport == "For You" ? Array(feed.prefix(30)) : feed.filter { $0.sport == sport }
    }

    func fixture(id: String) -> Fixture? {
        feed.first { $0.id == id }
    }

    // MARK: Signing out and the account

    func signOut() async {
        await api.signOut()
        onSignedOut()
    }

    func topUp() async {
        do {
            try await api.raw("refill")
            try await refreshAccount()
        } catch { showToast(explain(error)) }
    }

    func createInvite() async -> String? {
        do { return try await api.rpc("create_invite", as: String.self) }
        catch { showToast(explain(error)); return nil }
    }

    /// Everything held about this account, as a file to share.
    func exportData() async -> URL? {
        do {
            let data = try await api.raw("export_me")
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("prpht-my-data.json")
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            return file
        } catch { showToast(explain(error)); return nil }
    }

    /// The code goes to the signed-in address only.
    func emailDeletionCode() async -> Bool {
        do {
            try await api.emailCode(to: api.session?.email ?? "", create: false)
            return true
        } catch { showToast(explain(error)); return false }
    }

    func deleteAccount(code: String) async {
        do {
            try await api.verify(email: api.session?.email ?? "", code: code)
            try await api.raw("delete_me")
            api.forget()
            onSignedOut()
        } catch { showToast(explain(error)) }
    }

    // MARK: Toast

    func showToast(_ msg: String) {
        toast = msg
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_900_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: Bet slip

    func placeBet(fixtureId: String, sel: Sel) {
        if placing { return }
        guard let fx = fixture(id: fixtureId) else { showToast("Betting on that has closed"); return }
        let betId = "\(fixtureId):\(sel.name)"
        if bets.contains(where: { $0.id == betId }) {
            removeBet(id: betId)
            return
        }
        // One bet per match: replacing swaps the selection.
        bets.removeAll { $0.matchId == fixtureId }
        bets.append(SlipBet(id: betId, matchId: fixtureId, selection: sel.name,
                            match: fx.match, odds: sel.odds))
    }

    func isPlaced(fixtureId: String, selName: String) -> Bool {
        bets.contains { $0.id == "\(fixtureId):\(selName)" }
    }

    /// Snaps to the 5p grid. In an accumulator a single can be 0, which leaves it out.
    private func snapped(_ stake: Double) -> Double {
        min(1, max(hasAcca ? 0 : 0.05, (stake * 20).rounded() / 20))
    }

    func setStake(betId: String, _ stake: Double) {
        guard !placing, let i = bets.firstIndex(where: { $0.id == betId }) else { return }
        bets[i].stake = snapped(stake)
    }

    func setAccaStake(_ stake: Double) {
        guard !placing else { return }
        accaStake = snapped(stake)
    }

    func removeBet(id: String) {
        if placing { return }
        bets.removeAll { $0.id == id }
        if bets.isEmpty { accaStake = nil }
    }

    func clearSlip() {
        guard !placing else { return }
        bets = []
        accaStake = nil
        slipExpanded = false
    }

    // One selection is a single, £1 unless changed. With two or more the
    // accumulator takes the £1, and each single is only placed if given a stake.
    var hasAcca: Bool { bets.count > 1 }
    func single(_ bet: SlipBet) -> Double {
        if hasAcca { return bet.stake ?? 0 }
        let chosen = bet.stake ?? 0
        return chosen > 0 ? chosen : 1
    }
    var accaAmount: Double { hasAcca ? (accaStake ?? 1) : 0 }
    var accaOdds: Double { bets.reduce(1.0) { $0 * $1.odds } }
    var totalStake: Double {
        ((bets.reduce(0) { $0 + single($1) } + accaAmount) * 100).rounded() / 100
    }
    var totalReturns: Double {
        bets.reduce(0) { $0 + $1.odds * single($1) } + accaOdds * accaAmount
    }

    func placeSlip() async {
        guard !placing, !bets.isEmpty else { return }
        let pence = { (pounds: Double) in Int((pounds * 100).rounded()) }
        let singles: [[String: Any]] = bets.map {
            ["event": $0.matchId, "selection": $0.selection, "price": $0.odds, "stake": pence(single($0))]
        }
        let acca: Int? = pence(accaAmount) > 0 ? pence(accaAmount) : nil
        let count = bets.filter { pence(single($0)) > 0 }.count + (acca == nil ? 0 : 1)
        guard count > 0 else { showToast("Choose a stake first"); return }

        let slip = bets.map { "\($0.id):\($0.odds):\(pence(single($0)))" }.joined(separator: "|")
            + "|\(acca ?? 0)"
        if slipKey?.slip != slip { slipKey = (slip, UUID().uuidString) }

        placing = true
        do {
            try await api.sure("place_slip", ["p_singles": singles, "p_acca": acca, "p_key": slipKey?.key])
            slipKey = nil
            placing = false
            clearSlip()
            showToast(count > 1 ? "Bets placed" : acca == nil ? "Bet placed" : "Accumulator placed")
            try? await refreshAccount()
        } catch {
            placing = false
            let message = explain(error)
            showToast(message)
            if ["price", "closed", "offered"].contains(where: message.contains) {
                try? await loadBoard()
            }
        }
    }

    // MARK: Conversations

    /// Preview of a thread's last message. The bet flag is returned rather than
    /// baked into the string so the row can mark it with a symbol.
    func lastLine(_ c: Conversation) -> (text: String, isBet: Bool) {
        guard let m = c.msgs.last else { return ("", false) }
        return m.kindBet ? (m.line, true) : (m.text, false)
    }

    // MARK: Group bets

    func join(_ s: Sweepstake, pick runner: String) {
        guard !joined(s) else { return }
        joinedSweeps.insert(s.id)
        sweepPicks[s.id] = runner
        sweepstakes.appendTo(id: s.id) { $0.entrants.append(SweepEntrant(who: "You")) }
        showToast("You're in · \(runner)")
    }

    func joined(_ s: Sweepstake) -> Bool { joinedSweeps.contains(s.id) }

    func createGroupBet() {
        let runners = newBet.customMode
            ? newBet.customResponses
            : sweepEvents[newBet.selectedEvent].runners
        let event = newBet.customMode ? newBet.customQuestion : sweepEvents[newBet.selectedEvent].event
        let name = newBet.name.isEmpty ? event : newBet.name
        let id = "s\(UUID().uuidString.prefix(6))"
        var entrants = newBet.invitedFriends.map { SweepEntrant(who: $0) }
        entrants.append(SweepEntrant(who: "You"))
        sweepstakes.insert(Sweepstake(id: id, name: name, host: "You", event: event,
                                      runners: runners.isEmpty ? ["TBD"] : runners,
                                      entrants: entrants, status: "open"), at: 0)
        let count = newBet.invitedFriends.count + newBet.phoneNumbers.count
        let clip = newBet.videoURL
        if let clip { sweepVideos[id] = clip }
        newBet = NewGroupBetDraft()
        showNewGroupBet = false
        showToast("Group bet created · \(count) invited"
                  + (clip == nil ? "" : " · clip attached"))
    }
}

extension Array where Element == Sweepstake {
    subscript(id key: String) -> Sweepstake? {
        get { firstIndex(where: { $0.id == key }).map { self[$0] } }
    }
    mutating func appendTo(id key: String, _ mutate: (inout Sweepstake) -> Void) {
        if let i = firstIndex(where: { $0.id == key }) { mutate(&self[i]) }
    }
}
