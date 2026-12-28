//
//  MatchBoard.swift
//  prpht
//
//  Blackjack, farkle and liar's dice against a friend. A port of the web app's
//  server-social.js and liars.js.
//

import SwiftUI

@MainActor
struct MatchBoard: View {
    @ObservedObject var state: AppState
    let id: Int
    @StateObject private var turn = Turn()
    @State private var keep: Set<Int> = []
    // liar's dice: the bid being put together, and the move it was for
    @State private var quantity = 2
    @State private var face = 2
    @State private var bidStep = -1

    private var match: ServerMatch? { state.inbox.matches?.first { $0.id == id } }

    var body: some View {
        if let m = match {
            VStack(spacing: 14) {
                RulesText(text: "\(length(m)) · \(pounds(m.stake)) each · pot \(pounds(m.stake * 2))")
                ScorePanel(mine: myFigure(m), name: m.withName, theirs: theirFigure(m), result: m.result)
                Verdict(text: m.statusLine, good: m.result == "won" ? true : m.result == "lost" ? false : nil)
                if m.status == "invited" {
                    InviteButtons(state: state, contest: m, turn: turn)
                } else if m.game == "liars" {
                    liars(m)
                } else if m.game == "blackjack" {
                    blackjack(m)
                } else {
                    farkle(m)
                }
                FaultText(text: turn.note)
                rematch(m)
            }
        } else {
            ProgressView().task { try? await state.loadInbox() }
        }
    }

    private func isLong(_ m: ServerMatch) -> Bool { (m.target ?? 0) > 0 && m.game != "liars" }

    private func length(_ m: ServerMatch) -> String {
        let t = m.target ?? 0
        switch m.game {
        case "liars": return t == 0 ? "One round" : "Lose all five"
        case "farkle": return t == 0 ? "One turn each" : "To \(t.formatted())"
        default: return t == 0 ? "One hand" : "First to \(t)"
        }
    }

    private func scoreText(_ m: ServerMatch, _ score: Double?) -> String {
        guard let score else { return "—" }
        let n = Int(score)
        if m.game == "blackjack" { return n == 0 ? "Bust" : "\(n)" }
        return n.formatted()
    }

    private func myFigure(_ m: ServerMatch) -> String {
        if m.game == "liars" { return "\(m.total ?? 0) dice" }
        return isLong(m) ? (m.total ?? 0).formatted() : scoreText(m, m.score)
    }

    private func theirFigure(_ m: ServerMatch) -> String {
        if m.game == "liars" { return "\(m.theirTotal ?? 0) dice" }
        if isLong(m) { return (m.theirTotal ?? 0).formatted() }
        if !m.isOpen { return scoreText(m, m.theirScore) }
        return m.theirDone == true ? "Played" : "—"
    }

    // MARK: Blackjack

    @ViewBuilder
    private func blackjack(_ m: ServerMatch) -> some View {
        if let last = m.last, let theirs = last.theirs, m.cards == nil {
            VStack(spacing: 6) {
                RulesText(text: "Last hand: " + (last.result == "won" ? "yours" : last.result == "lost" ? "theirs" : "a tie"))
                if let mine = last.mine { CardRow(cards: mine.cards.map { $0 }) }
                RulesText(text: "\(m.withName) had")
                CardRow(cards: theirs.cards.map { $0 })
            }
        }
        if let cards = m.theirCards, !m.isOpen {
            SectionTitle(text: "\(m.withName) had")
            CardRow(cards: cards.map { $0 })
        }
        if let cards = m.cards {
            SectionTitle(text: "Your hand · \(CardFace.total(cards))")
            CardRow(cards: cards.map { $0 })
        }
        if m.status == "active" && m.waitingOnMe {
            if m.cards == nil {
                GameButton(title: "Deal my hand", disabled: turn.busy) { move(m, "start") }
            } else {
                HStack(spacing: 10) {
                    GameButton(title: "Hit", disabled: turn.busy) { move(m, "hit") }
                    GameButton(title: "Stand", secondary: true, disabled: turn.busy) { move(m, "stand") }
                }
            }
        }
    }

    // MARK: Farkle

    @ViewBuilder
    private func farkle(_ m: ServerMatch) -> some View {
        let dice = m.dice ?? []
        let mine = m.status == "active" && m.waitingOnMe
        if isLong(m), let last = m.last {
            VStack(spacing: 6) {
                let who = last.mine?.flag == true ? "You" : m.withName
                RulesText(text: (last.points ?? 0) > 0 ? "\(who) banked \((last.points ?? 0).formatted())"
                                                        : "\(who) farkled")
                if let thrown = last.dice {
                    HStack(spacing: 6) {
                        ForEach(Array(thrown.enumerated()), id: \.offset) { DieFace(value: $0.element, size: 30) }
                    }
                }
            }
        }
        if !dice.isEmpty && m.isOpen {
            Text("Set aside \((m.setAside ?? 0).formatted())").font(zalando(.semibold, 13))
            DiceTray(dice: dice, keep: $keep, choosing: mine && !turn.busy && m.score == nil)
        }
        if mine {
            if m.started != true || dice.isEmpty {
                GameButton(title: "Throw", disabled: turn.busy) { move(m, "start") }
            } else {
                let kept = FarkleScore.of(keep.filter { dice.indices.contains($0) }.map { dice[$0] })
                HStack(spacing: 10) {
                    GameButton(title: "Keep and throw", disabled: turn.busy || kept == nil) { move(m, "keep") }
                    GameButton(title: kept.map { "Bank \(((m.setAside ?? 0) + $0).formatted())" } ?? "Bank",
                               secondary: true, disabled: turn.busy || kept == nil) { move(m, "bank") }
                }
            }
        }
    }

