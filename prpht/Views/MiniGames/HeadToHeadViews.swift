//
//  HeadToHeadViews.swift
//  prpht
//
//  Challenging a friend, and playing the match out.
//
//  Both panels are overlays rather than sheets on purpose: RootView already
//  owns two sheets on this branch of the hierarchy and a third never presents,
//  which is the same reason the message thread is an overlay.
//

import SwiftUI

// MARK: - Pick a friend

struct ChallengePickerOverlay: View {
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    /// Chosen in the panel when the challenge started from Messages rather
    /// than from a game card.
    @State private var game: MiniGame

    init(state: AppState) {
        self.state = state
        _game = State(initialValue: state.invitingGame ?? .farkle)
    }

    private var choices: [MiniGame] { MiniGame.allCases.filter(\.playableWithFriend) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack {
                    Text("PLAY A FRIEND")
                        .font(zalando(.bold, 10)).tracking(1.5)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)

                // Game picker. Preselected when the panel came off a card, but
                // still switchable — it is one tap either way.
                HStack(spacing: 6) {
                    ForEach(choices) { option in
                        let selected = game == option
                        Button {
                            game = option
                            MGHaptics.selection()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: option.symbol)
                                    .font(.system(size: 12, weight: .bold))
                                Text(option.title)
                                    .font(zalando(.bold, 13))
                            }
                            .foregroundStyle(selected ? Brand.onAccent : Color.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(selected ? Brand.accent(scheme) : Color.primary.opacity(0.06))
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
                .padding(.horizontal, 16)

                Text("\(money(MG.stake)) each · winner takes \(money(MG.stake * 2))")
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)

                Divider().padding(.top, 12)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(state.friendNames, id: \.self) { friend in
                            Button {
                                send(to: friend)
                            } label: {
                                HStack(spacing: 12) {
                                    FriendAvatar(who: friend, size: 36)
                                    Text(friend)
                                        .font(zalando(.bold, 15))
                                        .foregroundStyle(Color.primary)
                                    Spacer()
                                    Text("Challenge")
                                        .font(zalando(.bold, 11))
                                        .foregroundStyle(Brand.textBrand)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .strokeBorder(Brand.whiteGrape)
                                        )
                                }
                                .padding(.horizontal, 16).padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 64)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.regularMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08))
            )
            .padding(.horizontal, 20)
            .shadow(color: .black.opacity(0.22), radius: 20, y: 8)
        }
    }

    private func send(to friend: String) {
        guard let match = state.challenge(friend, to: game) else { return }
        state.showChallengePicker = false
        state.invitingGame = nil
        state.openMatch = match
    }

    private func close() {
        state.showChallengePicker = false
        state.invitingGame = nil
    }
}

// MARK: - The match

struct HeadToHeadOverlay: View {
    @ObservedObject var state: AppState
    let match: GameMatch
    var rgs: RGSService = MockRGSService()

    @Environment(\.colorScheme) private var scheme
    @StateObject private var farkle: FarkleViewModel
    @StateObject private var blackjack: BlackjackViewModel
    @State private var stage: Stage = .yourTurn
    @State private var started = false

    private enum Stage { case yourTurn, theirTurn, done }

    init(state: AppState, match: GameMatch, rgs: RGSService = MockRGSService()) {
        self.state = state
        self.match = match
        self.rgs = rgs
        _farkle = StateObject(wrappedValue: FarkleViewModel(bankroll: state, rgs: rgs))
        _blackjack = StateObject(wrappedValue: BlackjackViewModel(bankroll: state, rgs: rgs))
    }

