//
//  DuelBoard.swift
//  prpht
//
//  Penalty Shootout, Plinko and Darts 101. The server holds the stakes, drops
//  the balls, lands the darts and settles; these play out what it says. A port
//  of the web app's duels.js.
//

import SwiftUI

@MainActor
struct DuelBoard: View {
    @ObservedObject var state: AppState
    let id: Int
    @StateObject private var turn = Turn()

    private var duel: Duel? { state.duels.first { $0.id == id } }

    var body: some View {
        if let d = duel {
            VStack(spacing: 14) {
                if d.status == "invited" {
                    RulesText(text: GameKind(rawValue: d.game)?.rules ?? "")
                    Verdict(text: d.statusLine)
                    InviteButtons(state: state, contest: d, turn: turn)
                } else {
                    switch d.game {
                    case "penalty": PenaltyBoard(state: state, duel: d, turn: turn)
                    case "plinko": PlinkoBoard(state: state, duel: d, turn: turn)
                    default: DartsBoard(state: state, duel: d, turn: turn)
                    }
                    if !d.isOpen {
                        Verdict(text: d.statusLine,
                                good: d.result == "won" ? true : d.result == "lost" ? false : nil)
                    }
                }
                FaultText(text: turn.note)
                if !d.isOpen, d.solo == true, let kind = GameKind(rawValue: d.game), kind.solo {
                    GameButton(title: "Play again · £1.00", disabled: turn.busy) {
                        turn.run { state.gameRoute = try await state.startSolo(kind, stake: 100) }
                    }
                }
            }
        } else {
            ProgressView().task { try? await state.loadGames() }
        }
    }
}

extension AppState {
    /// A move carries the count of moves made, so asking again after a lost
    /// reply never plays twice.
    func move(_ duel: Duel, _ what: [String: Any]) async throws -> Duel {
        try await api.ask("duel_play", ["p_id": duel.id, "p_move": what, "p_step": duel.step], as: Duel.self)
    }

    /// Shows the new position, and the money if that ended it.
    func settle(_ v: Duel) async throws {
        put(v)
        if v.status == "settled" {
            Haptic.result(won: v.result == "won")
            try await refreshAccount()
        }
    }
}

// MARK: - Penalties

@MainActor
private struct PenaltyBoard: View {
    @ObservedObject var state: AppState
    let duel: Duel
    @ObservedObject var turn: Turn
    /// Where the ball and keeper have gone: nil while they wait.
    @State private var shot: Int? = nil
    @State private var dive: Int? = nil
    @State private var call = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let sides = ["Left", "Middle", "Right"]

