//
//  QuickGames.swift
//  prpht
//
//  One of the six quick games, being played. A port of the web app's quick.js.
//

import SwiftUI

private func scoreText(_ game: String, _ score: Double?, _ state: QuickGame.State?) -> String {
    guard let score else { return "—" }
    let n = Int(score.rounded())
    switch game {
    case "hilo": return "\(n) in a row"
    case "dice": return n > 100 ? "Three \(n - 100)s" : "\(n)"
    case "brag":
        let hands = ["", "High card", "Pair", "Flush", "Run", "Running flush", "Prial"]
        let i = n / 1_000_000
        return hands.indices.contains(i) ? hands[i] : "—"
    case "mines": return state?.hit != nil ? "Hit a mine" : "\(n) safe"
    case "closest":
        if n <= -1_000_000_000 { return "No answer" }
        return n == 0 ? "Spot on" : "Out by \((-n).formatted())"
    default: return "\(-n) ms"
    }
}

@MainActor
struct QuickBoard: View {
    @ObservedObject var state: AppState
    let id: Int
    @StateObject private var turn = Turn()
    @State private var picks: Set<Int> = []

    private var game: QuickGame? { state.quickGames.first { $0.id == id } }

    var body: some View {
        if let g = game {
            VStack(spacing: 14) {
                RulesText(text: "\(pounds(g.stake)) each · winner takes \(pounds(g.stake * 2))")
                ScorePanel(mine: scoreText(g.game, g.score, g.state), name: g.withName,
                           theirs: theirs(g), result: g.result)
                Verdict(text: g.statusLine, good: g.result == "won" ? true : g.result == "lost" ? false : nil)
                board(g)
                FaultText(text: turn.note)
                after(g)
            }
        } else {
            ProgressView().task { try? await state.loadGames() }
        }
    }

    private func theirs(_ g: QuickGame) -> String {
        if !g.isOpen { return scoreText(g.game, g.theirScore, g.theirState) }
        return g.theirDone == true ? "Played" : "—"
    }

    @ViewBuilder
    private func board(_ g: QuickGame) -> some View {
        let mine = g.status == "active" && g.myTurn == true
        if g.status == "invited" {
            InviteButtons(state: state, contest: g, turn: turn)
        } else if let s = g.state {
            switch g.game {
            case "hilo": hilo(g, s, mine)
            case "dice": dice(g, s, mine)
            case "brag": brag(g, s, mine)
            case "mines": MineField(state: s, mine: mine && !turn.busy, open: { play("open", value: $0) },
                                    stop: { play("stop") })
            case "closest": ClosestBoard(game: g, state: s, mine: mine, busy: turn.busy) { play("guess", value: $0) }
            default: ReactionPad(times: s.times ?? [], mine: mine, busy: turn.busy) { play("tap", value: $0) }
            }
        } else if mine {
            RulesText(text: GameKind(rawValue: g.game)?.rules ?? "")
            GameButton(title: "Start my turn", disabled: turn.busy) { play("start") }
        }
        if !g.isOpen, let t = g.theirState {
            if g.game == "dice", let d = t.dice {
                SectionTitle(text: "\(g.withName) had")
                HStack { ForEach(Array(d.enumerated()), id: \.offset) { DieFace(value: $0.element) } }
            }
            if g.game == "brag", let c = t.cards {
                SectionTitle(text: "\(g.withName) had")
                CardRow(cards: c.map { $0 })
            }
        }
    }

    private func hilo(_ g: QuickGame, _ s: QuickGame.State, _ mine: Bool) -> some View {
        let cards = s.cards ?? []
        return VStack(spacing: 10) {
            CardRow(cards: cards.suffix(4).map { $0 })
            Verdict(text: "\(s.streak ?? 0) in a row")
            if s.out == true { RulesText(text: "That one ended it.") }
            if mine, let last = cards.last {
                HStack(spacing: 10) {
                    GameButton(title: "Higher ↑", disabled: turn.busy) { play("higher") }
                    GameButton(title: "Lower ↓", secondary: true, disabled: turn.busy) { play("lower") }
                }
                RulesText(text: "Is the next card higher or lower than the \(CardFace.rank(last))?")
            }
        }
    }

