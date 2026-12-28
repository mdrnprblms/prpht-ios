//
//  PartyViews.swift
//  prpht
//
//  Watch parties for a fixture, and members' own events.
//

import SwiftUI
import PhotosUI

/// The picture of an event, once its address has been signed.
struct EventPicture: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Color.primary.opacity(0.07)
        }
    }
}

struct PartyPage: View {
    @ObservedObject var state: AppState
    let id: Int
    @State private var item: PhotosPickerItem? = nil
    @State private var confirmCancel = false

    var body: some View {
        Group {
            if let party = state.parties.first(where: { $0.id == id }) {
                page(party)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Event")
        .task {
            do { try await state.loadParty(id) } catch { state.showToast(explain(error)) }
        }
    }

    private func page(_ party: Party) -> some View {
        List {
            Section {
                LabeledRow(party.isOwnEvent ? "Name" : "Match", party.match)
                if !party.venue.isEmpty { LabeledRow("Where", party.venue) }
                LabeledRow("When", whenLabel(party.starts))
                LabeledRow("Host", party.hosting ? "You" : party.host)
            }

            if party.photo != nil || party.hosting {
                Section("Photo") {
                    if let path = party.photo {
                        EventPicture(url: state.photoURLs[path])
                            .frame(height: 190)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .listRowInsets(EdgeInsets())
                    }
                    if party.hosting {
                        PhotosPicker(selection: $item, matching: .images) {
                            Text(party.photo == nil ? "Add a photo" : "Change photo")
                        }
                    }
                }
            }

            Section {
                Button(party.meGoing == true ? "You're going. Tap to drop out" : "I'm in") { state.rsvp(party) }
                NavigationLink("Group chat") {
                    ChatView(state: state, place: .party(party.id))
                        .navigationTitle("Group chat")
                }
            }

            Section("Going (\(party.going.count) of \(party.invited))") {
                ForEach(Array(party.going.enumerated()), id: \.offset) { _, name in
                    HStack(spacing: 10) {
                        FriendAvatar(who: name, size: 28)
                        Text(name)
                    }
                }
            }

            Section {
                Button("Add to calendar") {
                    if let start = serverDate(party.starts) {
                        addToCalendar(title: party.match + (party.isOwnEvent ? "" : " — watch party"),
                                      start: start, state: state)
                    }
                }
                if party.hosting {
                    Button(party.isOwnEvent ? "Cancel the event" : "Cancel the watch party", role: .destructive) {
                        confirmCancel = true
                    }
                }
            }
        }
        .onChange(of: item) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let jpeg = squareJPEG(data) {
                    state.changePhoto(of: party, to: jpeg)
                } else {
                    state.showToast("That photo could not be read")
                }
                self.item = nil
            }
        }
        .alert(party.isOwnEvent ? "Cancel this event?" : "Cancel this watch party?", isPresented: $confirmCancel) {
            Button(party.isOwnEvent ? "Cancel the event" : "Cancel the party", role: .destructive) {
                state.cancelParty(party)
            }
            Button("Keep it", role: .cancel) {}
        }
    }
}

struct NewPartyForm: View {
    @ObservedObject var state: AppState
    /// The fixture it is for. nil for an event of your own.
    let event: String?

    @State private var title = ""
    @State private var starts = Date().addingTimeInterval(24 * 3600)
    @State private var venue = ""
    @State private var item: PhotosPickerItem? = nil
    @State private var photo: Data? = nil
    @State private var invited: Set<String> = []
    @State private var busy = false
    @State private var key = UUID().uuidString.lowercased()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Form {
            if let event {
                if let fixture = state.fixture(id: event) {
                    Section { LabeledRow("Match", fixture.match) }
                }
                Section("Where") {
                    TextField("e.g. mine, the pub, or online", text: $venue)
                }
            } else {
                Section("Event") { TextField("e.g. Quiz night", text: $title) }
                Section("When") {
                    DatePicker("Date and time", selection: $starts, in: Date()...)
                }
                Section("Where") { TextField("Optional", text: $venue) }
            }

            Section {
                if let photo, let image = UIImage(data: photo) {
                    Image(uiImage: image)
                        .resizable().scaledToFill()
                        .frame(width: 90, height: 90)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                PhotosPicker(selection: $item, matching: .images) {
                    Text(photo == nil ? "Add a photo" : "Change photo")
                }
            } header: {
                Text("Photo")
            } footer: {
                Text("Shown on the fixtures page to the people invited.")
            }

            if !state.inbox.friends.isEmpty {
                Section("Invite") {
                    FriendPicker(friends: state.inbox.friends, chosen: $invited)
                }
            }

            Section {
                Button(action: create) {
                    Text(busy ? "Creating…" : event == nil ? "Create event" : "Create watch party")
                        .font(zalando(.bold, 16))
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Brand.onAccent)
                }
                .listRowBackground(Brand.accent(scheme))
                .disabled(busy)
            }
        }
        .navigationTitle(event == nil ? "New event" : "Watch party")
        .onAppear { invited = Set(state.inbox.friends.map(\.id)) }
        .onChange(of: item) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let jpeg = squareJPEG(data) {
                    photo = jpeg
                } else {
                    state.showToast("That photo could not be read")
                }
            }
        }
    }

    private func create() {
        let name = title.trimmingCharacters(in: .whitespaces)
        let place = venue.trimmingCharacters(in: .whitespaces)
        if event == nil && name.isEmpty { return state.showToast("Give it a name") }
        if event == nil && starts <= Date() { return state.showToast("Choose a date and time in the future") }
        if event != nil && place.isEmpty { return state.showToast("Say where first") }
        busy = true
        Task {
            let failed = await state.createParty(event: event, title: name, starts: starts, venue: place,
                                                 photo: photo, key: key, invited: invited)
            busy = false
            if let failed { state.showToast(failed) }
        }
    }
}
