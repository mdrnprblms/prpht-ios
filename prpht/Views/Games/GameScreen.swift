//
//  GameScreen.swift
//  prpht
//
//  The full-screen cover every game opens in, the menu of games, and the list
//  to challenge a friend from.
//

import SwiftUI

@MainActor
struct GameScreen: View {
    @ObservedObject var state: AppState
    /// What the cover was opened on, so a finished game can go back to it.
    @State private var trail: [GameRoute] = []
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            bar
            if let route = state.gameRoute {
                ScrollView {
                    content(route)
                        .padding(16)
                        .frame(maxWidth: 460)
                        .frame(maxWidth: .infinity)
                }
                .id(route.id)
            }
        }
        .background((scheme == .dark ? Color(white: 0.07) : Brand.bgLight).ignoresSafeArea())
        .overlay(alignment: .top) {
            if let toast = state.toast { ToastView(text: toast).padding(.top, 8) }
        }
        .onChange(of: state.gameRoute) { [was = state.gameRoute] now in
            guard let was, let now, was != now else { return }
            if trail.last == now { trail.removeLast() } else { trail.append(was) }
        }
    }

    private var bar: some View {
        HStack(spacing: 8) {
            Button {
                if let back = trail.last { state.gameRoute = back }
                else { state.gameRoute = nil }
            } label: {
                Image(systemName: trail.isEmpty ? "xmark" : "chevron.left")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Brand.brandText(scheme))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(trail.isEmpty ? "Close" : "Back")
            Text(title).font(zalando(.black, 16)).lineLimit(1)
            Spacer()
            Text(money(state.balance))
                .font(zalando(.bold, 13))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
        }
        .padding(.horizontal, 6).padding(.trailing, 8)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var title: String {
        switch state.gameRoute {
        case .game(let k): return k.title
        case .pick: return "Choose a game"
        case .duel(let i): return against(state.duels.first { $0.id == i })
        case .quick(let i): return against(state.quickGames.first { $0.id == i })
        case .match(let i): return against(state.inbox.matches?.first { $0.id == i })
        case nil: return ""
        }
    }

    private func against(_ contest: (any Contest)?) -> String {
        guard let contest, let kind = GameKind(rawValue: contest.game) else { return "Game" }
        return "\(kind.title) v \(contest.withName)"
    }

    @ViewBuilder
    private func content(_ route: GameRoute) -> some View {
        switch route {
        case .game(let kind):
            switch kind {
            case .coin: CoinGame(state: state)
            case .multiplier: MultiplierGame(state: state)
            case .roulette: RouletteTableGame(state: state)
            case .blackjack: GameHome(state: state, kind: kind) { BlackjackSolo(state: state) }
            case .farkle: GameHome(state: state, kind: kind) { FarkleSolo(state: state) }
            default: GameHome(state: state, kind: kind) { SoloStart(state: state, kind: kind) }
            }
        case .pick(let friend):
            GamePicker(state: state, friend: friend)
        case .duel(let id):
            DuelBoard(state: state, id: id)
        case .quick(let id):
            QuickBoard(state: state, id: id)
        case .match(let id):
            MatchBoard(state: state, id: id)
        }
    }
}

// MARK: - A game's own page

