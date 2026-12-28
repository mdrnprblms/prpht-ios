//
//  GroupBetViews.swift
//  prpht
//
//  A group bet's page and the form that makes one.
//

import SwiftUI
import PhotosUI
import AVKit
import UniformTypeIdentifiers

/// Whatever the app's one group sheet is showing.
struct GroupSheetView: View {
    @ObservedObject var state: AppState
    let sheet: GroupSheet
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Close") { state.groupSheet = nil }
                            .foregroundStyle(Brand.brandText(scheme))
                    }
                }
        }
        .overlay(alignment: .top) {
            if let toast = state.toast { ToastView(text: toast).padding(.top, 8) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch sheet {
        case .sweep(let id):      SweepPage(state: state, id: id)
        case .party(let id):      PartyPage(state: state, id: id)
        case .newSweep(let event): NewSweepForm(state: state, event: event)
        case .newParty(let event): NewPartyForm(state: state, event: event)
        }
    }
}

struct LabeledRow: View {
    let label: String
    let value: String
    init(_ label: String, _ value: String) { self.label = label; self.value = value }
    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}

struct SweepPage: View {
    @ObservedObject var state: AppState
    let id: Int
    @State private var proposing: String? = nil
    @State private var confirmDispute = false
    @State private var confirmCancel = false
    @State private var player: AVPlayer? = nil

