//
//  HouseGames.swift
//  prpht
//
//  Coin flip, multiplier, blackjack and farkle against the house. The server
//  deals, spins and pays; these draw what it says.
//

import SwiftUI

// MARK: - Coin flip

@MainActor
struct CoinGame: View {
    @ObservedObject var state: AppState
    @StateObject private var turn = Turn()
    @State private var call = "heads"
    @State private var angle = 0.0
    @State private var landed: Round? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 16) {
            RulesText(text: GameKind.coin.rules)
            coin
            if let landed, !turn.busy {
                let won = (landed.payout ?? 0) > 0
                Verdict(text: "\((landed.landed ?? "").capitalized). \(won ? "You won \(pounds(landed.payout ?? 0))" : "No win this time")",
                        good: won)
            } else {
                Verdict(text: turn.busy ? "Flipping…" : "Call it")
            }
            Picker("Your call", selection: $call) {
                Text("Heads").tag("heads")
                Text("Tails").tag("tails")
            }
            .pickerStyle(.segmented)
            .disabled(turn.busy)
            GameButton(title: "Flip for £1.00", disabled: turn.busy, action: flip)
            FaultText(text: turn.note)
        }
    }

    private var coin: some View {
        let heads = (Int((angle / 180).rounded()) % 2) == 0
        return ZStack {
            CoinPolygon(sides: 12).fill(Brand.accent(scheme))
            Circle().fill(Color(hex: 0xD5D8DC)).padding(16)
            Text(heads ? "Heads" : "Tails")
                .font(zalando(.black, 18))
                .foregroundStyle(Brand.onAccent)
        }
        .frame(width: 150, height: 150)
        .rotation3DEffect(.degrees(angle.truncatingRemainder(dividingBy: 180)), axis: (x: 1, y: 0, z: 0))
    }

    private func flip() {
        landed = nil
        turn.run {
            let v = try await state.api.ask("play_coin", ["p_call": call, "p_key": UUID().uuidString], as: Round.self)
            let want = v.landed == "heads" ? 0.0 : 180.0
            let base = angle + 5 * 360
            let extra = (want - base.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
            if reduceMotion {
                angle = want
            } else {
                // Stepped, so the face changes as it turns.
                let from = angle, to = base + extra
                for step in 1...40 {
                    let t = Double(step) / 40
                    angle = from + (to - from) * (1 - pow(1 - t, 3))
                    await pause(0.04)
                }
            }
            landed = v
            Haptic.result(won: (v.payout ?? 0) > 0)
            try await state.refreshAccount()
        }
    }
}

// MARK: - Multiplier

@MainActor
struct MultiplierGame: View {
    @ObservedObject var state: AppState
    @StateObject private var turn = Turn()
    @State private var round: Int? = nil
    @State private var started = Date()
    @State private var mult = 1.0
    @State private var over: Round? = nil
    @State private var cashing = false
    @State private var watch: Task<Void, Never>? = nil

    var body: some View {
        VStack(spacing: 16) {
            RulesText(text: GameKind.multiplier.rules)
            Text(String(format: "%.2f×", mult))
                .font(.custom(ZFont.black, fixedSize: 64).monospacedDigit())
                .foregroundStyle(over == nil ? Color.primary : (over?.payout ?? 0) > 0 ? Brand.winGreen : .red)
                .frame(height: 120)
                .accessibilityLabel(String(format: "Multiplier %.2f", mult))
            if let over {
                let won = (over.payout ?? 0) > 0
                Verdict(text: won ? "Cashed out: \(pounds(over.payout ?? 0))"
                                  : String(format: "It broke at %.2f×", over.crashPoint ?? mult),
                        good: won)
            } else {
                Verdict(text: round == nil ? "£1 a go" : "Climbing")
            }
            if round != nil {
                GameButton(title: cashing ? "Cashing out…" : String(format: "Cash out %.2f×", mult),
                           disabled: cashing) { finish(at: (mult * 100).rounded(.down) / 100) }
            } else {
                GameButton(title: "Start for £1.00", disabled: turn.busy, action: start)
            }
            FaultText(text: turn.note)
        }
        // Leaving a round ends it, as on the web.
        .onDisappear { if round != nil && !cashing { finish(at: nil) } }
    }

