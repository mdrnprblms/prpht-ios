//
//  FriendsView.swift
//  prpht
//
//  Requests, group bets, events and friends. A friend's chat opens over it.
//

import SwiftUI

struct FriendsView: View {
    @ObservedObject var state: AppState
    @State private var username = ""
    @State private var addError: String? = nil
    @Environment(\.colorScheme) private var scheme

    private var openFriend: Friend? {
        state.inbox.friends.first { $0.id == state.openThread }
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                list
            }
            if let friend = openFriend {
                ThreadPane(state: state, friend: friend)
                    .transition(.move(edge: .trailing))
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: state.openThread)
    }

    private var header: some View {
        HStack(spacing: 8) {
            SmallButton(title: "+ Group bet") { state.groupSheet = .newSweep(event: nil) }
            SmallButton(title: "+ Event") { state.groupSheet = .newParty(event: nil) }
            SmallButton(title: "+ Game") {
                state.currentSport = FeedSlot.games
                state.page = .forYou
            }
            Spacer()
            BalancePill(state: state)
            AccountButton(state: state)
        }
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 4)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var list: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    TextField("Add a friend by username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.send)
                        .onSubmit(add)
                    SmallButton(title: "Add", action: add)
                        .disabled(username.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let addError {
                    Text(addError).font(zalando(.regular, 12)).foregroundStyle(.red)
                }
            }

            if !state.inbox.incoming.isEmpty {
                Section("Requests") {
                    ForEach(state.inbox.incoming) { person in
                        PersonRow(person: person) {
                            SmallButton(title: "Accept", filled: true) { state.respond(to: person, accept: true) }
                            SmallButton(title: "Decline") { state.respond(to: person, accept: false) }
                        }
                    }
                }
            }

            if !waiting.isEmpty {
                Section("Waiting on you") {
                    ForEach(waiting) { ContestRow(state: state, contest: $0.contest, showGame: true) }
                }
            }

            if !state.sweeps.isEmpty {
                Section("Group bets") {
                    ForEach(sortedSweeps) { sweep in
                        row(title: sweep.name, detail: sweep.summary, trailing: pounds(sweep.pot),
                            icon: "trophy") { state.groupSheet = .sweep(sweep.id) }
                    }
                }
            }

            if !state.parties.isEmpty {
                Section("Events") {
                    ForEach(state.parties) { party in
                        row(title: party.match,
                            detail: [party.venue, whenLabel(party.starts)].filter { !$0.isEmpty }.joined(separator: " · "),
                            trailing: "\(party.going.count) going",
                            icon: "calendar") { state.groupSheet = .party(party.id) }
                    }
                }
            }

            Section("Friends") {
                if state.inbox.friends.isEmpty {
                    Text("No friends yet. Add someone by their username. Yours is @\(state.account.username).")
                        .font(zalando(.regular, 13)).foregroundStyle(.secondary)
                }
                ForEach(state.inbox.friends) { friend in
                    Button { state.openThread = friend.id } label: { friendRow(friend) }
                }
            }

            if !state.inbox.outgoing.isEmpty {
                Section("Sent") {
                    ForEach(state.inbox.outgoing) { person in
                        PersonRow(person: person) {
                            Text("Waiting").font(zalando(.regular, 12)).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !state.inbox.blocked.isEmpty {
                Section("Blocked") {
                    ForEach(state.inbox.blocked) { person in
                        PersonRow(person: person) {
                            SmallButton(title: "Unblock") { state.unblock(person) }
                        }
                    }
                }
            }

            // Clear the nav bar, which floats over every page.
            Color.clear.frame(height: 56).listRowBackground(Color.clear)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { await state.refresh() }
    }

    private var waiting: [ContestItem] {
        state.items(state.contests.filter { $0.waitingOnMe })
    }

    private var sortedSweeps: [Sweep] {
        Array(state.sweeps.sorted { ($0.open ? 1 : 0, $0.id) > ($1.open ? 1 : 0, $1.id) }.prefix(12))
    }

    private func add() {
        let name = username.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        Task {
            addError = await state.addFriend(name)
            if addError == nil { username = "" }
        }
    }

    private func row(title: String, detail: String, trailing: String, icon: String,
                     open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .foregroundStyle(Brand.brandText(scheme))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Brand.sageLight))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(zalando(.bold, 14)).lineLimit(1)
                    Text(detail).font(zalando(.regular, 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(trailing).font(zalando(.bold, 12)).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
    }

    private func friendRow(_ friend: Friend) -> some View {
        HStack(spacing: 12) {
            FriendAvatar(who: friend.name, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.name).font(zalando(.bold, 14))
                Text(friend.lastLine).font(zalando(.regular, 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if friend.unread > 0 {
                Text("\(friend.unread)")
                    .font(zalando(.black, 11))
                    .foregroundStyle(Brand.onAccent)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Brand.accent(scheme)))
                    .accessibilityLabel("\(friend.unread) unread")
            } else if let at = friend.lastAt {
                Text(sentLabel(at)).font(zalando(.regular, 11)).foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
    }
}

struct PersonRow<Actions: View>: View {
    let person: Person
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 10) {
            FriendAvatar(who: person.name, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.name).font(zalando(.bold, 14))
                Text("@\(person.username)").font(zalando(.regular, 11)).foregroundStyle(.secondary)
            }
            Spacer()
            actions()
        }
    }
}
