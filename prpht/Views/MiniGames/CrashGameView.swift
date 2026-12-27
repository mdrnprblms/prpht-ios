//
//  CrashGameView.swift
//  prpht
//
//  The prpht Multiplier. A vector curve drawn in Canvas, a large centre
//  readout, and one button that changes meaning with the round.
//

import SwiftUI

struct CrashGameView: View {
    @ObservedObject var vm: CrashGameViewModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            board
            historyStrip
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
        .onDisappear { vm.suspend() }
    }

    // MARK: Board

    private var board: some View {
        ZStack {
            MultiplierCurve(samples: vm.samples,
                            current: vm.multiplier,
                            tint: curveTint,
                            live: vm.isRunning)
                .padding(.top, 40)
                .padding(.bottom, 4)

            readout
        }
        // Fixed, and sized so board + head + button sit comfortably inside a
        // feed page once the app header and the nav bar have taken their share.
        .frame(height: 268)
        .frame(maxWidth: .infinity)
        .mgCard(radius: MG.cardRadius, padding: 14)
        // Red wash on bust, fading out rather than snapping off.
        .overlay(
            RoundedRectangle(cornerRadius: MG.cardRadius, style: .continuous)
                .fill(Color.red.opacity(Double(vm.flash) * 0.10))
                .allowsHitTesting(false)
        )
        .overlay(alignment: .topLeading) {
            if let commitment = vm.commitment {
                RoundInfoStrip(commitment: commitment)
                    .padding(14)
                    .transition(.opacity)
            }
        }
        .modifier(MGShake(progress: reduceMotion ? 0 : vm.shake))
        .animation(.easeInOut(duration: 0.25), value: vm.commitment)
    }

    private var readout: some View {
        VStack(spacing: 6) {
            Text(vm.multiplierText(vm.multiplier))
                .font(zalando(.black, 52))
                .monospacedDigit()
                .foregroundStyle(readoutColor)

            Group {
                switch vm.phase {
                case .idle:
                    Text("Commit \(money(vm.stake)) to open a round")
                case .arming:
                    Text("Opening round…")
                case .running:
                    Text("Cash out worth \(money(vm.payout))")
                case .cashedOut:
                    Text("Cashed out · \(money(vm.lastPayout ?? 0)) returned")
                case .crashed:
                    Text("Crashed at \(vm.multiplierText(vm.crashPoint ?? vm.multiplier))")
                }
            }
            .font(zalando(.semibold, 12))
            .foregroundStyle(vm.phase == .crashed ? Color.red : Color.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(readoutAccessibilityLabel)
    }

    private var readoutColor: Color {
        switch vm.phase {
        case .crashed:       return Color.red
        case .cashedOut:     return Brand.winGreen
        case .running:       return Brand.textBrand
        case .idle, .arming: return Color.secondary
        }
    }

    private var curveTint: Color {
        switch vm.phase {
        case .crashed:   return Color.red
        case .cashedOut: return Brand.winGreen
        default:         return Brand.accent(scheme)
        }
    }

    // MARK: History

    private var historyStrip: some View {
        HStack(spacing: 6) {
            Text("RECENT")
                .font(zalando(.bold, 9))
                .tracking(1.5)
                .foregroundStyle(.secondary)

            if vm.history.isEmpty {
                Text("No rounds yet")
                    .font(zalando(.semibold, 11))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(vm.history.prefix(6).enumerated()), id: \.offset) { _, point in
                    Text(String(format: "%.2fx", point))
                        .font(zalando(.bold, 10))
                        .monospacedDigit()
                        // Under 2x is the bulk of the distribution, so it reads
                        // as the neutral case rather than as a bad one.
                        .foregroundStyle(point >= 2 ? Brand.textBrand : Color.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(point >= 2 ? Brand.sageLight
                                                              : Color.primary.opacity(0.05)))
                }
            }
            Spacer(minLength: 0)
        }
        .frame(height: 24)
        .accessibilityElement(children: .combine)
    }

    // MARK: Action

    private var actionButton: some View {
        Button {
            Task { await vm.primaryAction() }
        } label: {
            HStack(spacing: 8) {
                if vm.isArming {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Brand.onAccent)
                        .scaleEffect(0.8)
                }
                // No .monospacedDigit() here: the Zalando faces widen the
                // space glyph under that feature, which tears "Play again" in
                // half. It is only safe on space-free numeric runs.
                Text(vm.actionTitle)
                    .font(zalando(.bold, 17))
            }
            .foregroundStyle(Brand.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: MG.controlRadius, style: .continuous)
                    .fill(actionFill)
            )
        }
        .buttonStyle(MGPressStyle())
        .disabled(!vm.actionEnabled)
        .opacity(vm.actionEnabled ? 1 : 0.55)
        .animation(.easeInOut(duration: 0.2), value: vm.phase)
    }

    /// Cashing out is the one green action in the app — everywhere else the
    /// accent carries the primary button.
    private var actionFill: Color {
        vm.phase == .running ? Brand.winGreen : Brand.accent(scheme)
    }

    private var readoutAccessibilityLabel: String {
        switch vm.phase {
        case .idle:      return "Multiplier ready. Commit \(money(vm.stake)) to open a round."
        case .arming:    return "Opening round."
        case .running:   return "Multiplier \(vm.multiplierText(vm.multiplier)), cash out worth \(money(vm.payout))."
        case .cashedOut: return "Cashed out at \(vm.multiplierText(vm.multiplier)), \(money(vm.lastPayout ?? 0)) returned."
        case .crashed:   return "Round crashed at \(vm.multiplierText(vm.crashPoint ?? vm.multiplier))."
        }
    }
}

