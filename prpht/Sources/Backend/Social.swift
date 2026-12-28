//
//  Social.swift
//  prpht
//
//  Keeping friends, chat and group bets up to date, and everything done to
//  them. A port of the web app's server-social.js and server-groups.js.
//

import Foundation
import UIKit

@MainActor
extension AppState {

    // MARK: Loading

    func loadInbox() async throws {
        let next = try await api.rpc("inbox", as: Inbox.self)
        announce(next)
        if next != inbox { inbox = next }
        if let open = openThread, !next.friends.contains(where: { $0.id == open }) { openThread = nil }
    }

    func loadThread() async throws {
        guard let id = openThread else { return }
        let messages = try await api.rpc("thread", ["p_with": id], as: [ThreadMessage].self)
        guard openThread == id else { return }
        if threads[id] != messages { threads[id] = messages }
    }

    func loadGroups() async throws {
        let groups = try await api.rpc("my_groups", as: MyGroups.self)
        let placed = try await api.rpc("friends_bets", as: FriendsBets.self)
        // Keep the chat already loaded for a page that is open: the list comes without it.
        let parties = groups.parties.map { fresh in
            openSheetParty == fresh.id ? (self.parties.first { $0.id == fresh.id } ?? fresh) : fresh
        }
        let sweeps = groups.sweeps.map { fresh in
            openSheetSweep == fresh.id ? (self.sweeps.first { $0.id == fresh.id } ?? fresh) : fresh
        }
        if sweeps != self.sweeps { self.sweeps = sweeps }
        if parties != self.parties { self.parties = parties }
        if placed.bets != friendBets { friendBets = placed.bets }
        if placed.hidden != hideBets { hideBets = placed.hidden }
        await signPhotos(parties)
    }

    func loadSweep(_ id: Int) async throws {
        let view = try await api.rpc("sweep_view", ["p_id": id], as: Sweep.self)
        if let i = sweeps.firstIndex(where: { $0.id == id }) {
            if sweeps[i] != view { sweeps[i] = view }
        } else {
            sweeps.insert(view, at: 0)
        }
        if let clip = view.clip, clipURLs[clip] == nil {
            clipURLs[clip] = try? await api.signed(clip, bucket: "clips")
        }
    }

    func loadParty(_ id: Int) async throws {
        guard let view = try await api.rpc("party_view", ["p_id": id], as: Party?.self) else { return }
        if let i = parties.firstIndex(where: { $0.id == id }) {
            if parties[i] != view { parties[i] = view }
        } else {
            parties.append(view)
        }
        await signPhotos([view])
    }

    private func signPhotos(_ list: [Party]) async {
        for path in list.compactMap(\.photo) {
            if let at = photoSigned[path], Date().timeIntervalSince(at) < 50 * 60 { continue }
            if let url = try? await api.signed(path, bucket: "event-photos") {
                photoURLs[path] = url
                photoSigned[path] = Date()
            }
        }
    }

    private var openSheetSweep: Int? {
        if case .sweep(let id) = groupSheet { return id }
        return nil
    }
    private var openSheetParty: Int? {
        if case .party(let id) = groupSheet { return id }
        return nil
    }