    private func dice(_ g: QuickGame, _ s: QuickGame.State, _ mine: Bool) -> some View {
        VStack(spacing: 10) {
            DiceTray(dice: s.dice ?? [], keep: $picks, choosing: mine && !turn.busy)
            if mine {
                RulesText(text: "Tap the dice you want to roll again.")
                HStack(spacing: 10) {
                    GameButton(title: "Keep these", secondary: true, disabled: turn.busy) { play("keep") }
                    GameButton(title: "Roll \(picks.isEmpty ? "" : "\(picks.count) ")again",
                               disabled: turn.busy || picks.isEmpty) { play("roll") }
                }
            }
        }
    }

    private func brag(_ g: QuickGame, _ s: QuickGame.State, _ mine: Bool) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Array((s.cards ?? []).enumerated()), id: \.offset) { i, card in
                    Button {
                        if picks.remove(i) == nil { picks.insert(i) }
                        Haptic.tap()
                    } label: {
                        CardFaceView(card: card, chosen: picks.contains(i), width: 72)
                    }
                    .buttonStyle(.plain)
                    .disabled(!mine || turn.busy)
                }
            }
            if mine {
                RulesText(text: "Tap the cards you want to swap.")
                HStack(spacing: 10) {
                    GameButton(title: "Stick", secondary: true, disabled: turn.busy) { play("stick") }
                    GameButton(title: "Swap \(picks.isEmpty ? "" : "\(picks.count)")",
                               disabled: turn.busy || picks.isEmpty) { play("swap") }
                }
            }
        }
    }

    @ViewBuilder
    private func after(_ g: QuickGame) -> some View {
        if !g.isOpen, let kind = GameKind(rawValue: g.game) {
            if g.solo == true {
                if kind.solo {
                    GameButton(title: "Play again · \(pounds(g.stake))", disabled: turn.busy) {
                        turn.run { state.gameRoute = try await state.startSolo(kind, stake: g.stake) }
                    }
                }
            } else if let friend = g.with, state.inbox.friends.contains(where: { $0.id == friend }) {
                GameButton(title: "Rematch · \(pounds(g.stake))", secondary: true, disabled: turn.busy) {
                    turn.run { state.gameRoute = try await state.challenge(friend, to: kind, stake: g.stake) }
                }
            }
        }
    }

    private func play(_ action: String, value: Int? = nil) {
        guard let g = game else { return }
        let chosen: [Int]? = action == "roll" || action == "swap" ? picks.sorted() : nil
        turn.run {
            let v = try await state.api.ask("quick_play", ["p_id": g.id, "p_action": action, "p_value": value,
                                                           "p_picks": chosen, "p_step": g.step], as: QuickGame.self)
            picks = []
            state.put(v)
            Haptic.tap()
            if v.status != "active" {
                Haptic.result(won: v.result == "won")
                try await state.refreshAccount()
            }
        }
    }
}

// MARK: - Mines

@MainActor
private struct MineField: View {
    let state: QuickGame.State
    let mine: Bool
    let open: (Int) -> Void
    let stop: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let opened = state.open ?? []
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(0..<25, id: \.self) { tile($0, opened: opened) }
            }
            if mine {
                GameButton(title: opened.isEmpty ? "Open a tile first" : "Stop and keep \(opened.count)",
                           disabled: opened.isEmpty, action: stop)
            }
        }
    }

    private func tile(_ i: Int, opened: [Int]) -> some View {
        let safe = opened.contains(i)
        let bomb = state.mines?.contains(i) == true
        return Button { open(i) } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(safe ? Brand.accent(scheme) : state.hit == i ? Color.red : Color.primary.opacity(0.09))
                if safe {
                    Image(systemName: "checkmark").foregroundStyle(Brand.onAccent)
                } else if bomb {
                    Image(systemName: "burst.fill").foregroundStyle(state.hit == i ? Color.white : .red)
                }
            }
            .aspectRatio(1, contentMode: .fit)
        }
        .buttonStyle(.plain)
        .disabled(!mine || safe)
        .accessibilityLabel("Tile \(i + 1)\(safe ? ", safe" : bomb ? ", mine" : "")")
    }
}