    var body: some View {
        let pen = duel.pen
        let going = duel.status == "active" ? pen?.turn : nil
        VStack(spacing: 12) {
            Verdict(text: head(going))
            pitch
            if let going {
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        GameButton(title: "\(going == "shots" ? "Shoot" : "Dive") \(sides[i].lowercased())",
                                   secondary: true, disabled: turn.busy) { kick(i) }
                    }
                }
            }
            tally("You", pen?.mine ?? [])
            tally(duel.withName, pen?.faced ?? [])
            if going == nil, pen?.mine.contains(where: \.taken) == true {
                HStack(spacing: 10) {
                    GameButton(title: "Watch your shots", secondary: true, disabled: turn.busy) {
                        watch(pen?.mine ?? [])
                    }
                    if pen?.faced.contains(where: \.taken) == true {
                        GameButton(title: "Watch theirs", secondary: true, disabled: turn.busy) {
                            watch(pen?.faced ?? [])
                        }
                    }
                }
            }
        }
    }

    private func head(_ going: String?) -> String {
        let pen = duel.pen
        if going == "shots" { return "Shot \((pen?.mine.count ?? 0) + 1) of 5: where are you putting it?" }
        if going == "dives" { return "\(duel.withName) is shooting. Save \((pen?.faced.count ?? 0) + 1) of 5: which way?" }
        if duel.status == "settled" { return "\(Int(duel.score ?? 0)) – \(Int(duel.theirScore ?? 0))" }
        if pen?.waitingOn == "dives" { return "Waiting for \(duel.withName) to get in goal" }
        if pen?.waitingOn == "shots" { return "Waiting for \(duel.withName) to take their five" }
        return duel.statusLine
    }

    private var pitch: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let x = w * [0.24, 0.5, 0.76][shot ?? 1]
            let saved = shot != nil && shot == dive
            ZStack {
                Color(hex: 0x2F7D3B)
                // the goal
                Path { p in
                    p.move(to: CGPoint(x: w * 0.1, y: h * 0.7))
                    p.addLine(to: CGPoint(x: w * 0.1, y: h * 0.14))
                    p.addLine(to: CGPoint(x: w * 0.9, y: h * 0.14))
                    p.addLine(to: CGPoint(x: w * 0.9, y: h * 0.7))
                }
                .stroke(Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                Image(systemName: "figure.arms.open")
                    .font(.system(size: h * 0.3, weight: .bold))
                    .foregroundStyle(Color(hex: 0xFFD60A))
                    .rotationEffect(.degrees(dive.map { [-60.0, 0, 60][$0] } ?? 0))
                    .position(x: w * (dive.map { [0.27, 0.5, 0.73][$0] } ?? 0.5), y: h * 0.52)
                Circle()
                    .fill(Color.white)
                    .overlay(Image(systemName: "soccerball").resizable().foregroundStyle(Color.black))
                    .frame(width: 24, height: 24)
                    .scaleEffect(shot == nil ? 1 : 0.75)
                    .position(x: shot == nil ? w * 0.5 : x,
                              y: shot == nil ? h * 0.88 : saved ? h * 0.48 : h * 0.3)
                Text(call)
                    .font(zalando(.black, 22))
                    .foregroundStyle(.white)
                    .position(x: w * 0.5, y: h * 0.84)
            }
        }
        .aspectRatio(1.5, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(call.isEmpty ? "Goal, keeper and ball" : call)
    }

    private func tally(_ who: String, _ kicks: [Duel.Kick]) -> some View {
        HStack(spacing: 6) {
            Text("\(who) · \(kicks.filter(\.goal).count)")
                .font(zalando(.semibold, 12))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(0..<5, id: \.self) { i in
                let k = kicks.indices.contains(i) ? kicks[i] : nil
                let mark = k == nil ? "\(i + 1)" : k?.taken != true ? "·" : k?.goal == true ? "●" : "✕"
                Text(mark)
                    .font(zalando(.black, 12))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(k?.goal == true ? Brand.whiteGrape
                                              : k?.taken == true ? Color.red.opacity(0.35) : Color.primary.opacity(0.07)))
                    .accessibilityLabel(k == nil ? "Kick \(i + 1) to come" : k?.taken != true ? "Waiting"
                                        : k?.goal == true ? "Goal" : "Saved")
            }
        }
    }

    /// One kick. The other side of it is nil while nobody has taken it on.
    private func play(shot to: Int?, dive way: Int?) async {
        shot = nil
        dive = nil
        call = ""
        await pause(0.15)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) {
            shot = to
            dive = way
        }
        await pause(0.65)
        if to != nil && way != nil {
            call = to == way ? "Saved!" : "Goal!"
            Haptic.tap()
        } else {
            call = to != nil ? "Shot placed" : "In position"
        }
        await pause(0.8)
    }

    private func kick(_ i: Int) {
        let shooting = duel.pen?.turn == "shots"
        let before = (shooting ? duel.pen?.mine.count : duel.pen?.faced.count) ?? 0
        let key = shooting ? "shot" : "dive"
        turn.run {
            let v = try await state.move(duel, [key: i])
            let kicks = (shooting ? v.pen?.mine : v.pen?.faced) ?? []
            if kicks.indices.contains(before) {
                await play(shot: kicks[before].shot, dive: kicks[before].dive)
            }
            try await state.settle(v)
            shot = nil
            dive = nil
            call = ""
        }
    }

    private func watch(_ kicks: [Duel.Kick]) {
        turn.run {
            for k in kicks where k.taken { await play(shot: k.shot, dive: k.dive) }
            shot = nil
            dive = nil
            call = ""
        }
    }
}

// MARK: - Plinko

@MainActor
private struct PlinkoBoard: View {
    @ObservedObject var state: AppState
    let duel: Duel
    @ObservedObject var turn: Turn
    @State private var aim = 90.0
    @State private var falling: CGPoint? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private let prizes = [50, 10, 30, 5, 100, 5, 30, 10, 50]

    private var balls: [Duel.Ball] { duel.state?.balls ?? [] }
    private var playing: Bool { duel.status == "active" && duel.done != true }
    /// Against the computer you aim once.
    private var locked: Bool { duel.solo == true && !balls.isEmpty }
    private var from: Double { locked ? (balls.first?.x ?? aim) : aim }

