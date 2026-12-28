//
//  GamePieces.swift
//  prpht
//
//  Buttons, dice, cards and the one-move-at-a-time helper the games share.
//

import SwiftUI
import UIKit

/// One server call at a time for a game screen, and what went wrong with it.
@MainActor
final class Turn: ObservableObject {
    @Published var busy = false
    @Published var note = ""

    func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        note = ""
        Task {
            do { try await work() }
            catch { note = explain(error, broke: "Not enough balance for that stake") }
            busy = false
        }
    }
}

func pause(_ seconds: Double) async {
    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
}

@MainActor
enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func result(won: Bool) {
        UINotificationFeedbackGenerator().notificationOccurred(won ? .success : .warning)
    }
}

@MainActor
struct GameButton: View {
    let title: String
    var secondary = false
    var disabled = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(zalando(.bold, 14))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 46)
                .padding(.horizontal, 8)
                .foregroundStyle(secondary ? Brand.brandText(scheme) : Brand.onAccent)
                .background(RoundedRectangle(cornerRadius: 14)
                    .fill(secondary ? Color.clear : Brand.accent(scheme)))
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(secondary ? Brand.whiteGrape : Color.clear, lineWidth: 1.5))
                .opacity(disabled ? 0.4 : 1)
        }
        .buttonStyle(SquishButtonStyle())
        .disabled(disabled)
    }
}

/// What went wrong, under the board.
@MainActor
struct FaultText: View {
    let text: String
    var body: some View {
        if !text.isEmpty {
            Text(text)
                .font(zalando(.semibold, 12))
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }
    }
}

@MainActor
struct RulesText: View {
    let text: String
    var body: some View {
        Text(text)
            .font(zalando(.regular, 12))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(zalando(.black, 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }
}

@MainActor
struct StakePicker: View {
    @Binding var stake: Int
    var choices = [50, 100, 200, 500]

    var body: some View {
        Picker("Stake each", selection: $stake) {
            ForEach(choices, id: \.self) { Text(pounds($0)).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

/// A die face. Tap to choose it, when there is something to choose.
@MainActor
struct DieFace: View {
    let value: Int
    var size: CGFloat = 46
    var chosen = false
    var faded = false
    @Environment(\.colorScheme) private var scheme

    private static let spots: [Int: [Int]] = [
        1: [4], 2: [2, 6], 3: [2, 4, 6], 4: [0, 2, 6, 8], 5: [0, 2, 4, 6, 8], 6: [0, 2, 3, 5, 6, 8]
    ]

    var body: some View {
        let on = Self.spots[value] ?? []
        VStack(spacing: size * 0.09) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: size * 0.09) {
                    ForEach(0..<3, id: \.self) { column in
                        Circle()
                            .fill(on.contains(row * 3 + column) ? Brand.onAccent : Color.clear)
                            .frame(width: size * 0.17, height: size * 0.17)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: size * 0.22)
            .fill(chosen ? Brand.accent(scheme) : Color.white))
        .overlay(RoundedRectangle(cornerRadius: size * 0.22)
            .strokeBorder(chosen ? Brand.textBrand : Color.black.opacity(0.15), lineWidth: chosen ? 2.5 : 1))
        .opacity(faded ? 0.35 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Die showing \(value)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A playing card, face down when there is no card to show.
@MainActor
struct CardFaceView: View {
    let card: Int?
    var chosen = false
    var width: CGFloat = 54
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 2) {
            if let card {
                Text(CardFace.rank(card)).font(zalando(.black, width * 0.36))
                Text(CardFace.suit(card)).font(.system(size: width * 0.36))
            }
        }
        .foregroundStyle(card.map(CardFace.isRed) == true ? Color(hex: 0xC22F2F) : Color(hex: 0x141B02))
        .frame(width: width, height: width * 1.42)
        .background(RoundedRectangle(cornerRadius: 9)
            .fill(card == nil ? Brand.accent(scheme) : Color.white))
        .overlay(RoundedRectangle(cornerRadius: 9)
            .strokeBorder(chosen ? Brand.textBrand : Color.black.opacity(0.15), lineWidth: chosen ? 3 : 1))
        .offset(y: chosen ? -8 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.map(CardFace.label) ?? "Face-down card")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Cards side by side, closing up when there are many.
@MainActor
struct CardRow: View {
    let cards: [Int?]

    var body: some View {
        HStack(spacing: cards.count > 5 ? -16 : 6) {
            ForEach(Array(cards.enumerated()), id: \.offset) { CardFaceView(card: $0.element) }
        }
        .frame(minHeight: 77)
    }
}

/// Your score beside theirs.
@MainActor
struct ScorePanel: View {
    let mine: String
    let name: String
    let theirs: String
    let result: String?

    var body: some View {
        HStack(spacing: 10) {
            side("You", mine, lit: result == "won")
            Text("v").font(zalando(.regular, 12)).foregroundStyle(.secondary)
            side(name, theirs, lit: result == "lost")
        }
    }

    private func side(_ who: String, _ score: String, lit: Bool) -> some View {
        VStack(spacing: 4) {
            Text(who).font(zalando(.semibold, 11)).foregroundStyle(.secondary).lineLimit(1)
            Text(score).font(zalando(.black, 18)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(lit ? Brand.sageLight : Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(lit ? Brand.whiteGrape : Color.clear, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
    }
}

@MainActor
struct Verdict: View {
    let text: String
    var good: Bool? = nil

    var body: some View {
        Text(text)
            .font(zalando(.black, 18))
            .foregroundStyle(good == true ? Brand.winGreen : good == false ? Color.red : Color.primary)
            .multilineTextAlignment(.center)
    }
}

/// Invited but not yet playing: accept or decline, or call your own off.
@MainActor
struct InviteButtons: View {
    @ObservedObject var state: AppState
    let contest: any Contest
    @ObservedObject var turn: Turn

    var body: some View {
        VStack(spacing: 8) {
            RulesText(text: "Stakes are taken when the challenge is accepted.")
            if contest.challenger {
                GameButton(title: "Call it off", secondary: true, disabled: turn.busy) { answer(nil) }
            } else {
                HStack(spacing: 10) {
                    GameButton(title: "Accept · \(pounds(contest.stake))", disabled: turn.busy) { answer(true) }
                    GameButton(title: "Decline", secondary: true, disabled: turn.busy) { answer(false) }
                }
            }
        }
    }

    private func answer(_ accept: Bool?) {
        turn.run { try await state.answer(contest, accept: accept) }
    }
}

/// A row for a game under way or finished.
@MainActor
struct ContestRow: View {
    @ObservedObject var state: AppState
    let contest: any Contest
    var showGame = false

    var body: some View {
        Button {
            state.gameRoute = state.route(to: contest)
        } label: {
            HStack(spacing: 12) {
                FriendAvatar(who: contest.withName, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(showGame ? "\(GameKind(rawValue: contest.game)?.title ?? contest.game) · \(contest.withName)"
                                  : contest.withName)
                        .font(zalando(.bold, 13)).lineLimit(1)
                    Text(contest.statusLine).font(zalando(.regular, 11)).foregroundStyle(.secondary)
                }
                Spacer()
                if contest.waitingOnMe {
                    Circle().fill(Color.red).frame(width: 8, height: 8).accessibilityHidden(true)
                }
                Text(pounds(contest.stake)).font(zalando(.bold, 12)).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