// MARK: - Closest Call

@MainActor
private struct ClosestBoard: View {
    let game: QuickGame
    let state: QuickGame.State
    let mine: Bool
    let busy: Bool
    let guess: (Int) -> Void
    @State private var typed = ""
    @State private var left = 30
    @State private var sent = false

    private var number: Int? {
        Int(typed.filter(\.isNumber).prefix(9))
    }

    var body: some View {
        VStack(spacing: 10) {
            Text(state.question ?? "")
                .font(zalando(.bold, 17))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if mine {
                Verdict(text: left > 0 ? "\(left)s" : "Time’s up")
                TextField("Your number", text: $typed)
                    .keyboardType(.numberPad)
                    .font(zalando(.bold, 20))
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.07)))
                GameButton(title: "Lock it in", disabled: busy || number == nil) {
                    if let number { guess(number) }
                }
            } else {
                Verdict(text: state.guess.map { $0.formatted() } ?? "No answer")
                RulesText(text: state.answer.map { "The answer: \($0.formatted())" }
                            ?? "The answer shows when you have both played.")
            }
        }
        .task(id: mine) { await count() }
    }

    /// The clock runs from when the server showed the question.
    private func count() async {
        let from = state.asked.map { min(Date(), Date(timeIntervalSince1970: $0)) } ?? Date()
        while mine && !Task.isCancelled {
            let gone = Date().timeIntervalSince(from)
            left = max(0, Int((30 - gone).rounded(.up)))
            // whatever is typed goes in; with nothing typed, wait until the server will call it late
            if gone >= 30 && !sent && !busy {
                if let number { sent = true; guess(number) }
                else if gone > 41 { sent = true; guess(0) }
            }
            await pause(0.25)
        }
    }
}

// MARK: - Reaction Duel

@MainActor
private struct ReactionPad: View {
    let times: [Int]
    let mine: Bool
    let busy: Bool
    let tap: (Int) -> Void

    private enum Phase { case idle, wait, go }
    @State private var phase = Phase.idle
    @State private var green = Date()
    @State private var arming: Task<Void, Never>? = nil
    /// So one touch counts once, on the way down.
    @State private var down = false

    var body: some View {
        VStack(spacing: 10) {
            if mine {
                Text(phase == .wait ? "Wait for green…" : phase == .go ? "Tap!" : "Tap to start go \(times.count + 1) of 5")
                    .font(zalando(.black, 20))
                    .foregroundStyle(phase == .idle ? Color.primary : .white)
                    .frame(maxWidth: .infinity, minHeight: 220)
                    .background(RoundedRectangle(cornerRadius: 20)
                        .fill(phase == .go ? Color(hex: 0x1F9D55) : phase == .wait ? Color(hex: 0xB4322F)
                              : Color.primary.opacity(0.09)))
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if !down { down = true; touch() }
                        }
                        .onEnded { _ in down = false })
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { touch() }
            }
            HStack(spacing: 8) {
                ForEach(Array(times.enumerated()), id: \.offset) { _, t in
                    Text(t >= 1000 ? "Early" : "\(t) ms")
                        .font(zalando(.semibold, 11))
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
            }
        }
        .onDisappear { arming?.cancel() }
    }

    private func touch() {
        guard !busy else { return }
        if phase == .idle {
            phase = .wait
            arming = Task {
                await pause(Double.random(in: 1.5...4))
                guard !Task.isCancelled else { return }
                green = Date()
                phase = .go
            }
            return
        }
        let ms = phase == .go ? min(3000, max(100, Int((Date().timeIntervalSince(green) * 1000).rounded()))) : 1000
        arming?.cancel()
        phase = .idle
        tap(ms)
    }
}