    private func start() {
        over = nil
        mult = 1
        turn.run {
            let v = try await state.api.ask("crash_start", ["p_key": UUID().uuidString], as: Round.self)
            round = v.round
            cashing = false
            started = Date()
            try? await state.refreshAccount()
            watch = Task { await follow(v.round) }
        }
    }

    private func follow(_ id: Int) async {
        var ticks = 0
        while !Task.isCancelled && round == id {
            await pause(1.0 / 30)
            guard round == id, !cashing else { continue }
            mult = min(10, exp(0.1733 * Date().timeIntervalSince(started)))
            ticks += 1
            if ticks % 12 == 0, let v = try? await state.api.rpc("crash_check", ["p_round": id], as: Round.self),
               v.settled, round == id, !cashing {
                landed(v)
            }
        }
    }

    private func finish(at value: Double?) {
        guard let id = round, !cashing else { return }
        cashing = true
        // as text, so 1.23 is not sent as 1.2299999999999999
        let at: Any? = value.map { NSDecimalNumber(string: String(format: "%.2f", $0)) }
        Task {
            do {
                landed(try await state.api.ask("crash_cashout", ["p_round": id, "p_at": at], as: Round.self))
            } catch {
                cashing = false
                turn.note = explain(error)
            }
        }
    }

    private func landed(_ v: Round) {
        watch?.cancel()
        round = nil
        cashing = false
        over = v
        mult = (v.payout ?? 0) > 0 ? (v.cashed ?? mult) : (v.crashPoint ?? mult)
        Haptic.result(won: (v.payout ?? 0) > 0)
        Task { try? await state.refreshAccount() }
    }
}

// MARK: - Blackjack

@MainActor
struct BlackjackSolo: View {
    @ObservedObject var state: AppState
    @StateObject private var turn = Turn()
    @State private var hand: Round? = nil

    private var open: Bool { hand?.status == "open" }

    var body: some View {
        VStack(spacing: 12) {
            SectionTitle(text: "Against the dealer")
            if let hand {
                table(hand)
            }
            if open, let hand {
                controls(hand)
            } else {
                GameButton(title: "Deal for £1.00", disabled: turn.busy, action: deal)
            }
            FaultText(text: turn.note)
        }
        .task { await resume() }
    }

    @ViewBuilder
    private func table(_ v: Round) -> some View {
        let dealer = v.dealer ?? []
        VStack(spacing: 6) {
            Text(v.settled ? "Dealer · \(CardFace.total(dealer))" : "Dealer")
                .font(zalando(.semibold, 11)).foregroundStyle(.secondary)
            CardRow(cards: v.settled ? dealer.map { $0 } : dealer.prefix(1).map { $0 } + [nil])
        }
        ForEach(Array((v.hands ?? []).enumerated()), id: \.offset) { i, h in
            VStack(spacing: 6) {
                CardRow(cards: h.cards.map { $0 })
                Text("\(CardFace.total(h.cards)) · \(pounds(h.stake))\(h.result.map { " · " + outcome($0) } ?? "")")
                    .font(zalando(.bold, 13))
                    .foregroundStyle(open && (v.hands?.count ?? 0) > 1 && i == v.active ? Brand.winGreen : .primary)
            }
        }
        if v.settled {
            let won = (v.payout ?? 0) > v.stake
            Verdict(text: (v.payout ?? 0) == 0 ? "Dealer wins" : "\(pounds(v.payout ?? 0)) back",
                    good: (v.payout ?? 0) == v.stake ? nil : won)
        }
    }

