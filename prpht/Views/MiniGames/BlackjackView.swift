//
//  BlackjackView.swift
//  prpht
//
//  Dealer above, your boxes below. Hit, stand, split a pair or double down —
//  and tap an ace to flip it between eleven and one.
//

import SwiftUI

struct BlackjackView: View {
    @ObservedObject var vm: BlackjackViewModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 14) {
            table
            recent
            controls
            if let note = vm.note {
                Text(note)
                    .font(zalando(.semibold, 12))
                    .foregroundStyle(Color.red)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .animation(.easeInOut(duration: 0.2), value: vm.note)
    }

    // MARK: Table

    private var table: some View {
        VStack(spacing: 0) {
            dealerBox
            Spacer(minLength: 6)
            verdict
            Spacer(minLength: 6)
            playerBoxes
        }
        .frame(maxWidth: .infinity)
        .frame(height: 274)
        .overlay(alignment: .top) {
            if let commitment = vm.commitment {
                RoundInfoStrip(commitment: commitment)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: vm.commitment)
    }

    private var dealerBox: some View {
        VStack(spacing: 7) {
            handHeader(label: vm.opponentLabel,
                       score: vm.dealer.isEmpty ? nil : vm.dealerScore,
                       bust: vm.dealerScore > 21 && !vm.holeHidden,
                       result: nil)
            if vm.dealer.isEmpty {
                faceDownRow()
            } else {
                cardRow(vm.dealer, width: 58, hideSecond: vm.holeHidden, handIndex: nil)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(handLabel(vm.dealer, label: vm.opponentLabel,
                                      score: vm.dealerScore, hidden: vm.holeHidden))
    }

    private var playerBoxes: some View {
        HStack(alignment: .top, spacing: 10) {
            if vm.hands.isEmpty {
                // A table laid out face down rather than an empty page: this
                // card can be scrolled onto at any time, and a blank rectangle
                // gives no clue what the game even is. Doubles as the spacer
                // that stops the felt jumping on the deal.
                VStack(spacing: 7) {
                    handHeader(label: "You", score: nil, bust: false, result: nil)
                    faceDownRow()
                }
            } else {
                ForEach(Array(vm.hands.enumerated()), id: \.element.id) { index, hand in
                    playerBox(index: index, hand: hand)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.8), value: vm.hands.count)
    }

    private func playerBox(index: Int, hand: PlayerHand) -> some View {
        let live = vm.isPlayerTurn && index == vm.activeHand && vm.isSplit
        return VStack(spacing: 7) {
            handHeader(label: vm.isSplit ? "Hand \(index + 1)" : "You",
                       score: hand.cards.isEmpty ? nil : hand.total,
                       bust: hand.isBust,
                       result: hand.result)
            cardRow(hand.cards,
                    width: vm.isSplit ? 44 : 58,
                    hideSecond: false,
                    handIndex: index)
            if hand.isDoubled {
                Text("DOUBLED \(money(hand.stake))")
                    .font(zalando(.bold, 8))
                    .tracking(1)
                    .foregroundStyle(Brand.textBrand)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(live ? Brand.accent(scheme) : Color.clear, lineWidth: 2)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(handLabel(hand.cards,
                                      label: vm.isSplit ? "Hand \(index + 1)" : "You",
                                      score: hand.total, hidden: false))
    }

    private func handHeader(label: String, score: Int?, bust: Bool, result: BlackjackViewModel.Outcome?) -> some View {
        HStack(spacing: 6) {
            Text(label.uppercased())
                .font(zalando(.bold, 9))
                .tracking(1.5)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let score {
                Text(String(score))
                    .font(zalando(.black, 12))
                    .monospacedDigit()
                    .foregroundStyle(bust ? Color.red : Color.primary)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
            if let result {
                Text(result.short)
                    .font(zalando(.bold, 8))
                    .foregroundStyle(result.isWin ? Brand.winGreen
                                     : (result == .push ? Color.secondary : Color.red))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(
                        Capsule().fill((result.isWin ? Brand.winGreen : Color.red)
                            .opacity(result == .push ? 0 : 0.12))
                    )
            }
        }
    }

    /// `handIndex` is the player box these cards belong to, or nil for the
    /// dealer — only a player's aces are tappable.
    private func cardRow(_ cards: [Card], width: CGFloat,
                         hideSecond: Bool, handIndex: Int?) -> some View {
        ZStack {
            if cards.isEmpty {
                PlayingCardView(card: nil, width: width).opacity(0)
            } else {
                HStack(spacing: -width * 0.34) {
                    ForEach(Array(cards.enumerated()), id: \.offset) { index, card in
                        let ace = handIndex.flatMap { vm.aceValue(handIndex: $0, cardIndex: index) }
                        let tappable = handIndex == vm.activeHand && vm.isPlayerTurn && ace != nil
                        PlayingCardView(card: card,
                                        faceDown: hideSecond && index == 1,
                                        width: width,
                                        aceValue: ace,
                                        highlighted: tappable)
                            .zIndex(Double(index))
                            .onTapGesture {
                                guard tappable else { return }
                                vm.toggleAce(index)
                            }
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .opacity))
                    }
                }
            }
        }
    }

    /// Two backs, for a box with nothing in it yet.
    private func faceDownRow(width: CGFloat = 58) -> some View {
        HStack(spacing: -width * 0.34) {
            ForEach(0..<2, id: \.self) { index in
                PlayingCardView(card: nil, faceDown: true, width: width)
                    .zIndex(Double(index))
            }
        }
        // Flatten before fading, or the top card goes see-through and the
        // overlap reads as a band rather than as two cards.
        .compositingGroup()
        .opacity(0.5)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var verdict: some View {
        if vm.isSettled, let payout = vm.lastPayout {
            VStack(spacing: 2) {
                Text(vm.isSplit ? splitHeadline : (vm.outcome?.headline ?? ""))
                    .font(zalando(.black, 19))
                    .foregroundStyle(payout > vm.atRisk ? Brand.winGreen
                                     : (payout == vm.atRisk ? Color.primary : Color.red))
                Text(payoutLine(payout))
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
            }
            .transition(.scale(scale: 0.9).combined(with: .opacity))
        } else if vm.isPlayerTurn {
            Text(turnPrompt)
                .font(zalando(.semibold, 12))
                .foregroundStyle(.secondary)
                .transition(.opacity)
        } else {
            Color.clear.frame(height: 1)
        }
    }

    private var turnPrompt: String {
        guard vm.hands.indices.contains(vm.activeHand) else { return "Your call" }
        let hand = vm.hands[vm.activeHand]
        if hand.score.soft { return "Soft \(hand.total) — tap the ace to switch it" }
        return vm.isSplit ? "Hand \(vm.activeHand + 1) — your call" : "Your call"
    }

    private var splitHeadline: String {
        vm.hands.map { $0.result?.short ?? "—" }.joined(separator: " · ")
    }

    private func payoutLine(_ payout: Double) -> String {
        if payout > vm.atRisk { return "Won \(money(payout)) from \(money(vm.atRisk))" }
        if payout == vm.atRisk { return "Stake returned" }
        return "Lost \(money(vm.atRisk - payout))"
    }

    // MARK: Recent

    private var recent: some View {
        HStack(spacing: 6) {
            Text("RECENT")
                .font(zalando(.bold, 9))
                .tracking(1.5)
                .foregroundStyle(.secondary)
            if vm.history.isEmpty {
                Text("No hands yet")
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(vm.history.prefix(6).enumerated()), id: \.offset) { _, outcome in
                    Text(outcome.short)
                        .font(zalando(.bold, 10))
                        .foregroundStyle(outcome.isWin ? Brand.winGreen
                                         : (outcome == .push ? Color.secondary : Color.red))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(
                            Capsule().fill((outcome.isWin ? Brand.winGreen : Color.red)
                                .opacity(outcome == .push ? 0 : 0.12))
                        )
                        .overlay(
                            Capsule().strokeBorder(Color.primary.opacity(outcome == .push ? 0.12 : 0))
                        )
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .accessibilityHidden(true)
    }

    // MARK: Controls

    @ViewBuilder
    private var controls: some View {
        if vm.isPlayerTurn {
            VStack(spacing: 8) {
                // Only shown while they are legal, which is the first two cards
                // of a box — leaving them in place greyed out would read as the
                // game withholding something.
                if vm.canSplit || vm.canDouble {
                    HStack(spacing: 8) {
                        if vm.canSplit {
                            extraButton("Split \(money(vm.stake))", "rectangle.split.2x1") {
                                Task { await vm.split() }
                            }
                        }
                        if vm.canDouble {
                            extraButton("Double \(money(vm.stake))", "arrow.up.circle") {
                                Task { await vm.double() }
                            }
                        }
                    }
                }
                HStack(spacing: 8) {
                    secondaryButton("Hit") { Task { await vm.hit() } }
                    primaryButton
                }
            }
        } else {
            primaryButton
        }
    }

    private func extraButton(_ title: String, _ symbol: String,
                             _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                Text(title)
                    .font(zalando(.bold, 13))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(Brand.textBrand)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .overlay(
                RoundedRectangle(cornerRadius: MG.controlRadius, style: .continuous)
                    .strokeBorder(Brand.whiteGrape)
            )
        }
        .buttonStyle(MGPressStyle())
    }

    private func secondaryButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(zalando(.bold, 17))
                .foregroundStyle(Brand.textBrand)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: MG.controlRadius, style: .continuous)
                        .fill(Brand.sageLight)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: MG.controlRadius, style: .continuous)
                        .strokeBorder(Brand.sageBorder)
                )
        }
        .buttonStyle(MGPressStyle())
    }

    private var primaryButton: some View {
        Button {
            Task { await vm.primaryAction() }
        } label: {
            HStack(spacing: 8) {
                if vm.isBusy {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Brand.onAccent)
                        .scaleEffect(0.8)
                }
                Text(vm.actionTitle)
                    .font(zalando(.bold, 17))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Brand.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: MG.controlRadius, style: .continuous)
                    .fill(Brand.accent(scheme))
            )
        }
        .buttonStyle(MGPressStyle())
        .disabled(!vm.canAct)
        .opacity(vm.canAct ? 1 : 0.55)
        .animation(.easeInOut(duration: 0.2), value: vm.canAct)
    }

    private func handLabel(_ cards: [Card], label: String, score: Int, hidden: Bool) -> String {
        guard !cards.isEmpty else { return "\(label), no cards" }
        let named = cards.enumerated().map { index, card -> String in
            hidden && index == 1 ? "a face-down card" : "\(card.label) of \(card.suit.rawValue)"
        }
        return "\(label) has \(named.joined(separator: ", ")), showing \(score)."
    }
}

