//
//  Sheets.swift
//  prpht
//
//  Modal sheets: account, prediction-market history graph, new group bet,
//  chat thread. All slide up from the bottom (iOS sheet default).
//

import SwiftUI

// MARK: - Account

private let movementNames = ["stake": "Bet placed", "return": "Stake returned", "winnings": "Winnings",
                             "welcome": "Welcome credit", "allowance": "Weekly credit",
                             "refill": "Top-up", "adjustment": "Adjustment"]

private func shortDate(_ text: String) -> String {
    serverDate(text)?.formatted(.dateTime.day().month(.abbreviated).year()) ?? ""
}

struct AccountSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @AppStorage(appearanceStorageKey) private var appearance: AppearanceMode = .system
    @State private var invite: String? = nil
    @State private var export: URL? = nil
    @State private var confirmDelete = false
    @State private var enterCode = false
    @State private var code = ""

    private var account: MyAccount { state.account }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        ZCircle(letter: String(account.displayName.prefix(1)).uppercased(),
                                colorHex: "#A6BE47", size: 54)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.displayName).font(zalando(.bold, 17))
                            Text("@\(account.username) · Member since \(shortDate(account.joined))")
                                .font(zalando(.regular, 11)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Text(money(state.balance))
                        .font(zalando(.heavy, 34))
                    if account.balance < 100 {
                        Button("Top up to £10") { Task { await state.topUp() } }
                    }
                } header: {
                    Text("Balance")
                } footer: {
                    Text("Demo only. £ here is pretend money: nothing can be paid in or taken out.")
                }

                if let record = state.record {
                    Section {
                        HStack {
                            stat("Net", (record.net > 0 ? "+" : record.net < 0 ? "-" : "") + pounds(abs(record.net)))
                            Divider()
                            stat("Won–lost", "\(record.won)–\(record.lost)")
                            Divider()
                            stat("Ratio", ratio(record))
                        }
                        .frame(height: 44)
                    } header: {
                        Text("Record")
                    } footer: {
                        Text("Finished bets, games, head to head and group bets. Refunds and ties count neither way.")
                    }
                }

                Section("Your bets") {
                    if state.placedBets.isEmpty {
                        Text("No bets yet").foregroundStyle(.tertiary).font(zalando(.regular, 13))
                    }
                    ForEach(state.placedBets) { BetRow(bet: $0) }
                }

                Section("Balance history") {
                    ForEach(account.history) { movement in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(movementNames[movement.kind] ?? movement.kind).font(zalando(.bold, 13))
                                Text(movement.memo ?? shortDate(movement.createdAt))
                                    .font(zalando(.regular, 11)).foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text((movement.amount > 0 ? "+" : "-") + pounds(abs(movement.amount)))
                                .font(zalando(.black, 13))
                                .foregroundStyle(movement.amount > 0 ? Brand.winGreen : Color.red)
                        }
                    }
                }

                Section("Appearance") {
                    // Segmented, so the three options read as one switch. Text
                    // rather than Label: a segmented control shows one or the
                    // other, and the words are clearer at this size.
                    Picker("Theme", selection: $appearance) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                if account.admin {
                    Section("Admin") {
                        Button("Create an invite code") { Task { invite = await state.createInvite() } }
                        if let invite {
                            Text(invite).font(zalando(.black, 20)).textSelection(.enabled)
                            ShareLink("Share the code", item: invite)
                        }
                    }
                }

                Section("Account") {
                    if let export {
                        ShareLink("Save my data", item: export)
                    } else {
                        Button("Download my data") { Task { export = await state.exportData() } }
                    }
                    Button("Sign out") { Task { await state.signOut() } }
                    Button("Delete account", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Back") { dismiss() }
                        .foregroundStyle(Brand.brandText(scheme))
                }
            }
            .refreshable { await state.refresh() }
            .task { try? await state.refreshAccount() }
            .alert("Delete your account?", isPresented: $confirmDelete) {
                Button("Email me a code", role: .destructive) {
                    Task { enterCode = await state.emailDeletionCode() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes your sign-in and profile and cannot be undone. We will email you a code to confirm it is you.")
            }
            .alert("Enter the code", isPresented: $enterCode) {
                TextField("Code from the email", text: $code)
                Button("Delete account", role: .destructive) {
                    let entered = code.trimmingCharacters(in: .whitespaces)
                    code = ""
                    Task { await state.deleteAccount(code: entered) }
                }
                Button("Cancel", role: .cancel) { code = "" }
            } message: {
                Text("Entering it here deletes your account.")
            }
        }
    }

    private func ratio(_ r: MyRecord) -> String {
        if r.lost > 0 { return String(format: "%.2f", Double(r.won) / Double(r.lost)) }
        return r.won > 0 ? String(format: "%.2f", Double(r.won)) : "–"
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(zalando(.black, 18)).lineLimit(1).minimumScaleFactor(0.6)
            Text(label)
                .font(zalando(.bold, 9))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct BetRow: View {
    let bet: MyBet

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text((bet.legs ?? []).map(\.selection).joined(separator: " / "))
                    .font(zalando(.bold, 13))
                Text((bet.legs ?? []).map(\.match).joined(separator: " / "))
                    .font(zalando(.regular, 11)).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(bet.status == "won" ? "+" + pounds(bet.payout ?? 0) : pounds(bet.stake))
                    .font(zalando(.black, 13))
                    .foregroundStyle(bet.status == "won" ? Brand.winGreen
                                     : bet.status == "lost" ? Color.red : Color.primary)
                Text(bet.status.capitalized).font(zalando(.regular, 10)).foregroundStyle(.tertiary)
            }
        }
    }
}