    /// Runs for as long as the app is on screen: the open chat every four
    /// seconds, the lists a little less often.
    func keepUpToDate() async {
        var ticks = 0
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if Task.isCancelled { return }
            ticks += 1
            do {
                if openThread != nil {
                    try await loadThread()
                    try await loadInbox()
                } else if ticks % 2 == 0 || gameRoute != nil {
                    try await loadInbox()
                }
                if ticks % (gameRoute != nil ? 2 : 4) == 0 { try await loadGames() }
                if let id = openSheetSweep {
                    try await loadSweep(id)
                } else if let id = openSheetParty {
                    try await loadParty(id)
                } else if ticks % 4 == 0 {
                    try await loadGroups()
                }
            } catch {
                if api.session == nil { return signedOut() }
            }
        }
    }

    /// Says when something new is waiting.
    private func announce(_ next: Inbox) {
        let unread = next.friends.reduce(0) { $0 + $1.unread }
        if let seen {
            if next.incoming.count > seen.requests {
                showToast("You have a friend request.")
            } else if unread > seen.unread,
                      let from = next.friends.first(where: { $0.unread > 0 && $0.id != openThread }) {
                showToast("New message from \(from.name)")
            }
        }
        seen = (unread, next.incoming.count)
    }

    var hasNews: Bool {
        !inbox.incoming.isEmpty || inbox.friends.contains { $0.unread > 0 }
            || contests.contains { $0.waitingOnMe }
    }

    // MARK: Doing things

    /// One server call, then whatever it changes. A second tap while the first
    /// is still going does nothing.
    func act(_ key: String, _ work: @escaping () async throws -> Void) {
        guard !running.contains(key) else { return }
        running.insert(key)
        Task {
            do { try await work() } catch { showToast(explain(error)) }
            running.remove(key)
        }
    }

    private func reloadPeople() async throws {
        try await loadInbox()
        try await loadGroups()
    }

    func addFriend(_ username: String) async -> String? {
        do {
            let said = try await api.rpc("friend_request", ["p_username": username], as: String.self)
            showToast(said == "friends" ? "You are now friends" : "Request sent")
            try await loadInbox()
            return nil
        } catch {
            return explain(error)
        }
    }

    func respond(to person: Person, accept: Bool) {
        act("friend-\(person.id)") {
            try await self.api.raw("friend_respond", ["p_user": person.id, "p_accept": accept])
            try await self.reloadPeople()
        }
    }

    func unblock(_ person: Person) {
        act("block-\(person.id)") {
            try await self.api.raw("unblock_player", ["p_user": person.id])
            try await self.reloadPeople()
        }
    }

    func block(_ friend: Friend) {
        act("block-\(friend.id)") {
            try await self.api.raw("block_player", ["p_user": friend.id])
            self.openThread = nil
            try await self.reloadPeople()
        }
    }

    func report(_ userId: String, message: Int?, reason: String) {
        let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else { return }
        act("report") {
            try await self.api.raw("report_player",
                                   ["p_user": userId, "p_message": message, "p_reason": reason])
            self.showToast("Reported")
        }
    }

    func unsay(_ message: Int) {
        act("unsay-\(message)") {
            try await self.api.raw("delete_message", ["p_id": message])
            try await self.loadThread()
        }
    }

    // MARK: Chat

    func messageCount(_ place: ChatPlace) -> [(id: Int, mine: Bool, body: String?)] {
        switch place {
        case .friend(let id): return (threads[id] ?? []).map { ($0.id, $0.mine, $0.body) }
        case .sweep(let id): return (sweeps.first { $0.id == id }?.chat ?? []).map { ($0.id, $0.mine, $0.body) }
        case .party(let id): return (parties.first { $0.id == id }?.chat ?? []).map { ($0.id, $0.mine, $0.body) }
        }
    }

    /// The ones the server has not shown yet.
    func waiting(in place: ChatPlace) -> [Outgoing] {
        let have = messageCount(place)
        var seen = Set<Int>()
        return outbox.filter { out in
            guard out.place == place else { return false }
            if let twin = have.first(where: { $0.mine && $0.id > out.after && $0.body == out.text && !seen.contains($0.id) }) {
                seen.insert(twin.id)
                return false
            }
            return true
        }
    }

    func say(_ text: String, in place: ChatPlace) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let out = Outgoing(place: place, text: String(text.prefix(500)),
                           after: messageCount(place).map(\.id).max() ?? 0)
        outbox.append(out)
        send(out)
    }

    func resend(_ out: Outgoing) {
        guard let i = outbox.firstIndex(where: { $0.id == out.id }) else { return }
        outbox[i].failed = false
        send(out)
    }

    func drop(_ out: Outgoing) {
        outbox.removeAll { $0.id == out.id }
    }

    /// One at a time, so they arrive in the order they were written.
    private func send(_ out: Outgoing) {
        let before = sending
        sending = Task {
            await before?.value
            do {
                switch out.place {
                case .friend(let id):
                    try await api.raw("send_message", ["p_to": id, "p_body": out.text, "p_key": out.id])
                    try? await loadThread()
                case .sweep(let id):
                    try await api.raw("group_say", ["p_sweep": id, "p_party": nil, "p_body": out.text, "p_key": out.id])
                    try? await loadSweep(id)
                case .party(let id):
                    try await api.raw("group_say", ["p_sweep": nil, "p_party": id, "p_body": out.text, "p_key": out.id])
                    try? await loadParty(id)
                }
                outbox.removeAll { $0.id == out.id }
            } catch {
                if let i = outbox.firstIndex(where: { $0.id == out.id }) { outbox[i].failed = true }
                if !(error is URLError) { showToast(explain(error)) }
            }
        }
    }

    func groupUnsay(_ message: Int, in place: ChatPlace) {
        act("unsay-\(message)") {
            try await self.api.raw("group_unsay", ["p_message": message])
            if case .sweep(let id) = place { try await self.loadSweep(id) }
            if case .party(let id) = place { try await self.loadParty(id) }
        }
    }

    func groupReport(_ message: Int, reason: String) {
        let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else { return }
        act("report") {
            try await self.api.raw("group_report", ["p_message": message, "p_reason": reason])
            self.showToast("Reported")
        }
    }

    // MARK: Group bets

    /// A call that moves money: the balance is read again afterwards.
    private func sweepMove(_ id: Int, _ function: String, _ args: [String: Any?], said: String? = nil) {
        act("sweep-\(id)") {
            try await self.api.raw(function, args)
            try? await self.refreshAccount()
            try await self.loadSweep(id)
            if let said { self.showToast(said) }
        }
    }

    func joinSweep(_ sweep: Sweep, pick: String?) {
        sweepMove(sweep.id, "sweep_join", ["p_id": sweep.id, "p_pick": pick], said: "You're in")
    }
    func propose(_ sweep: Sweep, answer: String) {
        sweepMove(sweep.id, "sweep_propose", ["p_id": sweep.id, "p_answer": answer])
    }
    func vote(_ sweep: Sweep, agree: Bool) {
        sweepMove(sweep.id, "sweep_vote", ["p_id": sweep.id, "p_agree": agree])
    }
    func cancelSweep(_ sweep: Sweep) {
        sweepMove(sweep.id, "sweep_cancel", ["p_id": sweep.id])
    }
    func invite(_ friend: Friend, to sweep: Sweep) {
        act("ask-\(sweep.id)-\(friend.id)") {
            try await self.api.raw("sweep_invite", ["p_id": sweep.id, "p_friend": friend.id])
            self.showToast("Invite sent")
        }
    }

    /// Makes the bet, then opens its page. nil on success.
    func createSweep(name: String, event: String?, question: String, answers: [String],
                     pick: String?, clip: (data: Data, ext: String, type: String)?,
                     key: String, invited: Set<String>) async -> String? {
        do {
            var path: String? = nil
            if let clip {
                // The same path on a retry, so the clip is not stored twice.
                let name = "\(api.session?.userId ?? "")/\(key).\(clip.ext)"
                if !uploaded.contains(name) {
                    try await api.upload(name, data: clip.data, type: clip.type, bucket: "clips")
                    uploaded.insert(name)
                }
                path = name
            }
            let id = try await api.rpc("sweep_create", [
                "p_name": name,
                "p_event": event,
                "p_question": event == nil ? question : nil,
                "p_answers": event == nil ? answers : nil,
                "p_pick": pick,
                "p_video": path,
                "p_key": key
            ], as: Int.self)
            for friend in invited {
                do { try await api.raw("sweep_invite", ["p_id": id, "p_friend": friend]) }
                catch { showToast(explain(error)) }
            }
            try? await refreshAccount()
            try await loadSweep(id)
            showToast("Group bet created")
            groupSheet = .sweep(id)
            return nil
        } catch {
            return explain(error)
        }
    }

    /// The words and link to send someone who is not on prpht yet.
    func inviteMessage(for sweep: Sweep) -> String? {
        guard let code = sweep.code, sweep.open else { return nil }
        return "\(sweep.question)\n\nPut your money where your mouth is. Bet on this in a group bet.\n"
            + "https://prpht.net/join/#\(code)\(inviteCode ?? "")"
    }

    // MARK: Watch parties and events

    func rsvp(_ party: Party) {
        act("party-\(party.id)") {
            try await self.api.raw("party_rsvp", ["p_id": party.id, "p_going": !(party.meGoing ?? false)])
            try await self.loadParty(party.id)
        }
    }

    func cancelParty(_ party: Party) {
        act("party-\(party.id)") {
            try await self.api.raw("party_cancel", ["p_id": party.id])
            self.groupSheet = nil
            self.parties.removeAll { $0.id == party.id }
            try await self.loadGroups()
        }
    }

    private func uploadPhoto(_ jpeg: Data) async throws -> String {
        let path = "\(api.session?.userId ?? "")/\(UUID().uuidString.lowercased()).jpg"
        try await api.upload(path, data: jpeg, type: "image/jpeg", bucket: "event-photos")
        return path
    }

    /// nil on success.
    func createParty(event: String?, title: String, starts: Date, venue: String,
                     photo: Data?, key: String, invited: Set<String>) async -> String? {
        do {
            let friends = Array(invited)
            var path: String? = nil
            if let photo { path = try await uploadPhoto(photo) }
            let id: Int
            if let event {
                id = try await api.rpc("party_create",
                                       ["p_event": event, "p_venue": venue, "p_friends": friends], as: Int.self)
                if let path { try await api.raw("party_photo", ["p_id": id, "p_photo": path]) }
            } else {
                id = try await api.rpc("event_create", [
                    "p_title": title,
                    "p_starts": ISO8601DateFormatter().string(from: starts),
                    "p_venue": venue,
                    "p_friends": friends,
                    "p_photo": path,
                    "p_key": key
                ], as: Int.self)
            }
            try await loadGroups()
            try await loadParty(id)
            showToast(event == nil ? "Event created" : "Watch party created")
            groupSheet = .party(id)
            return nil
        } catch {
            return explain(error)
        }
    }

    func changePhoto(of party: Party, to jpeg: Data) {
        act("photo-\(party.id)") {
            let path = try await self.uploadPhoto(jpeg)
            try await self.api.raw("party_photo", ["p_id": party.id, "p_photo": path])
            try await self.loadParty(party.id)
            self.showToast("Photo saved")
        }
    }

    func setHideBets(_ hide: Bool) {
        act("hide") {
            try await self.api.raw("set_hide_bets", ["p_hide": hide])
            self.hideBets = hide
        }
    }

    // MARK: Small things on opening

    func loadExtras() async {
        inviteCode = try? await api.rpc("invite_for_message", as: String?.self)
        namePrompt = try? await api.rpc("name_prompt", as: NamePrompt?.self)
    }

    func acceptNamePrompt() {
        act("name") {
            try await self.api.raw("accept_name_prompt")
            try await self.refreshAccount()
            self.showToast("Your name is now \(self.account.displayName)")
        }
    }

    // MARK: Friends' bets

    /// The friends backing each selection of a fixture.
    func backers(of fixtureId: String) -> [(selection: String, who: [String])] {
        var order: [String] = []
        var who: [String: [String]] = [:]
        for bet in friendBets where bet.event == fixtureId {
            if who[bet.selection] == nil { order.append(bet.selection) }
            if who[bet.selection]?.contains(bet.name) != true { who[bet.selection, default: []].append(bet.name) }
        }
        return order.map { ($0, who[$0] ?? []) }
    }
}