    private func move(_ m: ServerMatch, _ action: String) {
        let chosen: [Int]? = action == "keep" || action == "bank" ? keep.sorted() : nil
        turn.run {
            let v = try await state.api.ask("match_play", ["p_id": m.id, "p_action": action, "p_keep": chosen,
                                                           "p_step": m.step ?? 0], as: ServerMatch.self)
            keep = []
            state.put(v)
            Haptic.tap()
            try await finished(v)
        }
    }

    private func finished(_ v: ServerMatch) async throws {
        guard v.status != "active" else { return }
        Haptic.result(won: v.result == "won")
        try await state.refreshAccount()
    }

    // MARK: Liar's dice

    @ViewBuilder
    private func liars(_ m: ServerMatch) -> some View {
        if let last = m.last, m.bid == nil, let q = last.q, let f = last.f {
            reveal(m, last, q: q, f: f)
        }
        if m.status == "active" {
            let most = (m.dice?.count ?? 0) + (m.theirTotal ?? 0)
            SectionTitle(text: m.withName)
            HStack(spacing: 8) {
                ForEach(0..<(m.theirTotal ?? 0), id: \.self) { _ in
                    Text("?")
                        .font(zalando(.black, 16))
                        .frame(width: 40, height: 40)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.1)))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(m.theirTotal ?? 0) hidden dice")
            Verdict(text: m.bid.map { "\($0.mine ? "You" : m.withName) bid \(many($0.q, $0.f))" }
                        ?? (m.myTurn == true ? "Your bid opens the round" : "Waiting for \(m.withName) to open"))
            SectionTitle(text: "Your dice")
            HStack(spacing: 8) {
                ForEach(Array((m.dice ?? []).enumerated()), id: \.offset) { DieFace(value: $0.element) }
            }
            if m.myTurn == true {
                bidder(m, most: most)
                    .task(id: m.step ?? 0) { suggest(m, most: most) }
            }
            RulesText(text: "Bids count every die on the table, yours and theirs. Ones are wild.")
        }
    }

    private func many(_ q: Int, _ f: Int) -> String { "\(q) × \(f)\(q == 1 ? "" : "s")" }

    private func reveal(_ m: ServerMatch, _ last: ServerMatch.Last, q: Int, f: Int) -> some View {
        let caller = last.iCalled == true ? "You" : m.withName
        let loser = last.iLost == true ? "you" : m.withName
        let count = last.count ?? 0
        return VStack(spacing: 8) {
            RulesText(text: "\(caller) called liar on \(many(q, f)). There \(count == 1 ? "was" : "were") \(count), so \(loser) lost\((m.target ?? 0) > 0 ? " a die" : "").")
            RulesText(text: "You")
            faces(last.mine?.dice ?? [], wanted: f)
            RulesText(text: m.withName)
            faces(last.theirs?.dice ?? [], wanted: f)
        }
    }

    private func faces(_ dice: [Int], wanted: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(dice.enumerated()), id: \.offset) {
                DieFace(value: $0.element, size: 32, faded: $0.element != wanted && $0.element != 1)
            }
        }
    }

    /// The smallest raise is offered until the player picks something else.
    private func suggest(_ m: ServerMatch, most: Int) {
        guard bidStep != m.step ?? 0 else { return }
        bidStep = m.step ?? 0
        if let b = m.bid {
            if b.f < 6 { quantity = b.q; face = b.f + 1 } else { quantity = min(b.q + 1, most); face = 2 }
        } else {
            quantity = 2
            face = 2
        }
    }

    private func bidder(_ m: ServerMatch, most: Int) -> some View {
        let higher = m.bid.map { quantity > $0.q || (quantity == $0.q && face > $0.f) } ?? true
        return VStack(spacing: 10) {
            Stepper(value: $quantity, in: max(1, m.bid?.q ?? 1)...max(1, most, m.bid?.q ?? 1)) {
                Text("\(quantity) dice").font(zalando(.bold, 15))
            }
            HStack(spacing: 8) {
                ForEach(2...6, id: \.self) { n in
                    Button { face = n } label: { DieFace(value: n, size: 40, chosen: face == n) }
                        .buttonStyle(.plain)
                }
            }
            HStack(spacing: 10) {
                GameButton(title: "Bid \(many(quantity, face))", disabled: turn.busy || !higher) {
                    call(m, q: quantity, f: face)
                }
                if m.bid != nil {
                    GameButton(title: "Liar!", secondary: true, disabled: turn.busy) { call(m, q: nil, f: nil) }
                }
            }
        }
    }

    private func call(_ m: ServerMatch, q: Int?, f: Int?) {
        turn.run {
            let v = try await state.api.ask("liar_play", ["p_id": m.id, "p_q": q, "p_f": f, "p_step": m.step ?? 0],
                                            as: ServerMatch.self)
            state.put(v)
            Haptic.tap()
            try await finished(v)
        }
    }

    @ViewBuilder
    private func rematch(_ m: ServerMatch) -> some View {
        if !m.isOpen, let friend = m.with, let kind = GameKind(rawValue: m.game),
           state.inbox.friends.contains(where: { $0.id == friend }) {
            GameButton(title: "Rematch · \(pounds(m.stake))", secondary: true, disabled: turn.busy) {
                turn.run {
                    state.gameRoute = try await state.challenge(friend, to: kind, stake: m.stake,
                                                                target: m.target ?? 0)
                }
            }
        }
    }
}
