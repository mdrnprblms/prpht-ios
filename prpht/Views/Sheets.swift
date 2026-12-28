//
//  Sheets.swift
//  prpht
//
//  The account sheet.
//

import SwiftUI
import PhotosUI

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
    @State private var picked: PhotosPickerItem? = nil
    @State private var saving = false
    @State private var safer: SaferPlay? = nil
    @State private var breakDays: Int? = nil
    @ObservedObject private var faces = Faces.shared

    private var account: MyAccount { state.account }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        FriendAvatar(who: "You", size: 54)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.displayName).font(zalando(.bold, 17))
                            Text("@\(account.username) · Member since \(shortDate(account.joined))")
                                .font(zalando(.regular, 11)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    PhotosPicker(selection: $picked, matching: .images) {
                        Text(saving ? "Saving…" : faces.mine?.photo == nil ? "Add a photo" : "Change photo")
                    }
                    .disabled(saving)
                    if faces.mine?.photo != nil {
                        Button("Remove photo", role: .destructive) { Task { await state.setPhoto(nil) } }
                    }
                    Toggle("Founding tester frame", isOn: Binding(get: { faces.mine?.frame == true },
                                                                  set: { on in Task { await state.setFrame(on) } }))
                        .tint(Brand.accent(scheme))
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

                if let safer {
                    saferSections(safer)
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

                Section {
                    Toggle("Show friends my bets", isOn: Binding(get: { !state.hideBets },
                                                                 set: { state.setHideBets(!$0) }))
                        .tint(Brand.accent(scheme))
                } footer: {
                    Text("On their fixtures page, without the stake.")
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
            .refreshable {
                await state.refresh()
                safer = await state.saferPlay()
            }
            .task {
                try? await state.refreshAccount()
                await Faces.shared.load(state.api)
                safer = await state.saferPlay()
            }
            .onChange(of: picked) { item in
                guard let item else { return }
                saving = true
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await state.setPhoto(data)
                    } else {
                        state.showToast("That photo could not be read")
                    }
                    picked = nil
                    saving = false
                }
            }
            .alert("Pause betting for \(breakDays == 1 ? "24 hours" : "\(breakDays ?? 0) days")?",
                   isPresented: Binding(get: { breakDays != nil }, set: { if !$0 { breakDays = nil } })) {
                Button("Pause betting", role: .destructive) {
                    guard let days = breakDays else { return }
                    Task {
                        await state.takeBreak(days: days)
                        safer = await state.saferPlay()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You cannot cancel it early.")
            }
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

    @ViewBuilder
    private func saferSections(_ s: SaferPlay) -> some View {
        Section("Safer play") {
            LabeledContent("Staked today", value: pounds(s.stakedToday))
            if let limit = s.limit {
                LabeledContent("Daily stake limit", value: pounds(limit))
                Button("Turn off the limit") {
                    Task {
                        await state.liftLimit()
                        safer = await state.saferPlay()
                    }
                }
            }
        }
        Section {
            netRow("Last 7 days", s.net7d)
            netRow("Last 30 days", s.net30d)
            netRow("All time", s.netAll)
        } header: {
            Text("Up or down")
        } footer: {
            Text("Money returned to you, less money staked. Stakes still open count as staked.")
        }
        Section {
            if let until = s.pausedUntil {
                LabeledContent("Betting paused", value: "until " + (serverDate(until)?
                    .formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) ?? ""))
            } else {
                Button("Pause betting for 24 hours") { breakDays = 1 }
                Button("Pause betting for 7 days") { breakDays = 7 }
                Button("Pause betting for 30 days") { breakDays = 30 }
            }
        } header: {
            Text("Take a break")
        } footer: {
            Text("A pause stops new stakes. It cannot be cancelled early.")
        }
        Section("About") {
            if let url = URL(string: Server.linkPage + "terms.html") {
                Link("Beta terms", destination: url)
            }
            if let url = URL(string: Server.linkPage + "privacy.html") {
                Link("Privacy notice", destination: url)
            }
        }
    }

    private func netRow(_ label: String, _ amount: Int) -> some View {
        LabeledContent(label) {
            Text((amount > 0 ? "+" : amount < 0 ? "-" : "") + pounds(abs(amount)))
                .foregroundStyle(amount > 0 ? Brand.winGreen : amount < 0 ? Color.red : Color.primary)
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

