//
//  RouletteView.swift
//  prpht
//
//  The £1 wheel. Single-zero European layout, colour bets only.
//

import SwiftUI

struct RouletteView: View {
    @ObservedObject var vm: RouletteViewModel
    @Environment(\.colorScheme) private var scheme
    @Namespace private var thumb

    var body: some View {
        VStack(spacing: 12) {
            stage
            recent
            betPicker
            stakeLine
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
            wheel
                .offset(y: vm.showSummary ? -26 : 0)
                .accessibilityLabel(wheelAccessibilityLabel)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 258)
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

    private var wheel: some View {
        // Sized to the vertical room the card can spare rather than to the
        // width, which has plenty: everything below the stage was tightened to
        // buy these extra points.
        let diameter: CGFloat = 230
        return ZStack {
            // The face is static art: only the transform below animates, so a
            // spin costs no redraws of the thirty-seven pockets.
            RouletteWheelFace()
                .frame(width: diameter, height: diameter)
                .rotationEffect(.degrees(vm.rotation))

            // Ball, carried on its own rotation the other way round.
            Circle()
                .fill(Color.white)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                .frame(width: 11, height: 11)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .offset(y: -diameter * 0.31)
                .frame(width: diameter, height: diameter)
                .rotationEffect(.degrees(vm.ballAngle))

            hub(diameter: diameter)
        }
        .frame(width: diameter, height: diameter)
    }

    private func hub(diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(Brand.sageLight)
                .overlay(Circle().strokeBorder(Brand.sageBorder, lineWidth: 1))
            if let number = vm.hubNumber, let result = vm.result {
                VStack(spacing: 0) {
                    Text(number)
                        .font(zalando(.black, 36))
                        .foregroundStyle(pocketInk(result.colour))
                    Text(colourLabel(result.colour).uppercased())
                        .font(zalando(.bold, 9))
                        .tracking(1.5)
                        .foregroundStyle(.secondary)
                }
                .transition(.scale.combined(with: .opacity))
            } else {
                Image(.logo)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .foregroundStyle(Brand.textBrand)
                    .frame(width: diameter * 0.20)
            }
        }
        .frame(width: diameter * 0.42, height: diameter * 0.42)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: vm.hubNumber)
    }

    private func summary(_ result: RoulettePayload) -> some View {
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
                Text("\(result.pocket) \(colourLabel(result.colour)) · you backed \(result.bet.label)")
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

    // MARK: Recent

    private var recent: some View {
        HStack(spacing: 6) {
            Text("RECENT")
                .font(zalando(.bold, 9))
                .tracking(1.5)
                .foregroundStyle(.secondary)
            if vm.history.isEmpty {
                Text("No spins yet")
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(vm.history.prefix(7).enumerated()), id: \.offset) { _, pocket in
                    Text("\(pocket)")
                        .font(zalando(.bold, 11))
                        .monospacedDigit()
                        .foregroundStyle(pocketInk(RouletteWheel.colour(of: pocket)))
                        .frame(minWidth: 22)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(pocketFill(RouletteWheel.colour(of: pocket)).opacity(0.16))
                        )
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .accessibilityHidden(true)
    }

    // MARK: Bet picker

    private var betPicker: some View {
        // Two rows rather than one: six bets on a single row leaves each chip
        // too narrow for "13-24 3x", and stacking the label over the
        // multiplier would cost the wheel another twenty points of height.
        VStack(spacing: 4) {
            betRow([.red, .black, .zero])
            betRow([.low, .middle, .high])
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
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: vm.bet)
        .accessibilityLabel("Bet")
    }

    private func betRow(_ options: [RouletteBet]) -> some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let selected = vm.bet == option
                Button {
                    vm.select(option)
                } label: {
                    HStack(spacing: 4) {
                        Text(option.label)
                            .font(zalando(.bold, 13))
                        Text(String(format: "%gx", option.multiplier))
                            .font(zalando(.semibold, 10))
                            .opacity(0.72)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(selected ? (option == .zero ? Brand.onAccent : .white) : Color.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(chipColour(option))
                                .matchedGeometryEffect(id: "thumb", in: thumb)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(option.label), covers \(option.coverage) of thirty-seven pockets, pays \(String(format: "%g", option.multiplier)) times")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
    }

    // MARK: Terms

    /// One line rather than the coin flip's three-column block. Each chip in
    /// the picker already prints its own multiplier, so the tall version spent
    /// forty points restating it — points the wheel wanted.
    private var stakeLine: some View {
        HStack(spacing: 5) {
            Text(money(vm.stake))
                .font(zalando(.black, 13))
            Text("on \(vm.bet.label.lowercased())")
                .font(zalando(.semibold, 12))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text("RETURNS")
                .font(zalando(.bold, 9))
                .tracking(1.5)
                .foregroundStyle(.secondary)
            Text(money(vm.potentialReturn))
                .font(zalando(.black, 13))
                .foregroundStyle(Brand.textBrand)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    // MARK: Action

    private var actionButton: some View {
        Button {
            Task { await vm.spin() }
        } label: {
            HStack(spacing: 8) {
                if vm.phase == .committing {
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
        .disabled(!vm.canSpin)
        .opacity(vm.canSpin ? 1 : 0.55)
        .animation(.easeInOut(duration: 0.2), value: vm.canSpin)
    }

    private var wheelAccessibilityLabel: String {
        guard let result = vm.result, vm.phase == .settled else {
            return "Roulette wheel, ready to spin. Backing \(vm.bet.label)."
        }
        return "Ball landed in \(result.pocket) \(colourLabel(result.colour)). You backed \(result.bet.label)."
    }

    private func chipColour(_ bet: RouletteBet) -> Color {
        switch bet {
        case .red:   return MGRoulette.red
        case .black: return MGRoulette.black
        case .zero:  return Brand.accent(scheme)
        // The spreads share a neutral: they cut across the colours, so
        // borrowing either one would misread as a colour bet.
        default:     return MGRoulette.spread
        }
    }

    private func colourLabel(_ colour: RouletteColour) -> String {
        switch colour {
        case .red:   return "Red"
        case .black: return "Black"
        case .green: return "Green"
        }
    }

    private func pocketFill(_ colour: RouletteColour) -> Color {
        switch colour {
        case .red:   return MGRoulette.red
        case .black: return MGRoulette.black
        case .green: return Brand.whiteGrape
        }
    }

    /// Ink for a pocket number printed on the card rather than on the wheel,
    /// where the black would vanish into a dark background.
    private func pocketInk(_ colour: RouletteColour) -> Color {
        switch colour {
        case .red:   return MGRoulette.red
        case .black: return Color.primary
        case .green: return Brand.textBrand
        }
    }
}

// MARK: - Wheel face

/// Palette for the felt. Kept out of `Brand` because it is table dressing, not
/// a brand token — the only house colour on the wheel is the green zero.
enum MGRoulette {
    static let red   = Color(light: 0xB3282D, dark: 0xD44A44)
    static let black = Color(light: 0x1B1B1B, dark: 0x111111)
    static let rim   = Color(light: 0xE4DCC6, dark: 0x3A3524)
    /// Chip colour for the three spreads, which belong to no pocket colour.
    static let spread = Color(light: 0x4A5568, dark: 0x5B6676)
}

/// The static wheel art: thirty-seven pockets in the European order, drawn
/// once. The spin is applied as a rotation by the caller, so this never
/// redraws while the wheel is turning.
struct RouletteWheelFace: View {

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let centre = CGPoint(x: rect.midX, y: rect.midY)
            let radius = min(rect.width, rect.height) / 2
            let step = 360.0 / Double(RouletteWheel.pockets.count)

            // Outer rim.
            context.fill(Path(ellipseIn: rect), with: .color(MGRoulette.rim))

            let inner = rect.insetBy(dx: radius * 0.06, dy: radius * 0.06)
            let innerRadius = min(inner.width, inner.height) / 2

            for (i, pocket) in RouletteWheel.pockets.enumerated() {
                // Index 0 sits at twelve o'clock, which is where the ball rests
                // at angle zero — the two have to agree for the landing maths.
                let mid = Double(i) * step - 90
                var wedge = Path()
                wedge.move(to: centre)
                wedge.addArc(center: centre, radius: innerRadius,
                             startAngle: .degrees(mid - step / 2),
                             endAngle: .degrees(mid + step / 2),
                             clockwise: false)
                wedge.closeSubpath()
                context.fill(wedge, with: .color(fill(for: pocket)))
                context.stroke(wedge, with: .color(.black.opacity(0.18)), lineWidth: 0.5)
            }

            // Pocket numbers, each turned to face out of the wheel.
            for (i, pocket) in RouletteWheel.pockets.enumerated() {
                var ring = context
                ring.translateBy(x: centre.x, y: centre.y)
                ring.rotate(by: .degrees(Double(i) * step))
                // foregroundColor, not foregroundStyle: styling a Text value
                // for a Canvas to resolve is iOS 17, and the target is 16.
                ring.draw(Text("\(pocket)")
                            .font(.system(size: radius * 0.115, weight: .bold))
                            .foregroundColor(.white),
                          at: CGPoint(x: 0, y: -innerRadius * 0.84))
            }

            // Ball track: the darker band the ball runs in before it drops.
            let track = rect.insetBy(dx: radius * 0.26, dy: radius * 0.26)
            context.stroke(Path(ellipseIn: track),
                           with: .color(.black.opacity(0.16)), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }

    private func fill(for pocket: Int) -> Color {
        switch RouletteWheel.colour(of: pocket) {
        case .red:   return MGRoulette.red
        case .black: return MGRoulette.black
        // The one house colour on the felt.
        case .green: return Brand.whiteGrape
        }
    }
}

// MARK: - Previews

#if DEBUG
struct RouletteView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            preview(.idle, "Idle")
            preview(.win, "Win")
            preview(.loss, "Loss")
            preview(.idle, "Idle · dark").preferredColorScheme(.dark)
        }
    }

    private static func preview(_ state: RouletteViewModel.PreviewState, _ name: String) -> some View {
        ZStack {
            BlobBackgroundView(teamColor: Brand.whiteGrape).ignoresSafeArea()
            RouletteView(vm: .preview(state))
        }
        .previewDisplayName(name)
    }
}
#endif
