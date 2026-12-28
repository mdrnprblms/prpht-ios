//
//  ChatView.swift
//  prpht
//
//  Messages with a friend, and the chat of a group bet or event.
//

import SwiftUI

/// The messages, whatever is still on its way, and the box to write in.
struct ChatView: View {
    @ObservedObject var state: AppState
    let place: ChatPlace
    @State private var draft = ""
    /// The message being reported, while the reason is typed.
    @State private var reporting: Int? = nil
    @State private var reason = ""
    @Environment(\.colorScheme) private var scheme

    private struct Line: Identifiable, Equatable {
        let id: Int
        let mine: Bool
        let name: String?
        let body: String
        let deleted: Bool
        let sent: String
        var sweepId: Int? = nil
        var partyId: Int? = nil
        var matchId: Int? = nil
    }

    private var lines: [Line] {
        switch place {
        case .friend(let id):
            return (state.threads[id] ?? []).map {
                Line(id: $0.id, mine: $0.mine, name: nil, body: $0.body ?? "", deleted: $0.deleted,
                     sent: $0.createdAt, sweepId: $0.sweepId, partyId: $0.partyId, matchId: $0.matchId)
            }
        case .sweep(let id):
            return groupLines(state.sweeps.first { $0.id == id }?.chat ?? [])
        case .party(let id):
            return groupLines(state.parties.first { $0.id == id }?.chat ?? [])
        }
    }

    private func groupLines(_ messages: [GroupMessage]) -> [Line] {
        messages.map {
            Line(id: $0.id, mine: $0.mine, name: $0.mine ? nil : $0.name, body: $0.body ?? "",
                 deleted: $0.deleted, sent: $0.createdAt)
        }
    }

    var body: some View {
        let lines = self.lines
        let waiting = state.waiting(in: place)
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if lines.isEmpty && waiting.isEmpty {
                            Text("No messages yet")
                                .font(zalando(.regular, 13)).foregroundStyle(.secondary)
                                .padding(.top, 24)
                        }
                        ForEach(lines) { line in row(line) }
                        ForEach(waiting) { out in pending(out) }
                        Color.clear.frame(height: 1).id("foot")
                    }
                    .padding(12)
                }
                .onAppear { proxy.scrollTo("foot", anchor: .bottom) }
                .onChange(of: lines.count + waiting.count) { _ in
                    withAnimation { proxy.scrollTo("foot", anchor: .bottom) }
                }
            }
            composer
        }
        .alert("Report this message", isPresented: Binding(get: { reporting != nil },
                                                            set: { if !$0 { reporting = nil } })) {
            TextField("What is wrong", text: $reason)
            Button("Send report") {
                if let message = reporting { report(message) }
                reason = ""
            }
            Button("Cancel", role: .cancel) { reason = "" }
        } message: {
            Text("An admin will read this.")
        }
    }

    private func report(_ message: Int) {
        if case .friend(let id) = place {
            state.report(id, message: message, reason: reason)
        } else {
            state.groupReport(message, reason: reason)
        }
    }

    private func unsay(_ message: Int) {
        if case .friend = place { state.unsay(message) } else { state.groupUnsay(message, in: place) }
    }

    @ViewBuilder
    private func row(_ line: Line) -> some View {
        HStack {
            if line.mine { Spacer(minLength: 56) }
            VStack(alignment: line.mine ? .trailing : .leading, spacing: 3) {
                if let name = line.name {
                    Text(name).font(zalando(.bold, 10)).foregroundStyle(.secondary)
                }
                if let id = line.matchId, !line.deleted {
                    challengeCard(id)
                } else if line.sweepId != nil || line.partyId != nil {
                    card(line)
                } else {
                    bubble(line)
                }
                Text(sentLabel(line.sent)).font(zalando(.regular, 9)).foregroundStyle(.tertiary)
            }
            if !line.mine { Spacer(minLength: 56) }
        }
    }

    private func bubble(_ line: Line) -> some View {
        Group {
            if line.deleted {
                Text("Message deleted").italic().foregroundStyle(.secondary)
            } else {
                Text(line.body)
            }
        }
        .font(zalando(.regular, 14))
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(line.mine ? Brand.accent(scheme).opacity(0.3) : Color.primary.opacity(0.07)))
        .contextMenu {
            if !line.deleted {
                if line.mine {
                    Button(role: .destructive) { unsay(line.id) } label: {
                        Label("Delete for everyone", systemImage: "trash")
                    }
                } else {
                    Button { reporting = line.id } label: { Label("Report", systemImage: "flag") }
                }
            }
        }
    }

    private func challengeCard(_ id: Int) -> some View {
        let match = state.inbox.matches?.first { $0.id == id }
        let kind = match.flatMap { GameKind(rawValue: $0.game) }
        return VStack(alignment: .leading, spacing: 8) {
            Label(kind?.title ?? "Head to head challenge", systemImage: kind?.symbol ?? "person.2.fill")
                .font(zalando(.bold, 11))
                .foregroundStyle(Brand.brandText(scheme))
            if let match {
                Text("\(pounds(match.stake)) each · \(match.statusLine)").font(zalando(.semibold, 13))
                SmallButton(title: match.waitingOnMe ? "Play" : "View", filled: true) {
                    state.gameRoute = .match(id)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Brand.sageLight))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Brand.sageBorder))
    }

    /// An invitation to a group bet or an event.
    private func card(_ line: Line) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(line.sweepId != nil ? "Group bet" : line.body.hasPrefix("Event:") ? "Event" : "Watch party",
                  systemImage: line.sweepId != nil ? "trophy" : "calendar")
                .font(zalando(.bold, 11))
                .foregroundStyle(Brand.brandText(scheme))
            Text(line.body).font(zalando(.semibold, 13))
            SmallButton(title: "See", filled: true) {
                if let id = line.sweepId { state.groupSheet = .sweep(id) }
                else if let id = line.partyId { state.groupSheet = .party(id) }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Brand.sageLight))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Brand.sageBorder))
    }

    private func pending(_ out: Outgoing) -> some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 3) {
                Text(out.text)
                    .font(zalando(.regular, 14))
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Brand.accent(scheme).opacity(0.3)))
                    .opacity(out.failed ? 1 : 0.55)
                if out.failed {
                    HStack(spacing: 8) {
                        Text("Not sent").font(zalando(.bold, 10)).foregroundStyle(.red)
                        SmallButton(title: "Try again") { state.resend(out) }
                        SmallButton(title: "Delete", destructive: true) { state.drop(out) }
                    }
                } else {
                    Text("Sending…").font(zalando(.regular, 9)).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Message", text: $draft)
                .font(zalando(.regular, 14))
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
                .submitLabel(.send)
                .onSubmit(send)
            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Brand.onAccent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Brand.accent(scheme)))
            }
            .accessibilityLabel("Send")
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func send() {
        state.say(draft, in: place)
        draft = ""
    }
}

