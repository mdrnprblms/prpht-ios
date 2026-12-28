//
//  API.swift
//  prpht
//
//  The sign-in session and every call to the server. A port of the web app's
//  api.js, against the same database, so an account is the same in both.
//

import Foundation
import Security

enum Server {
    static let url = "https://wlobgdezxpixbnhfzhcz.supabase.co"
    /// Public by design; the database enforces access.
    static let key = "sb_publishable_DeFWKS_UUJxZG1umUex0bQ_2NG2bN06"
    /// Where an emailed sign-in link lands. The app itself signs in by code.
    static let linkPage = "https://prpht.net/beta/"
}

struct APIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
}

/// What to tell the person when a call fails.
func explain(_ error: Error, broke: String = "Not enough balance") -> String {
    if error is URLError { return "No connection. Try again." }
    let message = error.localizedDescription
    if message.contains("insufficient") { return broke }
    return message.prefix(1).uppercased() + message.dropFirst()
}

struct Session: Codable {
    var access: String
    var refresh: String
    var expires: Date

    /// Read from the token itself, without asking the server.
    private var claims: [String: Any] {
        let parts = access.split(separator: ".")
        guard parts.count > 1 else { return [:] }
        var body = parts[1].replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while body.count % 4 != 0 { body += "=" }
        guard let data = Data(base64Encoded: body),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }
    var userId: String { claims["sub"] as? String ?? "" }
    var email: String { claims["email"] as? String ?? "" }
}

private struct TokenReply: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Double

    var session: Session {
        Session(access: accessToken, refresh: refreshToken,
                expires: Date().addingTimeInterval(expiresIn - 60))
    }
}

/// The session is a credential, so it lives in the Keychain.
private enum SessionStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.mdrnprblms.prpht",
        kSecAttrAccount as String: "session"
    ]

    static func read() -> Session? {
        var ask = query
        ask[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(ask as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    static func write(_ session: Session?) {
        SecItemDelete(query as CFDictionary)
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

@MainActor
final class API {
    static let shared = API()

    private(set) var session: Session? = SessionStore.read()
    /// Several requests at once share one renewal.
    private var renewing: Task<Void, Error>?

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    private func save(_ new: Session?) {
        session = new
        SessionStore.write(new)
    }

    private func send(_ method: String, _ path: String,
                      body: [String: Any?]? = nil, token: String? = nil) async throws -> Data {
        guard let url = URL(string: Server.url + path) else {
            throw APIError(status: 0, message: "Something went wrong. Try again.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(Server.key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if method != "GET" {
            let object = (body ?? [:]).mapValues { value -> Any in value ?? NSNull() }
            request.httpBody = try JSONSerialization.data(withJSONObject: object)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let said = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let message = ["message", "msg", "error_description"]
                .compactMap { said?[$0] as? String }.first
            throw APIError(status: status, message: message ?? "Something went wrong. Try again.")
        }
        return data
    }

    private func accessToken() async throws -> String? {
        if let current = session, Date() > current.expires {
            if renewing == nil {
                renewing = Task {
                    defer { renewing = nil }
                    do {
                        let data = try await send("POST", "/auth/v1/token?grant_type=refresh_token",
                                                  body: ["refresh_token": current.refresh])
                        save(try decoder.decode(TokenReply.self, from: data).session)
                    } catch let error as APIError where (400..<500).contains(error.status) {
                        save(nil)
                        throw error
                    }
                }
            }
            try await renewing?.value
        }
        return session?.access
    }

    // MARK: Sign-in

    func emailCode(to email: String, create: Bool = true) async throws {
        let page = Server.linkPage.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        _ = try await send("POST", "/auth/v1/otp?redirect_to=" + page,
                           body: ["email": email, "create_user": create])
    }

    func verify(email: String, code: String) async throws {
        let data = try await send("POST", "/auth/v1/verify",
                                  body: ["type": "email", "email": email, "token": code])
        save(try decoder.decode(TokenReply.self, from: data).session)
    }

    func signOut() async {
        if let token = try? await accessToken() {
            _ = try? await send("POST", "/auth/v1/logout?scope=global", token: token)
        }
        save(nil)
    }

    func forget() { save(nil) }

    // MARK: Files

    /// Paths come from other members and the request carries this member's
    /// sign-in, so only "folder/file.ext" may go in the address.
    private func plain(_ path: String) throws -> String {
        let shape = #"^[A-Za-z0-9_-]+/[A-Za-z0-9_-]+\.[A-Za-z0-9_]+$"#
        guard path.range(of: shape, options: .regularExpression) != nil else {
            throw APIError(status: 0, message: "That file is not available")
        }
        return path
    }

    func upload(_ path: String, data: Data, type: String, bucket: String) async throws {
        guard let url = URL(string: "\(Server.url)/storage/v1/object/\(bucket)/\(try plain(path))") else {
            throw APIError(status: 0, message: "The upload did not work")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(Server.key, forHTTPHeaderField: "apikey")
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        if let token = try await accessToken() {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        let (reply, response) = try await URLSession.shared.upload(for: request, from: data)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let said = ((try? JSONSerialization.jsonObject(with: reply)) as? [String: Any])?["message"] as? String
            // the database allows so many a day; the storage service words that as a broken rule
            let message = said?.contains("row-level security") == true
                ? "That is enough uploads for today. Try again tomorrow."
                : said ?? "The upload did not work"
            throw APIError(status: status, message: message)
        }
    }

    /// A short-lived address for a file in a private bucket.
    func signed(_ path: String, bucket: String) async throws -> URL {
        let data = try await send("POST", "/storage/v1/object/sign/\(bucket)/\(try plain(path))",
                                  body: ["expiresIn": 3600], token: try await accessToken())
        let said = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let part = said?["signedURL"] as? String,
              let url = URL(string: Server.url + "/storage/v1" + part) else {
            throw APIError(status: 0, message: "That file is not available")
        }
        return url
    }

    // MARK: Database

    /// A database function, returning its reply as it came.
    @discardableResult
    func raw(_ function: String, _ args: [String: Any?] = [:]) async throws -> Data {
        let data = try await send("POST", "/rest/v1/rpc/" + function, body: args,
                                  token: try await accessToken())
        return data.isEmpty ? Data("null".utf8) : data
    }

    func rpc<T: Decodable>(_ function: String, _ args: [String: Any?] = [:],
                           as type: T.Type = T.self) async throws -> T {
        try decoder.decode(T.self, from: try await raw(function, args))
    }

    /// Asks once more if the reply was lost. Only for calls that carry a key or
    /// a step, so nothing happens twice.
    func sure(_ function: String, _ args: [String: Any?]) async throws {
        do {
            try await raw(function, args)
        } catch is URLError {
            try await Task.sleep(nanoseconds: 800_000_000)
            try await raw(function, args)
        }
    }

    /// Like `sure`, for a call whose reply is needed.
    func ask<T: Decodable>(_ function: String, _ args: [String: Any?],
                           as type: T.Type = T.self) async throws -> T {
        do {
            return try await rpc(function, args)
        } catch is URLError {
            try await Task.sleep(nanoseconds: 800_000_000)
            return try await rpc(function, args)
        }
    }

    func get<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T {
        let data = try await send("GET", "/rest/v1/" + path, token: try await accessToken())
        return try decoder.decode(T.self, from: data)
    }
}