// MARK: - Card

/// One playing card. Face-down shows the logo on the house green, which is the
/// same mark the coin carries.
struct PlayingCardView: View {
    @Environment(\.colorScheme) private var scheme
    let card: Card?
    var faceDown: Bool = false
    var width: CGFloat = 58
    /// What this ace is currently counting as, when it is one.
    var aceValue: Int?
    /// The player can flip this card's ace.
    var highlighted: Bool = false

    private var height: CGFloat { width * 1.414 }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
                .fill(faceDown ? Brand.whiteGrape : Color(light: 0xFFFFFF, dark: 0x16160F))
            RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
                .strokeBorder(highlighted ? Brand.accent(scheme) : Color.primary.opacity(faceDown ? 0.10 : 0.12),
                              lineWidth: highlighted ? 2 : 1)

            if faceDown {
                Image(.logo)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .foregroundStyle(Color(hex: 0x3E5210).opacity(0.75))
                    .frame(width: width * 0.56)
            } else if let card {
                VStack(spacing: 1) {
                    Text(card.label)
                        .font(zalando(.black, width * 0.34))
                    Image(systemName: card.suit.symbol)
                        .font(.system(size: width * 0.22))
                }
                .foregroundStyle(card.suit.isRed ? MGRoulette.red : Color(light: 0x1B1B1B, dark: 0xE8E8E0))
            }
        }
        .frame(width: width, height: height)
        // Bottom-*leading*: the cards in a hand overlap to the right, so a
        // badge on the trailing edge disappears under the next card.
        .overlay(alignment: .bottomLeading) {
            if let aceValue {
                Text(String(aceValue))
                    .font(zalando(.black, width * 0.19))
                    .monospacedDigit()
                    .foregroundStyle(Color(light: 0xFFFFFF, dark: 0x12180A))
                    .padding(.horizontal, width * 0.09)
                    .padding(.vertical, width * 0.03)
                    .background(Capsule().fill(Brand.textBrand))
                    .offset(x: -width * 0.06, y: width * 0.05)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .shadow(color: .black.opacity(0.16), radius: 3, x: -1, y: 2)
    }
}

// MARK: - Previews

#if DEBUG
struct BlackjackView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            preview(.playerTurn, "Player turn · soft")
            preview(.split, "Split")
            preview(.blackjack, "Blackjack")
            preview(.split, "Split · dark").preferredColorScheme(.dark)
        }
    }

    private static func preview(_ state: BlackjackViewModel.PreviewState, _ name: String) -> some View {
        ZStack {
            BlobBackgroundView(teamColor: Brand.whiteGrape).ignoresSafeArea()
            BlackjackView(vm: .preview(state))
        }
        .previewDisplayName(name)
    }
}
#endif