    /// The live match, which the store updates as it settles.
    private var current: GameMatch {
        state.matches.first { $0.id == match.id } ?? match
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            scoreboard
            Divider()
            game
            Spacer(minLength: 0)
        }
        .background(
            Rectangle()
                .fill(.regularMaterial)
                .ignoresSafeArea()
        )
        .onAppear(perform: begin)
        .onDisappear(perform: standDown)
    }

    /// Walking out of a live turn settles it where it stands rather than
    /// leaving it open — otherwise a bad first throw could be abandoned and
    /// thrown again, which is a free retry on a stake already taken. Settling
    /// an already-settled match is a no-op, so the normal close path is
    /// unaffected.
    private func standDown() {
        guard !current.isSettled else { return }
        switch match.game {
        case .farkle:
            // You keep what you had already set aside; the opponent's turn
            // still has to be played out against it.
            let mine = farkle.setAside
            Task {
                let payload = await rgs.openFarkleRound(stake: match.stake)
                state.settle(match,
                             myScore: mine,
                             theirScore: HeadToHeadOpponent.farkleTurn(stream: payload.stream))
            }
        case .blackjack:
            // Leaving a hand half-played is a fold.
            state.settle(match, myScore: 0,
                         theirScore: max(1, Hand.score(blackjack.dealer).total))
        default:
            break
        }
    }

    // MARK: Chrome

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                state.openMatch = nil
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Brand.brandText(scheme))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close match")

            VStack(alignment: .leading, spacing: 1) {
                Text(match.game.title)
                    .font(zalando(.black, 17))
                Text("\(money(match.stake)) each · pot \(money(match.pot))")
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var scoreboard: some View {
        HStack(spacing: 0) {
            side(name: "You", score: current.myScore, avatar: nil,
                 lit: current.result == .won)
            Text("v")
                .font(zalando(.bold, 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            side(name: match.opponent, score: current.theirScore, avatar: match.opponent,
                 lit: current.result == .lost)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            if stage == .theirTurn {
                Text("\(match.opponent) is playing…")
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            } else if let result = current.result, let payout = current.payout {
                Text(verdict(result, payout))
                    .font(zalando(.black, 13))
                    .foregroundStyle(result == .won ? Brand.winGreen
                                     : (result == .tied ? Color.primary : Color.red))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: stage)
        .animation(.easeInOut(duration: 0.2), value: current.payout)
    }

    private func side(name: String, score: Int?, avatar: String?, lit: Bool) -> some View {
        VStack(spacing: 4) {
            if let avatar {
                FriendAvatar(who: avatar, size: 30)
            } else {
                ZStack {
                    Circle().fill(Brand.accent(scheme))
                    Text("Y").font(zalando(.black, 13)).foregroundStyle(Brand.onAccent)
                }
                .frame(width: 30, height: 30)
            }
            Text(name.uppercased())
                .font(zalando(.bold, 9)).tracking(1.2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(current.scoreText(score))
                .font(zalando(.black, 20))
                .monospacedDigit()
                .foregroundStyle(lit ? Brand.winGreen : Color.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(lit ? Brand.winGreen.opacity(0.10) : Color.clear)
        )
    }

    private func verdict(_ result: GameMatch.Result, _ payout: Double) -> String {
        switch result {
        case .won:  return "You win \(money(payout))"
        case .lost: return "\(match.opponent) takes it"
        case .tied: return "Tie — stake back"
        }
    }

    // MARK: The game itself

    @ViewBuilder
    private var game: some View {
        switch match.game {
        case .farkle:    FarkleView(vm: farkle)
        case .blackjack: BlackjackView(vm: blackjack)
        default:         Color.clear
        }
    }

    // MARK: Turn flow

    private func begin() {
        guard !started else { return }
        started = true

        switch match.game {
        case .farkle:
            farkle.onTurnEnded = { points in
                Task { await finishFarkle(myScore: points) }
            }
            Task { await farkle.start() }

        case .blackjack:
            blackjack.opponent = match.opponent
            blackjack.onMatchEnded = { mine, theirs in
                // Blackjack needs no second turn: the opponent draws to
                // seventeen as part of the same hand.
                state.settle(match, myScore: mine, theirScore: theirs)
                stage = .done
            }
            Task { await blackjack.primaryAction() }

        default:
            break
        }
    }

    private func finishFarkle(myScore: Int) async {
        stage = .theirTurn
        // A beat, so the opponent's turn reads as a turn rather than as an
        // answer that was there all along.
        try? await Task.sleep(nanoseconds: 900_000_000)
        let payload = await rgs.openFarkleRound(stake: match.stake)
        let theirs = HeadToHeadOpponent.farkleTurn(stream: payload.stream)
        state.settle(match, myScore: myScore, theirScore: theirs)
        stage = .done
    }
}