// MARK: - The curve

/// Vector plot of the round so far. Both axes auto-scale to the live window,
/// which keeps the curve's shape constant as the numbers grow — the same trick
/// that stops the line running off the top of the card at 9x.
struct MultiplierCurve: View {
    let samples: [CGPoint]
    let current: Double
    let tint: Color
    let live: Bool

    /// Seconds of curve visible before the head pins to the right edge. Short
    /// rounds are the common case, so this is deliberately tight — a wider
    /// floor leaves a stub of curve in the corner of an otherwise empty card.
    private let minimumWindow: Double = 1.5
    /// Headroom above the current multiplier, so the head never touches the top.
    private let headroom: Double = 1.14

    /// Sits in the middle of the glowing head. Pure white on the light card,
    /// the palette's anchor black on the dark one.
    private let headCore = Color(light: 0xFFFFFF, dark: 0x040403)

    var body: some View {
        Canvas { context, size in
            // Inset generously on x: the head's outer glow is 16pt, and
            // `drawingGroup` clips, so a tighter margin shears the dot in half
            // once it pins to the right edge.
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 18, dy: 10)
            guard rect.width > 0, rect.height > 0 else { return }

            let xMax = max(samples.last?.x ?? 0, minimumWindow)
            let yMax = max(current * headroom, 1.6)

            func project(_ point: CGPoint) -> CGPoint {
                CGPoint(x: rect.minX + (point.x / xMax) * rect.width,
                        y: rect.maxY - ((point.y - 1) / (yMax - 1)) * rect.height)
            }

            // Baseline at 1.00x.
            var baseline = Path()
            baseline.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            baseline.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            context.stroke(baseline, with: .color(Color.primary.opacity(0.12)),
                           style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

            guard samples.count > 1 else { return }
            let points = samples.map(project)

            var line = Path()
            line.addLines(points)

            // Soft area fill under the curve. Kept faint — it reads as depth,
            // not as a gradient effect.
            var area = line
            area.addLine(to: CGPoint(x: points[points.count - 1].x, y: rect.maxY))
            area.addLine(to: CGPoint(x: points[0].x, y: rect.maxY))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(
                Gradient(colors: [tint.opacity(0.18), tint.opacity(0)]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)))

            context.stroke(line, with: .color(tint),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))

            // Glowing head: concentric discs rather than a blur filter, which
            // is far cheaper to composite every frame.
            guard let head = points.last else { return }
            for (radius, opacity) in [(16.0, 0.10), (10.0, 0.18), (6.0, 1.0)] {
                let box = CGRect(x: head.x - radius, y: head.y - radius,
                                 width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: box), with: .color(tint.opacity(opacity)))
            }
            let core = CGRect(x: head.x - 2.5, y: head.y - 2.5, width: 5, height: 5)
            context.fill(Path(ellipseIn: core), with: .color(headCore))
        }
        // Deliberately no `drawingGroup`: Canvas already draws through the same
        // renderer, so all it added here was an offscreen buffer allocated and
        // composited on every one of the sixty frames a second this redraws at.
        .accessibilityHidden(true)
    }
}

// MARK: - Previews

#if DEBUG
struct CrashGameView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            preview(.idle, "Idle")
            preview(.running, "Running")
            preview(.cashedOut, "Cashed out")
            preview(.crashed, "Crashed")
            preview(.running, "Running · dark").preferredColorScheme(.dark)
        }
    }

    private static func preview(_ state: CrashGameViewModel.PreviewState,
                                _ name: String) -> some View {
        ZStack {
            BlobBackgroundView(teamColor: Brand.whiteGrape).ignoresSafeArea()
            CrashGameView(vm: .preview(state))
        }
        .previewDisplayName(name)
    }
}
#endif
