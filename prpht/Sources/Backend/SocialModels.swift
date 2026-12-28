//
//  SocialModels.swift
//  prpht
//
//  Friends, messages, group bets, watch parties and events, as the server
//  returns them.
//

import Foundation

struct Person: Decodable, Identifiable, Equatable {
    let id: String
    let username: String
    let name: String
}

struct Friend: Decodable, Identifiable, Equatable {
    let id: String
    let username: String
    let name: String
    let unread: Int
    let body: String?
    let matchId: Int?
    let mine: Bool?
    let deleted: Bool?
    let lastAt: String?
    let won: Int
    let lost: Int
    let tied: Int

    var lastLine: String {
        if lastAt == nil { return "Say hello" }
        if matchId != nil { return "Head to head challenge" }
        if deleted == true { return "Message deleted" }
        return (mine == true ? "You: " : "") + (body ?? "")
    }
}

struct Inbox: Decodable, Equatable {
    var me = ""
    var friends: [Friend] = []
    var incoming: [Person] = []
    var outgoing: [Person] = []
    var blocked: [Person] = []
    var matches: [ServerMatch]? = nil
}

struct ThreadMessage: Decodable, Identifiable, Equatable {
    let id: Int
    let mine: Bool
    let body: String?
    let matchId: Int?
    let sweepId: Int?
    let partyId: Int?
    let deleted: Bool
    let createdAt: String
}

struct GroupMessage: Decodable, Identifiable, Equatable {
    let id: Int
    let mine: Bool
    let name: String?
    let body: String?
    let deleted: Bool
    let createdAt: String
}

struct Sweep: Decodable, Identifiable, Equatable {
    let id: Int
    let name: String
    let question: String
    let answers: [String]
    let status: String
    let answer: String?
    let custom: Bool
    let starts: String?
    let closed: Bool
    let host: String
    let hosting: Bool
    let joined: Bool
    let pick: String?
    let voted: Bool?
    let won: Int?
    let decideBy: String?
    let code: String?
    let clip: String?
    let pot: Int
    let entrants: [Entrant]
    let chat: [GroupMessage]

    struct Entrant: Decodable, Equatable {
        let id: String?
        let name: String
        let pick: String?
        let confirmed: Bool?
        let won: Int?
    }

    var open: Bool { status == "open" || status == "proposed" }

    /// One line for the list.
    var summary: String {
        switch status {
        case "settled":
            if let won, won > 0 { return "You won \(pounds(won))" }
            return "Result: \(answer ?? "")"
        case "refunded":
            return "Called off. Stakes returned"
        case "proposed":
            return joined && !hosting && voted == nil ? "Your call on the result" : "Waiting for agreement"
        default:
            if closed { return "Waiting for the result" }
            return joined ? "You are in" : "You are invited"
        }
    }
}

struct Party: Decodable, Identifiable, Equatable {
    let id: Int
    /// The fixture it is for, or "party-<id>" for an event of its own.
    let event: String
    let own: Bool?
    let photo: String?
    let venue: String
    let hosting: Bool
    let host: String
    let starts: String
    let match: String
    let going: [String]
    let invited: Int
    let meGoing: Bool?
    let chat: [GroupMessage]

    var isOwnEvent: Bool { own == true }
}

struct MyGroups: Decodable {
    let sweeps: [Sweep]
    let parties: [Party]
}

struct FriendsBets: Decodable {
    let hidden: Bool
    let bets: [Placed]

    struct Placed: Decodable, Equatable {
        let name: String
        let event: String
        let selection: String
        let price: Double
    }
}

struct NamePrompt: Decodable {
    let title: String
    let message: String
}

/// A message shown the moment it is sent, until the server's own copy arrives.
/// One that fails stays, to be tried again with the same key.
struct Outgoing: Identifiable, Equatable {
    let id = UUID().uuidString
    let place: ChatPlace
    let text: String
    /// Highest message id there was when it was sent.
    let after: Int
    var failed = false
}

enum ChatPlace: Hashable {
    case friend(String)
    case sweep(Int)
    case party(Int)
}

/// The sheet over the app: a group bet, an event, or a form to make one.
enum GroupSheet: Identifiable, Equatable {
    case sweep(Int)
    case party(Int)
    case newSweep(event: String?)
    /// A watch party when there is a fixture, your own event when there is not.
    case newParty(event: String?)

    var id: String {
        switch self {
        case .sweep(let i): return "sweep-\(i)"
        case .party(let i): return "party-\(i)"
        case .newSweep(let e): return "new-sweep-\(e ?? "")"
        case .newParty(let e): return "new-party-\(e ?? "")"
        }
    }
}
