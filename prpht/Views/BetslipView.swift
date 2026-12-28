//
//  BetslipView.swift
//  prpht
//
//  The slip itself: singles list, stake sliders, accumulator block, settlement
//  simulation with per-leg WON/LOST marking. It is presented as a sheet from
//  the bar above the nav (see SportsbookView) rather than being a page — the
//  Betslip page is the sportsbook board.
//

import SwiftUI

struct BalancePill: View {
    @ObservedObject var state: AppState
    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text("Balance")
                .font(zalando(.bold, 8))
                .tracking(1.5)
                .foregroundStyle(.secondary)
            Text(money(state.balance))
                .font(zalando(.bold, 12))
        }
    }
}

struct AccountButton: View {
    @ObservedObject var state: AppState
    @State private var show = false
    var body: some View {
        Button { show = true } label: {
            Image(systemName: "person.crop.circle")
                .font(zalando(.regular, 22))
                .foregroundStyle(Color.secondary)
        }
        .sheet(isPresented: $show) { AccountSheet(state: state) }
    }
}

/// The expanded slip. Presented with a detent so it rises from the bottom and
/// can be flicked back down, like the web demo's translate-y panel.
struct BetSlipSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if state.bets.isEmpty {
                emptyState
            } else {
                slipList
            }
            footer
        }
        .background(
            (scheme == .dark ? Color(white: 0.07) : Color.white)
                .ignoresSafeArea()
        )
    }

    /// Brand-green cap; tapping it drops the sheet, as on the web.
    private var header: some View {
        Button { state.slipExpanded = false } label: {
            HStack(spacing: 10) {
                Text("\(state.bets.count)")
                    .font(zalando(.black, 13))
                    .foregroundStyle(Brand.accent(scheme))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Brand.onAccent))
                Text("Bet slip").font(zalando(.bold, 17))
                Spacer(minLength: 8)
                Text("\(money(state.totalStake)) · Returns \(money(state.totalReturns))")
                    .font(zalando(.semibold, 11))
                    .opacity(0.9)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .bold))
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .foregroundStyle(Brand.onAccent)
            .background(Brand.accent(scheme))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "doc.text.magnifyingglass")
                .font(zalando(.regular, 40))
                .foregroundStyle(.tertiary)
            Text("Your slip is empty")
                .font(zalando(.semibold, 15))
                .foregroundStyle(.secondary)
            Text("Tap any price on the board to add it.")
                .font(zalando(.regular, 13))
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var slipList: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Text(state.hasAcca ? "Singles, optional" : "Single").font(zalando(.bold, 11)).tracking(1.5).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear all") { state.clearSlip() }
                        .font(zalando(.bold, 12))
                        .foregroundStyle(Brand.brandText(scheme))
                }
                .padding(.horizontal, 16)

                if state.hasAcca {
                    AccaBlock(state: state)
                }

                ForEach(state.bets) { bet in
                    SlipRow(bet: bet, state: state)
                }
            }
            .padding(.vertical, 12)
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Total stake").font(zalando(.semibold, 15))
                Spacer()
                Text(money(state.totalStake)).font(zalando(.black, 18))
            }
            Button {
                Task { await state.placeSlip() }
            } label: {
                Group {
                    if state.placing {
                        HStack(spacing: 8) { ProgressView().tint(Brand.onAccent); Text("Placing…") }
                    } else if !state.bets.isEmpty && state.totalStake == 0 {
                        Text("Choose a stake")
                    } else {
                        Text("Place bets · \(money(state.totalStake))")
                    }
                }
                .font(zalando(.bold, 17))
                .foregroundStyle(Brand.onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Brand.accent(scheme)))
            }
            .disabled(state.placing || state.totalStake == 0)
            .opacity(state.totalStake == 0 ? 0.55 : 1)

            Text("Stakes snap to the 5p grid · £1 max. Demo money only. 18+.")
                .font(zalando(.regular, 10))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
        .background(
            (scheme == .dark ? Color(white: 0.07) : Color.white)
                .overlay(alignment: .top) { Divider() }
        )
    }
}

// MARK: - Slip row

struct SlipRow: View {
    let bet: SlipBet
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(bet.selection).font(zalando(.bold, 14))
                    Text(bet.match).font(zalando(.regular, 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(fractionalOdds(bet.odds))
                    .font(zalando(.black, 14))
                    .foregroundStyle(Brand.brandText(scheme))
                Button {
                    withAnimation { state.removeBet(id: bet.id) }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(bet.selection)")
                .disabled(state.placing)
            }

            StakeSlider(value: state.single(bet), minimum: state.hasAcca ? 0 : 0.05,
                        label: "Single stake for \(bet.selection)") {
                state.setStake(betId: bet.id, $0)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.07)))
        .padding(.horizontal, 16)
    }
}

struct StakeSlider: View {
    let value: Double
    let minimum: Double
    let label: String
    let set: (Double) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            Slider(value: Binding(get: { value }, set: set), in: minimum...1, step: 0.05)
                .tint(Brand.accent(scheme))
                .accessibilityLabel(label)
                .accessibilityValue(value > 0 ? money(value) : "Not placed")
            Text(value > 0 ? money(value) : "None")
                .font(zalando(.bold, 13))
                .monospacedDigit()
                .frame(width: 52, alignment: .trailing)
        }
    }
}

// MARK: - Accumulator block

struct AccaBlock: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(state.bets.count)-fold Accumulator")
                        .font(zalando(.bold, 14))
                        .foregroundStyle(Brand.textBrand)
                    Text("All \(state.bets.count) must win")
                        .font(zalando(.semibold, 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(fractionalOdds(state.accaOdds))
                        .font(zalando(.black, 17))
                        .foregroundStyle(Brand.textBrand)
                    Text(state.accaAmount > 0
                         ? "Returns \(money(state.accaOdds * state.accaAmount))" : "Not placed")
                        .font(zalando(.semibold, 10))
                        .foregroundStyle(.secondary)
                }
            }
            StakeSlider(value: state.accaAmount, minimum: 0, label: "Accumulator stake") {
                state.setAccaStake($0)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Brand.sageLight))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Brand.sageBorder))
        .padding(.horizontal, 16)
    }
}