/// The rules, a game alone where that is offered, then friends to challenge
/// and the games under way.
@MainActor
struct GameHome<Alone: View>: View {
    @ObservedObject var state: AppState
    let kind: GameKind
    @ViewBuilder let alone: () -> Alone
    @StateObject private var turn = Turn()
    @State private var stake = 100
    @State private var target = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 12) {
            RulesText(text: kind.rules)
            if kind.solo { alone() }
            if kind.friends { friendList }
            FaultText(text: turn.note)
        }
    }

    @ViewBuilder
    private var friendList: some View {
        SectionTitle(text: "Challenge a friend")
        if kind.family != .duel {
            StakePicker(stake: $stake, choices: kind.family == .match ? [50, 100, 200, 300, 500] : [50, 100, 200, 500])
        }
        if kind.family == .match {
            MatchLength(kind: kind, target: $target)
        }
        if state.inbox.friends.isEmpty {
            RulesText(text: "Add a friend on the Friends page first.")
        }
        ForEach(state.inbox.friends) { friend in
            HStack(spacing: 10) {
                FriendAvatar(who: friend.name, size: 36)
                Text(friend.name).font(zalando(.bold, 13)).lineLimit(1)
                Spacer()
                SmallButton(title: "Challenge · \(pounds(kind.family == .duel ? 100 : stake))") {
                    turn.run {
                        state.gameRoute = try await state.challenge(friend.id, to: kind, stake: stake, target: target)
                    }
                }
                .disabled(turn.busy)
            }
        }
        if !mine.isEmpty {
            SectionTitle(text: "Your games")
            ForEach(state.items(mine)) { ContestRow(state: state, contest: $0.contest) }
        }
        RulesText(text: "Winner takes both stakes. A tie returns them. Pretend money.")
    }

    private var mine: [any Contest] {
        let all = state.contests.filter { $0.game == kind.rawValue }
        let open = all.filter { $0.isOpen }.sorted { ($0.waitingOnMe ? 1 : 0, $0.id) > ($1.waitingOnMe ? 1 : 0, $1.id) }
        return open + Array(all.filter { !$0.isOpen }.prefix(5))
    }
}

/// How long a head-to-head match runs.
@MainActor
struct MatchLength: View {
    let kind: GameKind
    @Binding var target: Int

    private var choices: [Int] {
        switch kind {
        case .farkle: return [0] + Array(stride(from: 1000, through: 10000, by: 500))
        case .blackjack: return [0] + Array(2...10)
        default: return [0, 1]
        }
    }

    private func name(_ t: Int) -> String {
        switch kind {
        case .liars: return t == 0 ? "One round" : "Lose all five"
        case .farkle: return t == 0 ? "One turn each" : "To \(t.formatted())"
        default: return t == 0 ? "One hand" : "First to \(t)"
        }
    }

    var body: some View {
        HStack {
            Text("Length").font(zalando(.semibold, 13))
            Spacer()
            Picker("Length", selection: $target) {
                ForEach(choices, id: \.self) { Text(name($0)).tag($0) }
            }
            .pickerStyle(.menu)
        }
    }
}

/// Starting a paid game against the computer.
@MainActor
struct SoloStart: View {
    @ObservedObject var state: AppState
    let kind: GameKind
    @StateObject private var turn = Turn()
    @State private var stake = 100

    var body: some View {
        VStack(spacing: 8) {
            SectionTitle(text: "Play the computer")
            if kind.family == .quick { StakePicker(stake: $stake) }
            GameButton(title: "Play · \(pounds(stake))", disabled: turn.busy) {
                turn.run { state.gameRoute = try await state.startSolo(kind, stake: stake) }
            }
            FaultText(text: turn.note)
        }
    }
}

/// Every game a friend can be challenged to.
@MainActor
struct GamePicker: View {
    @ObservedObject var state: AppState
    let friend: String
    @StateObject private var turn = Turn()
    @State private var stake = 100

    var body: some View {
        VStack(spacing: 10) {
            StakePicker(stake: $stake)
            RulesText(text: "Penalties, Plinko and Darts are £1 each.")
            ForEach(GameKind.allCases.filter(\.friends)) { kind in
                Button {
                    turn.run {
                        state.gameRoute = try await state.challenge(friend, to: kind, stake: stake)
                    }
                } label: {
                    GameTile(kind: kind, due: 0)
                }
                .buttonStyle(.plain)
                .disabled(turn.busy)
            }
            FaultText(text: turn.note)
        }
    }
}

// MARK: - The menu

@MainActor
struct GameTile: View {
    let kind: GameKind
    let due: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Brand.brandText(scheme))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Brand.sageLight))
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(zalando(.bold, 14))
                Text(kind.line).font(zalando(.regular, 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if due > 0 {
                Text("\(due)")
                    .font(zalando(.black, 11))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.red))
                    .accessibilityLabel("\(due) waiting on you")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.primary.opacity(0.05)))
        .contentShape(Rectangle())
    }
}

/// Choosing Mini games from the top left of For You.
@MainActor
struct GameMenu: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(GameKind.allCases) { kind in
                    Button { state.gameRoute = .game(kind) } label: {
                        GameTile(kind: kind, due: state.due(kind))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            // Clear the nav bar, which floats over every page.
            .padding(.bottom, 80)
        }
    }
}