/// A friend's chat, over the friends page.
struct ThreadPane: View {
    @ObservedObject var state: AppState
    let friend: Friend
    @State private var confirmBlock = false
    @State private var reporting = false
    @State private var reason = ""
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    state.openThread = nil
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Brand.brandText(scheme))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Back")
                FriendAvatar(who: friend.name, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(friend.name).font(zalando(.bold, 16))
                    Text("\(friend.won) won · \(friend.lost) lost · \(friend.tied) tied")
                        .font(zalando(.regular, 10)).foregroundStyle(.secondary)
                }
                Spacer()
                SmallButton(title: "Play") { state.gameRoute = .pick(friend: friend.id) }
                Menu {
                    Button { reporting = true } label: { Label("Report", systemImage: "flag") }
                    Button(role: .destructive) { confirmBlock = true } label: {
                        Label("Block", systemImage: "hand.raised")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Brand.brandText(scheme))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Report or block")
            }
            .padding(.horizontal, 6)

            Divider()

            ChatView(state: state, place: .friend(friend.id))
                // Clear the nav bar, which floats over every page.
                .padding(.bottom, 56)
        }
        .background((scheme == .dark ? Color(white: 0.07) : Color.white).ignoresSafeArea())
        .task(id: friend.id) { try? await state.loadThread() }
        .alert("Block \(friend.name)?", isPresented: $confirmBlock) {
            Button("Block", role: .destructive) { state.block(friend) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You stop being friends and any unfinished game is cancelled.")
        }
        .alert("Report \(friend.name)", isPresented: $reporting) {
            TextField("What is wrong", text: $reason)
            Button("Send report") {
                state.report(friend.id, message: nil, reason: reason)
                reason = ""
            }
            Button("Cancel", role: .cancel) { reason = "" }
        } message: {
            Text("An admin will read this.")
        }
    }
}
