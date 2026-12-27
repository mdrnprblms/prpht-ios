//
//  FarkleView.swift
//  prpht
//
//  Six dice, a running turn score, and the only decision that matters: throw
//  what's left, or bank what you have.
//

import SwiftUI

struct FarkleView: View {
    @ObservedObject var vm: FarkleViewModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 14) {
            stage
            recent
            controls
            scoreTable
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

    // MARK: Stage

    private var stage: some View {
        VStack(spacing: 10) {
            readout
            table
        }
        .frame(maxWidth: .infinity)
        .frame(height: 186)
        .overlay(alignment: .top) {
            if let commitment = vm.commitment {
                RoundInfoStrip(commitment: commitment)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: vm.commitment)
    }

    private var readout: some View {
        VStack(spacing: 2) {
            // String(), not interpolation: Text("\(anInt)") is a
            // LocalizedStringKey and comes out grouped as "1,000", which
            // disagreed with the status line and the scoring table below.
            Text(String(vm.turnTotal))
                .font(zalando(.black, 40))
                .monospacedDigit()
                .foregroundStyle(readoutTint)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: vm.turnTotal)

            Text(vm.statusLine)
                .font(zalando(.semibold, 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(height: 30, alignment: .top)

            if vm.phase == .choosing, vm.turnTotal > 0 {
                Text("worth \(money(vm.bankValue))")
                    .font(zalando(.bold, 12))
                    .foregroundStyle(Brand.textBrand)
                    .transition(.opacity)
            } else if let payout = vm.lastPayout, vm.outcome != nil {
                Text(payout > 0 ? "Won \(money(payout))" : "Lost \(money(vm.stake))")
                    .font(zalando(.black, 14))
                    .foregroundStyle(payout > 0 ? Brand.winGreen : Color.red)
                    .transition(.opacity)
            }
        }
        .padding(.top, 20)
    }

    private var readoutTint: Color {
        switch vm.phase {
        case .farkled: return Color.red
        case .banked:  return Brand.winGreen
        default:       return vm.turnTotal > 0 ? Color.primary : Color.secondary
        }
    }

    private var table: some View {
        HStack(spacing: 7) {
            ForEach(Array(vm.dice.enumerated()), id: \.element.id) { index, die in
                Button {
                    vm.toggle(index)
                } label: {
                    DieFace(face: die.face,
                            selected: vm.selection.contains(index),
                            dimmed: vm.phase == .farkled)
                }
                .buttonStyle(.plain)
                .disabled(!vm.isChoosing || vm.tumbling)
                .accessibilityLabel("Die showing \(die.face)")
                .accessibilityAddTraits(vm.selection.contains(index) ? [.isSelected] : [])
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .frame(height: 52)
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: vm.dice.map(\.id))
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: vm.selection)
    }

    // MARK: Recent

    private var recent: some View {
        HStack(spacing: 6) {
            Text("RECENT")
                .font(zalando(.bold, 9))
                .tracking(1.5)
                .foregroundStyle(.secondary)
            if vm.history.isEmpty {
                Text("No turns yet")
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(vm.history.prefix(6).enumerated()), id: \.offset) { _, points in
                    Text(points == 0 ? "FARKLE" : String(points))
                        .font(zalando(.bold, 10))
                        .monospacedDigit()
                        .foregroundStyle(points == 0 ? Color.red : Brand.winGreen)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(
                            Capsule().fill((points == 0 ? Color.red : Brand.winGreen).opacity(0.12))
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
        if vm.isChoosing {
            VStack(spacing: 8) {
                // Outlined rather than filled: "Throw on" below is already the
                // sage secondary, and three solid buttons in a stack read as
                // three equal choices when this one is really a shortcut.
                Button {
                    vm.takeAll()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 12, weight: .bold))
                        Text("Take everything that scores")
                            .font(zalando(.bold, 14))
                    }
                    .foregroundStyle(Brand.textBrand)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .overlay(
                        RoundedRectangle(cornerRadius: MG.controlRadius, style: .continuous)
                            .strokeBorder(Brand.whiteGrape)
                    )
                }
                .buttonStyle(MGPressStyle())
                .disabled(vm.tumbling)
                .opacity(vm.tumbling ? 0.45 : 1)

                HStack(spacing: 8) {
                    secondaryButton(vm.actionTitle) {
                        Task { await vm.primaryAction() }
                    }
                    primaryButton("Bank \(money(vm.bankValue))") {
                        vm.bank()
                    }
                }
            }
        } else {
            primaryButton(vm.actionTitle) {
                Task { await vm.primaryAction() }
            }
        }
    }

    // MARK: Scoring reference

    /// What the dice are actually worth. Farkle's scoring is the one thing a
    /// player cannot infer from the table, and every house plays it slightly
    /// differently — so the rules this game uses are printed rather than
    /// assumed.
    private var scoreTable: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Text("SCORING")
                    .font(zalando(.bold, 9)).tracking(1.5)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                single(1, 100)
                single(5, 50)
            }

            ForEach([[1, 2, 3], [4, 5, 6]], id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { face in
                        HStack(spacing: 5) {
                            HStack(spacing: 2) {
                                ForEach(0..<3, id: \.self) { _ in
                                    DieFace(face: face, size: 13)
                                }
                            }
                            Text(String(face == 1 ? 1000 : face * 100))
                                .font(zalando(.bold, 11))
                                .monospacedDigit()
                                .foregroundStyle(Brand.textBrand)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            Text("Each die after the third doubles the set · straight 1500 · three pairs 1500 · two triplets 2500")
                .font(zalando(.semibold, 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mgCard(radius: 12, padding: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scoring. A single one is 100, a single five is 50. Three of a kind: three ones are 1000, any other face is that face times one hundred. Each die after the third doubles the set. A straight is 1500, three pairs 1500, two triplets 2500.")
    }

    /// One loose die and what it is worth on its own.
    private func single(_ face: Int, _ points: Int) -> some View {
        HStack(spacing: 4) {
            DieFace(face: face, size: 13)
            Text(String(points))
                .font(zalando(.bold, 11))
                .monospacedDigit()
                .foregroundStyle(Brand.textBrand)
        }
    }

    private func primaryButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if vm.phase == .committing {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Brand.onAccent)
                        .scaleEffect(0.8)
                }
                Text(title)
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
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
        .animation(.easeInOut(duration: 0.2), value: enabled)
    }

    private func secondaryButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(zalando(.bold, 17))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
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
        .disabled(!vm.canAct)
        .opacity(vm.canAct ? 1 : 0.55)
        .animation(.easeInOut(duration: 0.2), value: vm.canAct)
    }

    /// The primary button is the bank while a turn is live, and the throw
    /// otherwise, so what enables it changes with the phase.
    private var enabled: Bool {
        vm.isChoosing ? vm.canAct : !vm.isBusy
    }
}

// MARK: - A die

struct DieFace: View {
    let face: Int
    var size: CGFloat = 46
    var selected: Bool = false
    var dimmed: Bool = false

    /// Pip positions on a 3x3 grid, in units of a third of the face.
    private static let pips: [Int: [(CGFloat, CGFloat)]] = [
        1: [(0, 0)],
        2: [(-1, -1), (1, 1)],
        3: [(-1, -1), (0, 0), (1, 1)],
        4: [(-1, -1), (1, -1), (-1, 1), (1, 1)],
        5: [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)],
        6: [(-1, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (1, 1)]
    ]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(selected ? Brand.whiteGrape : Color(light: 0xFFFFFF, dark: 0x16160F))
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(selected ? Brand.whiteGrape : Color.primary.opacity(0.14),
                              lineWidth: selected ? 2 : 1)

            ForEach(Array((Self.pips[face] ?? []).enumerated()), id: \.offset) { _, spot in
                Circle()
                    .fill(selected ? Color(hex: 0x3E5210) : Color.primary.opacity(0.82))
                    .frame(width: size * 0.16, height: size * 0.16)
                    .offset(x: spot.0 * size * 0.26, y: spot.1 * size * 0.26)
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(selected ? 1.06 : 1)
        .offset(y: selected ? -4 : 0)
        .opacity(dimmed ? 0.45 : 1)
        .shadow(color: .black.opacity(selected ? 0.22 : 0.12),
                radius: selected ? 5 : 3, y: selected ? 3 : 2)
    }
}

// MARK: - Previews

#if DEBUG
struct FarkleView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            preview(.idle, "Idle")
            preview(.choosing, "Choosing")
            preview(.farkled, "Farkled")
            preview(.banked, "Banked")
            preview(.choosing, "Choosing · dark").preferredColorScheme(.dark)
        }
    }

    private static func preview(_ state: FarkleViewModel.PreviewState, _ name: String) -> some View {
        ZStack {
            BlobBackgroundView(teamColor: Brand.whiteGrape).ignoresSafeArea()
            FarkleView(vm: .preview(state))
        }
        .previewDisplayName(name)
    }
}
#endif
