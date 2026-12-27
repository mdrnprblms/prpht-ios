//
//  CoinFlipView.swift
//  prpht
//
//  The £1 coin flip. Flat vector token, 3D rotation about the X axis, landing
//  on the face the RGS already picked.
//

import SwiftUI

struct CoinFlipView: View {
    @ObservedObject var vm: CoinFlipViewModel
    @Environment(\.colorScheme) private var scheme
    @Namespace private var thumb

    var body: some View {
        VStack(spacing: 20) {
            stage
            callPicker
            terms
            actionButton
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
        ZStack {
            CoinToken(angle: vm.rotation, diameter: 190)
                // Nudged clear of the summary card, which shares the stage.
                .offset(y: vm.showSummary ? -26 : 0)
                .accessibilityLabel(coinAccessibilityLabel)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 262)
        .overlay(alignment: .bottom) {
            if vm.showSummary, let result = vm.result {
                summary(result)
                    .transition(UIAccessibility.isReduceMotionEnabled ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            if let commitment = vm.commitment {
                RoundInfoStrip(commitment: commitment)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: vm.commitment)
    }

    private func summary(_ result: CoinFlipPayload) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(result.won ? Brand.winGreen.opacity(0.14) : Color.red.opacity(0.10))
                Image(systemName: result.won ? "arrow.up.right" : "arrow.down.right")
                    .font(zalando(.black, 13))
                    .foregroundStyle(result.won ? Brand.winGreen : Color.red)
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(result.won ? "Won \(money(result.payout))" : "Lost \(money(result.stake))")
                    .font(zalando(.black, 15))
                    .foregroundStyle(result.won ? Brand.winGreen : Color.red)
                Text("Landed \(result.landed.label) · you called \(result.call.label)")
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(result.won ? Brand.winGreen.opacity(0.08) : Color.red.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07))
        )
        .onTapGesture { vm.dismissSummary() }
        .accessibilityElement(children: .combine)
    }

    // MARK: Call picker

    private var callPicker: some View {
        HStack(spacing: 4) {
            ForEach(CoinFace.allCases) { face in
                let selected = vm.call == face
                Button {
                    vm.select(face)
                } label: {
                    Text(face.label)
                        .font(zalando(.bold, 15))
                        .foregroundStyle(selected ? Brand.onAccent : Color.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Brand.accent(scheme))
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06))
        )
        .opacity(vm.isBusy ? 0.5 : 1)
        .disabled(vm.isBusy)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: vm.call)
        .accessibilityLabel("Call")
    }

    // MARK: Terms

    private var terms: some View {
        HStack {
            term("Stake", money(vm.stake))
            Spacer()
            term("Multiplier", String(format: "%.2fx", MG.coinFlipMultiplier))
            Spacer()
            term("Returns", money(vm.potentialReturn), emphasised: true)
        }
        .padding(.horizontal, 4)
    }