    private func controls(_ v: Round) -> some View {
        let hands = v.hands ?? []
        let active = hands.indices.contains(v.active ?? 0) ? hands[v.active ?? 0] : nil
        let two = active?.cards.count == 2 && state.balance >= 1
        let split = two && hands.count == 1 && active.map { $0.cards[0] % 13 == $0.cards[1] % 13 } == true
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                GameButton(title: "Hit", disabled: turn.busy) { act("hit") }
                GameButton(title: "Stand", secondary: true, disabled: turn.busy) { act("stand") }
            }
            if two {
                HStack(spacing: 10) {
                    GameButton(title: "Double £1.00", secondary: true, disabled: turn.busy) { act("double") }
                    if split {
                        GameButton(title: "Split £1.00", secondary: true, disabled: turn.busy) { act("split") }
                    }
                }
            }
        }
    }

    private func outcome(_ result: String) -> String {
        switch result {
        case "blackjack": return "Blackjack"
        case "win": return "Won"
        case "dealerBust": return "Dealer bust"
        case "push": return "Push"
        case "bust": return "Bust"
        default: return "Lost"
        }
    }

    private func deal() {
        turn.run { try await show(state.api.ask("bj_start", ["p_key": UUID().uuidString], as: Round.self)) }
    }

    private func act(_ action: String) {
        guard let v = hand else { return }
        turn.run {
            try await show(state.api.ask("bj_act", ["p_round": v.round, "p_action": action, "p_step": v.step],
                                         as: Round.self))
        }
    }

    private func show(_ v: Round) async throws {
        hand = v
        Haptic.tap()
        if v.settled { Haptic.result(won: (v.payout ?? 0) > v.stake) }
        try await state.refreshAccount()
    }

    /// A hand left unfinished is picked up again.
    private func resume() async {
        guard hand == nil else { return }
        let left = try? await state.api.rpc("open_rounds", as: [Round].self)
        if hand == nil { hand = left?.first { $0.game == "blackjack" } }
    }
}

// MARK: - Farkle

@MainActor
struct FarkleSolo: View {
    @ObservedObject var state: AppState
    @StateObject private var turn = Turn()
    @State private var game: Round? = nil
    @State private var keep: Set<Int> = []

    private var open: Bool { game?.status == "open" }
    private var dice: [Int] { game?.dice ?? [] }
    private var kept: Int? { FarkleScore.of(keep.map { dice[$0] }) }

    var body: some View {
        VStack(spacing: 12) {
            SectionTitle(text: "On your own")
            RulesText(text: "500 points pays your £1 back, 2,500 pays £5, up to £10.")
            if let game {
                Text("Set aside \((game.setAside ?? 0).formatted())").font(zalando(.semibold, 13))
                DiceTray(dice: dice, keep: $keep, choosing: open && !turn.busy)
            }
            if open, let game {
                let total = (game.setAside ?? 0) + (kept ?? 0)
                HStack(spacing: 10) {
                    GameButton(title: "Keep and throw", disabled: turn.busy || kept == nil) { act(bank: false) }
                    GameButton(title: kept == nil ? "Bank" : "Bank \(total.formatted())", secondary: true,
                               disabled: turn.busy || kept == nil) { act(bank: true) }
                }
                if !keep.isEmpty && kept == nil {
                    RulesText(text: "Every die you keep has to score.")
                }
            } else {
                if let game {
                    let paid = game.payout ?? 0
                    Verdict(text: paid > 0 ? "Banked \((game.points ?? 0).formatted()): \(pounds(paid)) back"
                                           : "Farkle. Nothing scored",
                            good: paid >= game.stake)
                }
                GameButton(title: "Throw for £1.00", disabled: turn.busy, action: start)
            }
            FaultText(text: turn.note)
        }
        .task { await resume() }
    }

    private func start() {
        turn.run {
            keep = []
            game = try await state.api.ask("farkle_start", ["p_key": UUID().uuidString], as: Round.self)
            Haptic.tap()
            try await state.refreshAccount()
        }
    }

    private func act(bank: Bool) {
        guard let v = game else { return }
        turn.run {
            let next = try await state.api.ask("farkle_act", ["p_round": v.round, "p_keep": keep.sorted(),
                                                              "p_bank": bank, "p_step": v.step], as: Round.self)
            keep = []
            game = next
            Haptic.tap()
            if next.settled { Haptic.result(won: (next.payout ?? 0) > 0) }
            try await state.refreshAccount()
        }
    }

    private func resume() async {
        guard game == nil else { return }
        let left = try? await state.api.rpc("open_rounds", as: [Round].self)
        if game == nil { game = left?.first { $0.game == "farkle" } }
    }
}

/// A throw of dice, to pick from.
@MainActor
struct DiceTray: View {
    let dice: [Int]
    @Binding var keep: Set<Int>
    let choosing: Bool

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(dice.enumerated()), id: \.offset) { i, value in
                Button {
                    if keep.remove(i) == nil { keep.insert(i) }
                    Haptic.tap()
                } label: {
                    DieFace(value: value, size: 44, chosen: keep.contains(i))
                }
                .buttonStyle(.plain)
                .disabled(!choosing)
            }
        }
        .frame(minHeight: 48)
        .onChange(of: dice) { _ in keep = [] }
    }
}