// MARK: - Chat thread

struct ThreadView: View {
    let convo: Conversation
    /// Passed in rather than fetched from a shared holder: the holder built a
    /// second AppState, so a bet copied out of a thread landed in a slip that
    /// nothing on screen was showing.
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Array(convo.msgs.enumerated()), id: \.offset) { _, m in
                    if m.kindBet {
                        BetBubble(msg: m, state: state)
                    } else {
                        TextBubble(msg: m, colorHex: convo.colorHex)
                    }
                }
            }
            .padding(12)
        }
        .navigationTitle(convo.who)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TextBubble: View {
    let msg: ChatMsg
    let colorHex: String

    var body: some View {
        HStack {
            if msg.fromMe { Spacer(minLength: 60) }
            Text(msg.text)
                .font(zalando(.regular, 14))
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(msg.fromMe ? Color(hexString: colorHex).opacity(0.85) : Color.primary.opacity(0.07))
                )
                .foregroundStyle(msg.fromMe ? .white : .primary)
            if !msg.fromMe { Spacer(minLength: 60) }
        }
    }
}

struct BetBubble: View {
    let msg: ChatMsg
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack {
            if msg.fromMe { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 6) {
                Label("\(msg.match)", systemImage: "trophy")
                    .font(zalando(.bold, 11))
                    .foregroundStyle(Brand.brandText(scheme))
                Text(msg.line).font(zalando(.semibold, 13))
                HStack {
                    Button {
                        let sel = Sel(name: msg.selection, odds: msg.odds, line: msg.line)
                        withAnimation { state.placeBet(fixtureId: msg.matchId, sel: sel) }
                    } label: {
                        Text(state.isPlaced(fixtureId: msg.matchId, selName: msg.selection)
                             ? "On slip ✓" : "£1 bet \(msg.selection)")
                            .font(zalando(.bold, 11))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Brand.accent(scheme)))
                            .foregroundStyle(Brand.onAccent)
                    }
                    .buttonStyle(SquishButtonStyle())
                    Spacer()
                    Text(fractionalOdds(msg.odds)).font(zalando(.black, 12))
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14).fill(Brand.sageLight))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Brand.sageBorder))
            .frame(maxWidth: 300)
            if !msg.fromMe { Spacer(minLength: 40) }
        }
    }
}