    var body: some View {
        VStack(spacing: 10) {
            board
            if playing {
                if duel.solo == true {
                    RulesText(text: locked ? "All three balls drop from your first spot. The computer uses it too."
                                           : "Aim once: all three balls drop from here, yours and the computer’s.")
                }
                if !locked {
                    Slider(value: $aim, in: 5...175, step: 1) { Text("Where to drop the ball") }
                        .disabled(turn.busy)
                }
                GameButton(title: "Drop ball \(min(balls.count + 1, 3)) of 3", disabled: turn.busy, action: drop)
            }
            line("You", balls)
            if let theirs = duel.theirState {
                line(duel.withName, theirs.balls ?? [])
            } else if duel.done == true {
                Verdict(text: "Waiting for \(duel.withName)")
            }
        }
    }

    private var board: some View {
        Canvas { context, size in
            let s = size.width / 180
            func dot(_ x: Double, _ y: Double, _ r: Double, _ colour: Color) {
                context.fill(Path(ellipseIn: CGRect(x: (x - r) * s, y: (y - r) * s, width: 2 * r * s, height: 2 * r * s)),
                             with: .color(colour))
            }
            for i in 0..<8 {
                for k in 0..<(9 - i % 2) {
                    dot(Double(10 + (i % 2) * 10 + 20 * k), Double(30 + 16 * i), 2, .primary.opacity(0.45))
                }
            }
            for (i, prize) in prizes.enumerated() {
                let slot = CGRect(x: (Double(i) * 20 + 1) * s, y: 160 * s, width: 18 * s, height: 18 * s)
                context.fill(Path(roundedRect: slot, cornerRadius: 3 * s), with: .color(Brand.whiteGrape.opacity(0.35)))
                context.draw(Text("\(prize)").font(.system(size: 7 * s, weight: .bold)),
                             at: CGPoint(x: slot.midX, y: slot.midY))
            }
            var inSlot = [Int](repeating: 0, count: 9)
            for ball in balls where ball.slot >= 0 && ball.slot < 9 {
                // the one still falling is not shown landed
                if falling != nil && ball == balls.last { continue }
                dot(Double(ball.slot) * 20 + 10, 155 - Double(inSlot[ball.slot]) * 7, 3.8, .primary)
                inSlot[ball.slot] += 1
            }
            if let falling {
                dot(falling.x, falling.y, 3.8, Color(hex: 0xC22F2F))
            } else if playing {
                dot(from, 8, 3.8, Color(hex: 0xC22F2F))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.05)))
        .accessibilityLabel("Plinko board")
    }

    private func line(_ who: String, _ set: [Duel.Ball]) -> some View {
        HStack {
            Text(who).font(zalando(.semibold, 12)).lineLimit(1)
            Spacer()
            Text("\(set.isEmpty ? "0" : set.map { "\($0.points)" }.joined(separator: " + ")) = \(set.reduce(0) { $0 + $1.points })")
                .font(zalando(.black, 14))
        }
    }

    private func drop() {
        let x = from
        turn.run {
            let had = balls.count
            let v = try await state.move(duel, ["x": Int(x.rounded())])
            if let made = v.state?.balls, made.count > had, let path = made.last?.path, !reduceMotion {
                falling = CGPoint(x: x, y: 8)
                // the board shows the new ball only once it has landed
                state.put(v)
                // thirty points a second
                for point in path where point.count > 1 {
                    falling = CGPoint(x: point[0], y: point[1])
                    await pause(1.0 / 30)
                }
                falling = nil
            }
            Haptic.tap()
            try await state.settle(v)
        }
    }
}

// MARK: - Darts

@MainActor
private struct DartsBoard: View {
    @ObservedObject var state: AppState
    let duel: Duel
    @ObservedObject var turn: Turn
    /// Where the sight stopped across; nil while it is still sweeping that way.
    @State private var across: Double? = nil
    @State private var started = Date()