    private func term(_ label: String, _ value: String, emphasised: Bool = false) -> some View {
        VStack(spacing: 3) {
            Text(label.uppercased())
                .font(zalando(.bold, 9))
                .tracking(1.5)
                .foregroundStyle(.secondary)
            Text(value)
                .font(zalando(.black, 15))
                .foregroundStyle(emphasised ? Brand.textBrand : Color.primary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Action

    private var actionButton: some View {
        Button {
            Task { await vm.flip() }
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
        .disabled(!vm.canFlip)
        .opacity(vm.canFlip ? 1 : 0.55)
        .animation(.easeInOut(duration: 0.2), value: vm.canFlip)
    }

    private var coinAccessibilityLabel: String {
        guard let result = vm.result, vm.phase == .settled else {
            return "Coin, ready to flip. Calling \(vm.call.label)."
        }
        return "Coin landed \(result.landed.label). You called \(result.call.label)."
    }
}

// MARK: - The token
//
// Conforms to Animatable so `body` is re-evaluated with the *interpolated*
// angle on every frame of the spin. Reading the view model's `rotation`
// directly would not work: that property jumps straight to its final value and
// only the rendered transform is interpolated, so the face swap would happen
// on the first frame instead of at the halfway turn.

struct CoinToken: View, Animatable {
    var angle: Double
    var diameter: CGFloat

    @Environment(\.colorScheme) private var scheme

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        // cos of the rotation is positive on the half-turn where the front face
        // points at the camera. |cos| doubles as the edge-on foreshortening,
        // which the cast shadow follows.
        let cosine = cos(angle * .pi / 180)
        let front = cosine >= 0

        ZStack {
            face(.heads).opacity(front ? 1 : 0)
            face(.tails)
                // Pre-flipped so the back reads upright once the coin turns
                // over, rather than mirrored.
                .rotation3DEffect(.degrees(180), axis: (x: 1, y: 0, z: 0))
                .opacity(front ? 0 : 1)
        }
        .frame(width: diameter, height: diameter)
        .rotation3DEffect(.degrees(angle), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
        .background(alignment: .bottom) {
            Ellipse()
                .fill(Color.black.opacity(scheme == .dark ? 0.35 : 0.12))
                .frame(width: diameter * 0.62, height: 12)
                .scaleEffect(x: 1, y: max(0.25, abs(cosine)), anchor: .center)
                .blur(radius: 7)
                .offset(y: 26)
        }
    }

    @ViewBuilder
    private func face(_ side: CoinFace) -> some View {
        switch side {
        case .heads:
            ZStack {
                Circle().fill(Brand.sageLight)
                Circle().strokeBorder(Brand.accent(scheme), lineWidth: 5)
                Circle()
                    .strokeBorder(Brand.sageBorder, lineWidth: 1)
                    .padding(14)
                VStack(spacing: 9) {
                    // The real mark rather than the wordmark set in Zalando:
                    // the logo is a drawn glyph, not the typeface, so setting
                    // "prpht" in text only ever approximated it. Template
                    // rendering keeps the coin's olive-on-sage contrast — the
                    // asset's own green is too close to the sage face.
                    Image(.logo)
                        .resizable()
                        .renderingMode(.template)
                        .scaledToFit()
                        .foregroundStyle(Brand.textBrand)
                        .frame(width: diameter * 0.48)
                    Text("HEADS")
                        .font(zalando(.bold, diameter * 0.05))
                        .tracking(3)
                        .foregroundStyle(.secondary)
                }
            }
        case .tails:
            ZStack {
                Circle().fill(Brand.accent(scheme))
                Circle()
                    .strokeBorder(Brand.orbInk.opacity(0.28), lineWidth: 1)
                    .padding(14)
                VStack(spacing: 4) {
                    Text("£1")
                        .font(zalando(.black, diameter * 0.24))
                        .foregroundStyle(Brand.orbInk)
                    Text("TAILS")
                        .font(zalando(.bold, diameter * 0.05))
                        .tracking(3)
                        .foregroundStyle(Brand.orbInk.opacity(0.7))
                }
            }
        }
    }
}

// MARK: - Shared bits

/// Tactile press feedback for the big action buttons.
struct MGPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// The provably-fair strip: round id and the seed hash committed to up front.
/// Set monospaced rather than in Zalando — it is machine data, and the
/// expanded face is unreadable at this size in a run of hex.
struct RoundInfoStrip: View {
    let commitment: RGSCommitment

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield")
                .font(.system(size: 9, weight: .bold))
            Text("ROUND \(commitment.shortRoundID)")
            Text("·")
            Text("SEED \(commitment.shortHash)")
        }
        .font(.system(size: 9, weight: .semibold, design: .monospaced))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Brand.sageLight))
        .overlay(Capsule().strokeBorder(Brand.sageBorder))
        .accessibilityLabel("Round \(commitment.shortRoundID), server seed committed")
    }
}

// MARK: - Previews

#if DEBUG
struct CoinFlipView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            preview(.idle, "Idle")
            preview(.committing, "Awaiting RGS")
            preview(.win, "Win")
            preview(.loss, "Loss")
            preview(.win, "Win · dark").preferredColorScheme(.dark)
        }
    }

    private static func preview(_ state: CoinFlipViewModel.PreviewState,
                                _ name: String) -> some View {
        ZStack {
            BlobBackgroundView(teamColor: Brand.whiteGrape).ignoresSafeArea()
            CoinFlipView(vm: .preview(state))
        }
        .previewDisplayName(name)
    }
}
#endif
