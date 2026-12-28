//
//  RouletteTable.swift
//  prpht
//
//  The whole table: 10p chips over it, up to £1 a spin. The server spins and
//  pays.
//

import SwiftUI

private enum Wheel {
    static let order = [0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5,
                        24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26]
    static let reds: Set<Int> = [1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36]

    static func colour(_ n: Int) -> Color {
        n == 0 ? Color(hex: 0x1F7A46) : reds.contains(n) ? Color(hex: 0xC22F2F) : Color(hex: 0x1B1B1B)
    }
    static func name(_ n: Int) -> String { n == 0 ? "green" : reds.contains(n) ? "red" : "black" }
}

@MainActor
private struct WheelDisc: View {
    var body: some View {
        Canvas { context, size in
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2
            let step = 360.0 / 37
            for (i, n) in Wheel.order.enumerated() {
                // pocket 0 is at the top
                let at = Double(i) * step - 90
                var slice = Path()
                slice.move(to: middle)
                slice.addArc(center: middle, radius: radius, startAngle: .degrees(at - step / 2),
                             endAngle: .degrees(at + step / 2), clockwise: false)
                slice.closeSubpath()
                context.fill(slice, with: .color(Wheel.colour(n)))
                var label = context
                label.translateBy(x: middle.x, y: middle.y)
                label.rotate(by: .degrees(Double(i) * step))
                label.draw(Text("\(n)").font(.system(size: radius * 0.085, weight: .bold)).foregroundColor(.white),
                           at: CGPoint(x: 0, y: -radius * 0.88))
            }
            let inner = CGRect(x: middle.x - radius * 0.62, y: middle.y - radius * 0.62,
                               width: radius * 1.24, height: radius * 1.24)
            context.fill(Path(ellipseIn: inner), with: .color(Color(hex: 0x3E5210)))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

@MainActor
struct RouletteTableGame: View {
    @ObservedObject var state: AppState
    @StateObject private var turn = Turn()
    @State private var chips: [String: Int] = [:]
    @State private var placed: [String] = []
    @State private var spin = 0.0
    @State private var result: Round? = nil
    @State private var spinning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var total: Int { chips.values.reduce(0, +) }
    private var short: Bool { Double(total) / 100 > state.balance }

    var body: some View {
        VStack(spacing: 10) {
            wheel
            if let result, !spinning, let pocket = result.pocket {
                let back = result.payout ?? 0
                Verdict(text: "\(pocket) \(Wheel.name(pocket)). " + (back > 0 ? "\(pounds(back)) back from \(pounds(result.stake))" : "No win this time"),
                        good: back > result.stake ? true : back == 0 ? false : nil)
            } else {
                Verdict(text: spinning ? "No more bets" : total > 0 ? "\(pounds(total)) on the table" : "Tap a spot to put 10p on it")
            }
            table
            HStack(spacing: 8) {
                GameButton(title: "Undo", secondary: true, disabled: spinning || placed.isEmpty, action: undo)
                GameButton(title: "Clear", secondary: true, disabled: spinning || total == 0) {
                    chips = [:]
                    placed = []
                }
                GameButton(title: short ? "Not enough" : total > 0 ? "Spin \(pounds(total))" : "Spin",
                           disabled: spinning || total == 0 || short, action: go)
            }
            FaultText(text: turn.note)
            RulesText(text: GameKind.roulette.rules + " Pretend money.")
        }
    }

    private var wheel: some View {
        WheelDisc()
            .rotationEffect(.degrees(spin))
            .overlay(alignment: .top) {
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Brand.whiteGrape)
                    .offset(y: -8)
            }
            .frame(width: 210, height: 210)
            .padding(.top, 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(result?.pocket.map { "Wheel landed on \($0) \(Wheel.name($0))" } ?? "Roulette wheel")
    }

    private var table: some View {
        VStack(spacing: 3) {
            spot("n0", "0", fill: Wheel.colour(0))
            ForEach(0..<12, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(1...3, id: \.self) { column in
                        let n = row * 3 + column
                        spot("n\(n)", "\(n)", fill: Wheel.colour(n))
                    }
                }
            }
            HStack(spacing: 3) {
                ForEach(1...3, id: \.self) { spot("col\($0)", "2 to 1") }
            }
            HStack(spacing: 3) {
                spot("dz1", "1st 12"); spot("dz2", "2nd 12"); spot("dz3", "3rd 12")
            }
            HStack(spacing: 3) {
                spot("half1", "1–18"); spot("even", "Even"); spot("red", "Red", fill: Wheel.colour(1))
            }
            HStack(spacing: 3) {
                spot("black", "Black", fill: Wheel.colour(2)); spot("odd", "Odd"); spot("half2", "19–36")
            }
        }
        .padding(6)
        // the prpht green, as on the web
        .background(RoundedRectangle(cornerRadius: 12).fill(Brand.whiteGrape))
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private func spot(_ id: String, _ label: String, fill: Color = Color(hex: 0x55702A)) -> some View {
        let on = chips[id] ?? 0
        let won = !spinning && result?.pocket.map { "n\($0)" } == id
        return Button { put(id) } label: {
            Text(label)
                .font(zalando(.bold, 13))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 6).fill(fill))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(won ? Color.yellow : .clear, lineWidth: 3))
                .overlay(alignment: .trailing) {
                    if on > 0 {
                        Text(on < 100 ? "\(on)" : "£1")
                            .font(zalando(.black, 10))
                            .foregroundStyle(Brand.onAccent)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color(hex: 0xFFD60A)))
                            .padding(.trailing, 4)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(spinning)
        .accessibilityLabel(on > 0 ? "\(label), \(pounds(on)) on it" : label)
    }

    private func put(_ id: String) {
        guard total < 100 else {
            turn.note = "£1.00 is the most on one spin"
            return
        }
        turn.note = ""
        result = nil
        chips[id, default: 0] += 10
        placed.append(id)
        Haptic.tap()
    }

    private func undo() {
        guard let id = placed.popLast() else { return }
        let left = (chips[id] ?? 0) - 10
        chips[id] = left > 0 ? left : nil
        turn.note = ""
    }

    private func go() {
        spinning = true
        result = nil
        turn.run {
            defer { spinning = false }
            let v = try await state.api.ask("play_roulette_table",
                                            ["p_chips": chips, "p_key": UUID().uuidString], as: Round.self)
            // bring the landed pocket round to the pointer at the top
            let i = Wheel.order.firstIndex(of: v.pocket ?? 0) ?? 0
            let want = (360 - Double(i) * 360 / 37).truncatingRemainder(dividingBy: 360)
            let base = spin + 5 * 360
            let extra = (want - base.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
            if reduceMotion {
                spin = base + extra
            } else {
                withAnimation(.timingCurve(0.15, 0.7, 0.2, 1, duration: 3.2)) { spin = base + extra }
                await pause(3.3)
            }
            result = v
            Haptic.result(won: (v.payout ?? 0) > 0)
            try await state.refreshAccount()
        }
    }
}
