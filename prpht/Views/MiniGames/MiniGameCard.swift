//
//  MiniGameCard.swift
//  prpht
//
//  A mini-game's page in the For You feed — and the game itself, played in
//  place. The card wears the same head as a bet card (category badge, market
//  chip, headline) and then hands the rest of the page to the game, so a round
//  is one swipe away rather than behind a modal.
//

import SwiftUI

enum MiniGame: String, CaseIterable, Identifiable {
    case coinFlip, multiplier, roulette, blackjack, farkle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .coinFlip:   return "Coin Flip"
        case .multiplier: return "Multiplier"
        case .roulette:   return "Roulette"
        case .blackjack:  return "Blackjack"
        case .farkle:     return "Farkle"
        }
    }

    var symbol: String {
        switch self {
        case .coinFlip:   return "circle.circle"
        case .multiplier: return "chart.line.uptrend.xyaxis"
        case .roulette:   return "target"
        case .blackjack:  return "suit.spade.fill"
        case .farkle:     return "die.face.5"
        }
    }

    /// The line under the title, in the feed's voice.
    var pitch: String {
        switch self {
        case .coinFlip:
            return "Call it. One pound, one flip — \(money(MG.stake * MG.coinFlipMultiplier)) back if you're right."
        case .multiplier:
            return "Watch it climb. Cash out before the curve breaks, up to \(money(MG.stake * 10))."
        case .roulette:
            return "Colours, thirds, or the green nought. One pound on the wheel, up to \(money(MG.stake * RouletteBet.zero.multiplier))."
        case .blackjack:
            return "Beat the dealer without going bust. \(money(MG.stake * MG.blackjackNaturalMultiplier)) for a natural."
        case .farkle:
            return "Six dice, push your luck. Bank before you throw a blank — up to \(money(MG.stake * FarkleRules.maximumMultiplier))."
        }
    }

    /// The two that can be played head to head. The others are one player
    /// against the house by nature — there is no turn to hand over.
    var playableWithFriend: Bool {
        self == .farkle || self == .blackjack
    }
}

/// The five games' models, built once and held by the feed. Bundled rather
/// than passed one by one: the card needs whichever game its slot names, and a
/// five-parameter list at every call site was all noise.
@MainActor
final class MiniGameModels: ObservableObject {
    let coinFlip: CoinFlipViewModel
    let crash: CrashGameViewModel
    let roulette: RouletteViewModel
    let blackjack: BlackjackViewModel
    let farkle: FarkleViewModel

    init(bankroll: GameBankroll, rgs: RGSService) {
        coinFlip = CoinFlipViewModel(bankroll: bankroll, rgs: rgs)
        crash = CrashGameViewModel(bankroll: bankroll, rgs: rgs)
        roulette = RouletteViewModel(bankroll: bankroll, rgs: rgs)
        blackjack = BlackjackViewModel(bankroll: bankroll, rgs: rgs)
        farkle = FarkleViewModel(bankroll: bankroll, rgs: rgs)
    }
}

@MainActor
struct MiniGameCard: View {
    let game: MiniGame
    @ObservedObject var games: MiniGameModels
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                CategoryBadge(sport: "Mini Game", colorHex: "#A6BE47", symbol: game.symbol)
                Spacer()
                // The two turn-based games trade the decorative chip for a real
                // one: everything else here is you against the house, with no
                // turn to hand over.
                if game.playableWithFriend {
                    Button {
                        state.invitingGame = game
                        state.showChallengePicker = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "person.2.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text("Play a friend")
                                .font(zalando(.bold, 11))
                        }
                        .foregroundStyle(Brand.textBrand)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Brand.sageLight))
                        .overlay(Capsule().strokeBorder(Brand.whiteGrape))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("Instant")
                        .font(zalando(.bold, 11))
                        .kerning(1)
                        .textCase(.uppercase)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 10)

            Text(game.title)
                .font(zalando(.heavy, 28))
                .padding(.horizontal, 24)

            Text(game.pitch)
                .font(zalando(.semibold, 13))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .padding(.horizontal, 24)
                .padding(.bottom, 10)

            // The games carry 16pt of their own gutter; the extra 8 lines them
            // up with the 24pt head above.
            Group {
                switch game {
                case .coinFlip:   CoinFlipView(vm: games.coinFlip)
                case .multiplier: CrashGameView(vm: games.crash)
                case .roulette:   RouletteView(vm: games.roulette)
                case .blackjack:  BlackjackView(vm: games.blackjack)
                case .farkle:     FarkleView(vm: games.farkle)
                }
            }
            .padding(.horizontal, 8)
            // The games end in a Spacer so they fill a screen of their own.
            // In a feed page they must not: left greedy, the card claims the
            // whole slot and then overflows inside it, and what falls off the
            // top is the head that names the game. fixedSize collapses that
            // Spacer and gives the card its natural height instead.
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

// MARK: - Previews

#if DEBUG
struct MiniGameCard_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            preview(.coinFlip, "Coin flip card")
            preview(.multiplier, "Multiplier card")
            preview(.roulette, "Roulette card")
            preview(.blackjack, "Blackjack card")
            preview(.farkle, "Farkle card")
            preview(.farkle, "Farkle card · dark").preferredColorScheme(.dark)
        }
    }

    private static func preview(_ game: MiniGame, _ name: String) -> some View {
        let state = AppState()
        let rgs = MockRGSService()
        return ZStack {
            BlobBackgroundView(teamColor: Brand.whiteGrape).ignoresSafeArea()
            MiniGameCard(game: game,
                         games: MiniGameModels(bankroll: state, rgs: rgs),
                         state: state)
        }
        .previewDisplayName(name)
    }
}
#endif