    private static let numbers = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5]

    private var throwsMade: [Duel.Dart] { duel.state?.throwsMade ?? [] }
    private var left: Int { duel.state?.left ?? 101 }
    private var playing: Bool { duel.status == "active" && duel.done != true }

    var body: some View {
        VStack(spacing: 10) {
            Verdict(text: left == 0 ? "Out in \(throwsMade.count) darts" : "\(left) left")
            RulesText(text: throwsMade.last.map {
                "Dart \(throwsMade.count): \($0.label)\($0.bust == true ? ", too many" : ", \($0.points)")"
            } ?? "Thirty darts at most")
            TimelineView(.animation(paused: !playing || turn.busy)) { time in
                board(sight: value(at: time.date))
            }
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Rectangle())
            .onTapGesture(perform: stop)
            if playing {
                GameButton(title: across == nil ? "Stop across" : "Throw", disabled: turn.busy, action: stop)
            }
            if duel.status == "settled" {
                RulesText(text: "You: \(summary(duel.state))\n\(duel.withName): \(summary(duel.theirState))")
            } else if duel.done == true {
                Verdict(text: "Waiting for \(duel.withName)")
            }
        }
        .onAppear { started = Date() }
    }

    private func summary(_ s: Duel.State?) -> String {
        guard let made = s?.throwsMade, !made.isEmpty else { return "No darts thrown" }
        return s?.left == 0 ? "Out in \(made.count) darts" : "\(s?.left ?? 101) left after \(made.count)"
    }

    private func value(at date: Date) -> Double {
        sin(date.timeIntervalSince(started) / (across == nil ? 0.33 : 0.29)) * 1.05
    }

    private func board(sight: Double) -> some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 244
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ x: Double, _ y: Double, _ r: Double, _ colour: Color) {
                context.fill(Path(ellipseIn: CGRect(x: middle.x + (x - r) * s, y: middle.y + (y - r) * s,
                                                    width: 2 * r * s, height: 2 * r * s)), with: .color(colour))
            }
            for (i, number) in Self.numbers.enumerated() {
                let from = Double(i) * 18 - 9 - 90
                let dark = i % 2 == 0
                func part(_ r0: Double, _ r1: Double, _ colour: Color) {
                    var p = Path()
                    p.addArc(center: middle, radius: r1 * s, startAngle: .degrees(from),
                             endAngle: .degrees(from + 18), clockwise: false)
                    p.addArc(center: middle, radius: r0 * s, startAngle: .degrees(from + 18),
                             endAngle: .degrees(from), clockwise: true)
                    p.closeSubpath()
                    context.fill(p, with: .color(colour))
                }
                let plain = Color(hex: dark ? 0x1B1B1B : 0xEADFC0)
                let ring = Color(hex: dark ? 0xC22F2F : 0x1F7A46)
                part(14, 54, plain); part(66, 88, plain); part(54, 66, ring); part(88, 100, ring)
                let at = Double(i) * .pi / 10
                context.draw(Text("\(number)").font(.system(size: 11 * s, weight: .bold)),
                             at: CGPoint(x: middle.x + 111 * sin(at) * s, y: middle.y - 111 * cos(at) * s))
            }
            circle(0, 0, 14, Color(hex: 0x1F7A46))
            circle(0, 0, 6, Color(hex: 0xC22F2F))
            for dart in throwsMade.suffix(3) {
                circle(dart.x * 100, dart.y * 100, 4, Color(hex: 0xFFD60A))
            }
            if playing {
                func line(_ a: CGPoint, _ b: CGPoint) {
                    var p = Path()
                    p.move(to: a)
                    p.addLine(to: b)
                    context.stroke(p, with: .color(Color(hex: 0xFFD60A)), lineWidth: 2)
                }
                let x = middle.x + (across ?? sight) * 100 * s
                line(CGPoint(x: x, y: middle.y - 118 * s), CGPoint(x: x, y: middle.y + 118 * s))
                if across != nil {
                    let y = middle.y + sight * 100 * s
                    line(CGPoint(x: middle.x - 118 * s, y: y), CGPoint(x: middle.x + 118 * s, y: y))
                }
            }
        }
        .accessibilityLabel("Dartboard")
    }

    private func stop() {
        guard playing, !turn.busy else { return }
        let now = value(at: Date())
        Haptic.tap()
        guard let x = across else {
            across = now
            started = Date()
            return
        }
        let thousandth = { (v: Double) in NSDecimalNumber(string: String(format: "%.3f", v)) }
        turn.run {
            defer { across = nil; started = Date() }
            try await state.settle(try await state.move(duel, ["x": thousandth(x), "y": thousandth(now)]))
        }
    }
}
