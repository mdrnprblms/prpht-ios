//
//  Faces.swift
//  prpht
//
//  Profile pictures and the founding tester frame: your own and your friends'.
//  The server keys them by the name shown, as the web app does.
//

import Foundation

struct Face: Decodable, Equatable {
    let mine: Bool
    let name: String
    let photo: String?
    let frame: Bool
}

@MainActor
final class Faces: ObservableObject {
    static let shared = Faces()

    @Published private(set) var list: [Face] = []
    /// Short-lived addresses, by the picture's path.
    @Published private(set) var urls: [String: URL] = [:]
    private var signed: [String: Date] = [:]

    var mine: Face? { list.first { $0.mine } }

    func face(_ name: String) -> Face? {
        if name == "You" { return mine }
        return list.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func url(_ face: Face?) -> URL? {
        face?.photo.flatMap { urls[$0] }
    }

    func load(_ api: API) async {
        guard let next = try? await api.rpc("faces", as: [Face].self) else { return }
        if next != list { list = next }
        for path in next.compactMap(\.photo) {
            if let at = signed[path], Date().timeIntervalSince(at) < 50 * 60 { continue }
            if let url = try? await api.signed(path, bucket: "avatars") {
                urls[path] = url
                signed[path] = Date()
            }
        }
    }

    func forget() {
        list = []
        urls = [:]
        signed = [:]
    }
}

/// What has been staked, how you stand, and any break you are on.
struct SaferPlay: Decodable, Equatable {
    let limit: Int?
    let stakedToday: Int
    let pausedUntil: String?
    let net7d: Int
    let net30d: Int
    let netAll: Int

    enum CodingKeys: String, CodingKey {
        case limit, stakedToday, pausedUntil, netAll
        // the decoder turns net_7d into net7D
        case net7d = "net7D"
        case net30d = "net30D"
    }
}

@MainActor
extension AppState {

    /// nil removes the picture.
    func setPhoto(_ data: Data?) async {
        do {
            var path: String? = nil
            if let data {
                guard let small = squareJPEG(data) else {
                    return showToast("That photo could not be read")
                }
                let name = "\(api.session?.userId ?? "")/\(UUID().uuidString).jpg"
                try await api.upload(name, data: small, type: "image/jpeg", bucket: "avatars")
                path = name
            }
            try await api.raw("set_avatar", ["p_path": path])
            await Faces.shared.load(api)
        } catch { showToast(explain(error)) }
    }

    func setFrame(_ show: Bool) async {
        do {
            try await api.raw("set_frame", ["p_show": show])
            await Faces.shared.load(api)
        } catch { showToast(explain(error)) }
    }

    func saferPlay() async -> SaferPlay? {
        try? await api.rpc("safer_play", as: SaferPlay.self)
    }

    /// A break stops new stakes and cannot be cut short.
    func takeBreak(days: Int) async {
        do {
            try await api.raw("pause_me", ["p_days": days])
            showToast("Betting paused")
        } catch { showToast(explain(error)) }
    }

    func liftLimit() async {
        do {
            try await api.raw("lift_limit")
            showToast("Limit off")
        } catch { showToast(explain(error)) }
    }
}