    var body: some View {
        Group {
            if let sweep = state.sweeps.first(where: { $0.id == id }) {
                page(sweep)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Group bet")
        .task {
            do { try await state.loadSweep(id) } catch { state.showToast(explain(error)) }
        }
    }

    private func page(_ sweep: Sweep) -> some View {
        List {
            Section {
                LabeledRow("Name", sweep.name)
                LabeledRow("Question", sweep.question)
                LabeledRow("Host", sweep.hosting ? "You" : sweep.host)
                LabeledRow("Pot", pounds(sweep.pot))
                LabeledRow("Status", status(sweep))
                if let starts = sweep.starts { LabeledRow("Entries close", whenLabel(starts)) }
            } footer: {
                Text("Every £1 goes into the pot and the pot is shared by whoever picked the result. prpht takes nothing. If nobody is right, everyone is refunded.")
            }

            if let clip = sweep.clip, let url = state.clipURLs[clip] {
                Section {
                    VideoPlayer(player: player)
                        .frame(height: 190)
                        .listRowInsets(EdgeInsets())
                        .onAppear { if player == nil { player = AVPlayer(url: url) } }
                        .onDisappear { player?.pause() }
                } header: {
                    Text("Clip")
                } footer: {
                    Text("Seen only by people in this bet. Deleted after 30 days.")
                }
            }

            answers(sweep)

            if sweep.custom && sweep.hosting && sweep.status == "open" && sweep.entrants.count > 1 {
                Section {
                    ForEach(sweep.answers, id: \.self) { answer in
                        Button(answer) { proposing = answer }
                    }
                } header: {
                    Text("What happened?")
                } footer: {
                    Text("The others then agree or dispute it.")
                }
            }

            Section("Entrants (\(sweep.entrants.count))") {
                ForEach(Array(sweep.entrants.enumerated()), id: \.offset) { _, entrant in
                    let name = entrant.id == state.inbox.me ? "You" : entrant.name
                    HStack(spacing: 10) {
                        FriendAvatar(who: entrant.name, size: 28)
                        Text(name)
                        Spacer()
                        Text(entryNote(entrant)).font(zalando(.regular, 12)).foregroundStyle(.secondary)
                    }
                }
            }

            if sweep.joined {
                Section {
                    NavigationLink("Group chat\(sweep.chat.isEmpty ? "" : " (\(sweep.chat.count))")") {
                        ChatView(state: state, place: .sweep(sweep.id))
                            .navigationTitle("Group chat")
                    }
                }
            }

            invites(sweep)

            if sweep.hosting && sweep.status == "open" && !sweep.closed {
                Section {
                    Button("Call it off and refund everyone", role: .destructive) { confirmCancel = true }
                }
            }
        }
        .alert("Propose “\(proposing ?? "")”?", isPresented: Binding(get: { proposing != nil },
                                                                     set: { if !$0 { proposing = nil } })) {
            Button("Propose result") {
                if let answer = proposing { state.propose(sweep, answer: answer) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The others then agree or dispute it.")
        }
        .alert("Dispute this result?", isPresented: $confirmDispute) {
            Button("Dispute", role: .destructive) { state.vote(sweep, agree: false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("If enough people do, every £1 is returned.")
        }
        .alert("Call off this group bet?", isPresented: $confirmCancel) {
            Button("Call it off", role: .destructive) { state.cancelSweep(sweep) }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Everyone gets their £1 back.")
        }
    }

    private func status(_ sweep: Sweep) -> String {
        switch sweep.status {
        case "settled":  return "Result: \(sweep.answer ?? "")"
        case "refunded": return "Refunded"
        case "proposed": return "Proposed: \(sweep.answer ?? "")"
        default:         return sweep.closed ? "Waiting for the result" : "Open"
        }
    }

    private func entryNote(_ entrant: Sweep.Entrant) -> String {
        var note = entrant.pick ?? ""
        if let won = entrant.won, won > 0 { note += " · \(pounds(won))" }
        else if entrant.confirmed == true { note += " · agreed" }
        else if entrant.confirmed == false { note += " · disputed" }
        return note
    }

    @ViewBuilder
    private func answers(_ sweep: Sweep) -> some View {
        if !sweep.joined && !sweep.closed {
            Section {
                ForEach(sweep.answers, id: \.self) { answer in
                    Button {
                        state.joinSweep(sweep, pick: answer)
                    } label: {
                        HStack {
                            Text(answer).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "hand.tap").foregroundStyle(.tertiary)
                        }
                    }
                }
                Button("Join · £1, draw my pick") { state.joinSweep(sweep, pick: nil) }
            } header: {
                Text("Pick to join · £1")
            } footer: {
                Text("Your £1 goes into the pot. Correct picks share it.")
            }
        } else if sweep.status == "settled" {
            Section {
                Text(sweep.won.map { $0 > 0 ? "You won \(pounds($0))" : "The result was \(sweep.answer ?? "")" }
                     ?? "The result was \(sweep.answer ?? "")")
                    .font(zalando(.bold, 14))
            }
        } else if sweep.status == "refunded" {
            Section { Text(sweep.joined ? "Called off. Your £1 came back." : "Called off.") }
        } else if sweep.status == "proposed" {
            Section {
                Text("The host says: \(sweep.answer ?? "")")
                if sweep.joined && !sweep.hosting && sweep.voted == nil {
                    Button("Agree") { state.vote(sweep, agree: true) }
                    Button("Dispute", role: .destructive) { confirmDispute = true }
                } else if let voted = sweep.voted {
                    Text("You \(voted ? "agreed" : "disputed")")
                } else {
                    Text("Waiting for the others to agree")
                }
            } header: {
                Text("Result")
            } footer: {
                if let by = sweep.decideBy, let date = serverDate(by) {
                    Text("Most of the others must agree by \(date.formatted(.dateTime.weekday().hour().minute())), or every £1 is returned.")
                }
            }
        } else if sweep.joined {
            Section { Text("Your pick: \(sweep.pick ?? "")").font(zalando(.bold, 14)) }
        } else {
            Section { Text("Entries have closed") }
        }
    }

    @ViewBuilder
    private func invites(_ sweep: Sweep) -> some View {
        if sweep.joined && !sweep.closed {
            let inside = Set(sweep.entrants.compactMap(\.id))
            let askable = state.inbox.friends.filter { !inside.contains($0.id) }
            if !askable.isEmpty {
                Section("Invite friends on prpht") {
                    ForEach(askable) { friend in
                        HStack(spacing: 10) {
                            FriendAvatar(who: friend.name, size: 28)
                            Text(friend.name)
                            Spacer()
                            SmallButton(title: "Invite") { state.invite(friend, to: sweep) }
                        }
                    }
                }
            }
        }
        if let message = state.inviteMessage(for: sweep) {
            Section {
                ShareLink("Invite someone who is not on prpht", item: message)
            } footer: {
                Text("Sent from your own phone, with a link to join. prpht does not send or keep the message.")
            }
        }
    }
}

/// A video pulled out of the photo library. PhotosUI hands over a file it then
/// cleans up, so the import copies it somewhere this app controls.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.lowercased()
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("groupbet-\(UUID().uuidString).\(ext.isEmpty ? "mov" : ext)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

/// The friends who can be ticked in a form.
struct FriendPicker: View {
    let friends: [Friend]
    @Binding var chosen: Set<String>
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ForEach(friends) { friend in
            Button {
                if chosen.contains(friend.id) { chosen.remove(friend.id) } else { chosen.insert(friend.id) }
            } label: {
                HStack {
                    FriendAvatar(who: friend.name, size: 30)
                    Text(friend.name).foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: chosen.contains(friend.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(chosen.contains(friend.id) ? Brand.accent(scheme) : Color.secondary.opacity(0.4))
                }
            }
            .accessibilityAddTraits(chosen.contains(friend.id) ? .isSelected : [])
        }
    }
}

struct NewSweepForm: View {
    @ObservedObject var state: AppState
    let event: String?

    @State private var name = ""
    @State private var custom = false
    @State private var question = ""
    @State private var responses: [String] = []
    @State private var draft = ""
    @State private var eventId = ""
    @State private var pick = ""
    @State private var invited: Set<String> = []
    @State private var item: PhotosPickerItem? = nil
    @State private var clip: URL? = nil
    @State private var importing = false
    @State private var busy = false
    /// The same bet retried is not charged twice.
    @State private var key = UUID().uuidString.lowercased()
    @Environment(\.colorScheme) private var scheme

    private var fixtures: [Fixture] { Array(state.feed.prefix(300)) }
    private var fixture: Fixture? { fixtures.first { $0.id == eventId } }
    private var answers: [String] {
        custom ? responses : (fixture?.selections.sorted { $0.odds < $1.odds }.map(\.name) ?? [])
    }

    var body: some View {
        Form {
            Section("Name") {
                TextField("e.g. Office sweep", text: $name)
            }

            Section {
                Toggle(isOn: $custom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Custom question")
                        Text("Ask your own instead of picking a fixture")
                            .font(zalando(.regular, 11)).foregroundStyle(.secondary)
                    }
                }
                .tint(Brand.accent(scheme))

                if custom {
                    TextField("Your question", text: $question)
                    HStack {
                        TextField("Answer option", text: $draft).onSubmit(addResponse)
                        SmallButton(title: "Add", action: addResponse)
                    }
                    ForEach(responses, id: \.self) { response in
                        HStack {
                            Text(response)
                            Spacer()
                            Button {
                                responses.removeAll { $0 == response }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(response)")
                        }
                    }
                } else if fixtures.isEmpty {
                    Text("No upcoming fixtures. Ask your own question.").foregroundStyle(.secondary)
                } else {
                    Picker("Event", selection: $eventId) {
                        ForEach(fixtures, id: \.id) { f in
                            Text("\(f.match) · \(whenLabel(f.time))").tag(f.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                }

                if !answers.isEmpty {
                    Picker("Your pick", selection: $pick) {
                        Text("Draw it for me").tag("")
                        ForEach(answers, id: \.self) { Text($0).tag($0) }
                    }
                }
            } header: {
                Text("Question")
            } footer: {
                Text(custom
                     ? "You say what happened and the others agree. Without agreement in 48 hours, every £1 is returned."
                     : "Settled automatically from the result.")
            }

            Section {
                if let clip {
                    HStack {
                        Label("Video attached", systemImage: "film")
                        Spacer()
                        Button {
                            try? FileManager.default.removeItem(at: clip)
                            self.clip = nil
                            item = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove video")
                    }
                } else {
                    PhotosPicker(selection: $item, matching: .videos) {
                        Label(importing ? "Attaching…" : "Attach video", systemImage: "video.badge.plus")
                    }
                    .disabled(importing)
                }
            } header: {
                Text("Clip")
            } footer: {
                Text("Up to 25 MB. Seen only by people in this bet. Deleted after 30 days.")
            }

            if !state.inbox.friends.isEmpty {
                Section("Invite friends") {
                    FriendPicker(friends: state.inbox.friends, chosen: $invited)
                }
            }

            Section {
                Button(action: create) {
                    Text(busy ? "Creating…" : "Create group bet · £1")
                        .font(zalando(.bold, 16))
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Brand.onAccent)
                }
                .listRowBackground(Brand.accent(scheme))
                .disabled(busy || importing)
            } footer: {
                Text("£1 flat entry · the pot goes to the winners · no fees.")
            }
        }
        .navigationTitle("New group bet")
        .onAppear {
            if eventId.isEmpty { eventId = event ?? fixtures.first?.id ?? "" }
        }
        .onChange(of: item) { item in
            guard let item else { return }
            importing = true
            Task {
                let movie = try? await item.loadTransferable(type: PickedMovie.self)
                importing = false
                if let movie {
                    clip = movie.url
                } else {
                    state.showToast("Could not attach that video")
                    self.item = nil
                }
            }
        }
    }

    private func addResponse() {
        let value = draft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !value.isEmpty else { return }
        if responses.contains(where: { $0.lowercased() == value.lowercased() }) {
            state.showToast("Already added")
        } else if responses.count >= 8 {
            return state.showToast("Eight answers max")
        } else {
            responses.append(String(value.prefix(60)))
        }
        draft = ""
    }

    private func create() {
        if custom && question.trimmingCharacters(in: .whitespaces).isEmpty {
            return state.showToast("Write your question first")
        }
        if custom && responses.count < 2 { return state.showToast("Add at least two answers") }
        if !custom && fixture == nil { return state.showToast("No fixture to bet on") }

        var file: (data: Data, ext: String, type: String)? = nil
        if let clip {
            let ext = clip.pathExtension.lowercased()
            guard let data = try? Data(contentsOf: clip) else {
                return state.showToast("Could not read that video")
            }
            guard data.count <= 25 * 1024 * 1024 else { return state.showToast("That video is over 25 MB") }
            file = ext == "mp4" || ext == "m4v" ? (data, "mp4", "video/mp4") : (data, "mov", "video/quicktime")
        }

        busy = true
        Task {
            let failed = await state.createSweep(
                name: name, event: custom ? nil : eventId, question: question, answers: responses,
                pick: answers.contains(pick) ? pick : nil, clip: file, key: key, invited: invited)
            busy = false
            if let failed { state.showToast(failed) }
        }
    }
}
