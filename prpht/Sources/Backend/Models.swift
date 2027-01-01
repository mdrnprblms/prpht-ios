//
//  Models.swift
//  prpht
//
//  What the server's functions return. Money is in pence on the server and in
//  pounds on screen.
//

import Foundation

struct MyAccount: Decodable {
    let username: String
    let displayName: String
    let joined: String
    let suspended: Bool
    let admin: Bool
    let balance: Int
    let history: [Movement]

    struct Movement: Decodable, Identifiable {
        let id: Int
        let kind: String
        let memo: String?
        let createdAt: String
        let amount: Int
    }
}

struct MyBet: Decodable, Identifiable {
    let id: Int
    let stake: Int
    let status: String
    let payout: Int?
    let legs: [Leg]?

    struct Leg: Decodable {
        let selection: String
        let match: String
    }
}

struct MyRecord: Decodable {
    let net: Int
    let won: Int
    let lost: Int
}

struct NDA: Decodable {
    let version: Int
    /// Held back until an invite code has been checked.
    let body: String?
    let signed: Bool
    let needsCode: Bool?
}

/// A row of the fixtures open for betting.
struct EventRow: Decodable {
    let id: String
    let title: String?
    let home: String?
    let away: String?
    let commenceTime: String
    let sports: SportRow
    let prices: [PriceRow]

    struct SportRow: Decodable {
        let title: String
        let sport: String
    }
    struct PriceRow: Decodable {
        let selection: String
        let price: Double
    }
}

func pounds(_ pence: Int) -> String { money(Double(pence) / 100) }

/// Server timestamps, with or without fractions of a second.
func serverDate(_ text: String) -> Date? {
    let plain = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
    return isoReader.date(from: plain)
}
private let isoReader = ISO8601DateFormatter()
