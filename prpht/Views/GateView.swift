//
//  GateView.swift
//  prpht
//
//  Everything before the app: email, code, the agreement and joining. The same
//  steps as the web beta. A code does nothing until the agreement is signed;
//  the database checks that too.
//

import SwiftUI

@MainActor
final class GateModel: ObservableObject {
    enum Step: Equatable {
        case loading, email, code, invite, nda, join
        /// Nothing the person can do here: the reason is in `error`.
        case closed
        case inside
    }

    @Published var step: Step = .loading
    @Published var error = ""
    @Published var busy = false
    @Published private(set) var account: MyAccount?
    @Published private(set) var nda: NDA?
    @Published var email = ""
    /// The invite code once checked, carried to the joining screen.
    @Published private(set) var invite = ""

    private let api = API.shared

    func begin() async {
        guard step == .loading else { return }
        guard api.session != nil else { step = .email; return }
        await run { try await self.enter() }
        // could not reach the server with a saved sign-in: offer to try again
        if step == .loading { step = .closed }
    }

    func retry() async {
        error = ""
        step = .loading
        await begin()
    }

    func sendCode() async {
        email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        await run {
            try await self.api.emailCode(to: self.email)
            self.step = .code
        }
    }

    func check(code: String) async {
        let token = code.trimmingCharacters(in: .whitespacesAndNewlines)
        // Invite codes are ten letters and numbers; emailed codes are numbers only.
        if token.range(of: #"^(?=.*[a-fA-F])[0-9a-fA-F]{10}$"#, options: .regularExpression) != nil {
            error = "That’s your invite code. Enter the code from your email first, then the invite code on a later screen."
            return
        }
        await run {
            try await self.api.verify(email: self.email, code: token)
            try await self.enter()
        }
    }

    func checkInvite(_ code: String) async {
        let token = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        await run {
            try await self.api.raw("check_invite", ["p_code": token])
            self.invite = token
            try await self.beforeJoining()
        }
    }

    func sign(name: String, agree: Bool) async {
        guard let nda else { return }
        await run {
            try await self.api.raw("sign_nda", ["p_version": nda.version, "p_name": name, "p_agree": agree])
            try await self.beforeJoining()
        }
    }

    func join(code: String, username: String, display: String, born: Date) async {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = Calendar(identifier: .gregorian)
        day.dateFormat = "yyyy-MM-dd"
        await run {
            try await self.api.raw("join_beta", ["p_code": code, "p_username": username,
                                                 "p_display": display, "p_born": day.string(from: born)])
            try await self.enter()
        }
    }

    /// Back to the start, signed out.
    func signedOut() {
        api.forget()
        account = nil
        invite = ""
        error = ""
        step = .email
    }

    private func run(_ work: @escaping () async throws -> Void) async {
        busy = true
        error = ""
        do {
            try await work()
        } catch {
            self.error = explain(error)
            if let failure = error as? APIError, failure.status == 401 || api.session == nil,
               step == .loading {
                api.forget()
                step = .email
            }
        }
        busy = false
    }

    private func enter() async throws {
        var mine = try await api.rpc("my_account", as: MyAccount?.self)
        guard mine != nil else { return try await beforeJoining() }
        if mine?.suspended == true {
            step = .closed
            error = "This account is suspended."
            return
        }
        try await api.raw("claim_allowance")
        mine = try await api.rpc("my_account", as: MyAccount?.self)
        account = mine
        step = .inside
    }

    private func beforeJoining() async throws {
        nda = try await api.rpc("current_nda", as: NDA?.self)
        guard let nda else {
            step = .closed
            error = "Joining is not open yet. Try again later."
            return
        }
        if nda.needsCode == true {
            step = .invite
        } else {
            step = nda.signed ? .join : .nda
        }
    }
}

/// The app's root: the gate until someone is signed in, then the pages.
struct GateView: View {
    @StateObject private var gate = GateModel()

    var body: some View {
        Group {
            if gate.step == .inside, let account = gate.account {
                RootView(account: account, onSignedOut: { gate.signedOut() })
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Image(.logo)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 34)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                            .accessibilityLabel("prpht")
                        form
                        if !gate.error.isEmpty {
                            Text(gate.error)
                                .font(zalando(.semibold, 13))
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .task { await gate.begin() }
    }

    @ViewBuilder
    private var form: some View {
        switch gate.step {
        case .loading, .inside:
            ProgressView().frame(maxWidth: .infinity)
        case .email:  EmailStep(gate: gate)
        case .code:   CodeStep(gate: gate)
        case .invite: InviteStep(gate: gate)
        case .nda:    NDAStep(gate: gate)
        case .join:   JoinStep(gate: gate)
        case .closed:
            GateButton(title: "Try again", gate: gate) { await gate.retry() }
            Button("Sign out") { gate.signedOut() }
                .font(zalando(.semibold, 13))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }
}

private struct GateButton: View {
    let title: String
    @ObservedObject var gate: GateModel
    var ready = true
    let action: () async -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            Group {
                if gate.busy { ProgressView().tint(Brand.onAccent) } else { Text(title) }
            }
            .font(zalando(.bold, 16))
            .foregroundStyle(Brand.onAccent)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 14).fill(Brand.accent(scheme)))
        }
        .buttonStyle(SquishButtonStyle())
        .disabled(gate.busy || !ready)
        .opacity(ready ? 1 : 0.55)
    }
}

private extension View {
    func gateField() -> some View {
        font(zalando(.semibold, 16))
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.06)))
    }
}

private func gateTitle(_ title: String, _ text: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        Text(title).font(zalando(.heavy, 24))
        Text(text).font(zalando(.regular, 13)).foregroundStyle(.secondary)
    }
}

private struct EmailStep: View {
    @ObservedObject var gate: GateModel

    var body: some View {
        gateTitle("Sign in", "We will email you a code.")
        TextField("Email", text: $gate.email)
            .textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .gateField()
        GateButton(title: "Email me a code", gate: gate, ready: gate.email.contains("@")) {
            await gate.sendCode()
        }
    }
}

private struct CodeStep: View {
    @ObservedObject var gate: GateModel
    @State private var code = ""

    var body: some View {
        gateTitle("Enter the code", "We emailed it to \(gate.email).")
        TextField("Code from the email", text: $code)
            .textContentType(.oneTimeCode)
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .gateField()
        GateButton(title: "Sign in", gate: gate, ready: !code.isEmpty) {
            await gate.check(code: code)
        }
        Button("Use a different email") { gate.signedOut() }
            .font(zalando(.semibold, 13))
            .frame(maxWidth: .infinity, minHeight: 44)
    }
}

private struct InviteStep: View {
    @ObservedObject var gate: GateModel
    @State private var code = ""

    var body: some View {
        gateTitle("Your invite code", "You need an invite code from a member.")
        TextField("Invite code", text: $code)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .gateField()
        GateButton(title: "Continue", gate: gate, ready: !code.isEmpty) {
            await gate.checkInvite(code)
        }
        Button("Use a different email") { gate.signedOut() }
            .font(zalando(.semibold, 13))
            .frame(maxWidth: .infinity, minHeight: 44)
    }
}

private struct NDAStep: View {
    @ObservedObject var gate: GateModel
    @State private var name = ""
    @State private var agree = false

    var body: some View {
        gateTitle("Before you join", "Read and sign the agreement.")
        ScrollView {
            Text(gate.nda?.body ?? "")
                .font(zalando(.regular, 13))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .frame(height: 260)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
        ShareLink(item: gate.nda?.body ?? "") {
            Text("Keep a copy").font(zalando(.semibold, 13)).frame(minHeight: 44)
        }
        TextField("Your full name", text: $name)
            .textContentType(.name)
            .gateField()
        Toggle("I agree", isOn: $agree)
            .font(zalando(.semibold, 15))
            .tint(Brand.whiteGrape)
        GateButton(title: "Sign", gate: gate, ready: agree && !name.isEmpty) {
            await gate.sign(name: name, agree: agree)
        }
    }
}

private struct JoinStep: View {
    @ObservedObject var gate: GateModel
    @State private var code = ""
    @State private var username = ""
    @State private var display = ""
    @State private var born = Calendar.current.date(byAdding: .year, value: -18, to: Date()) ?? Date()

    var body: some View {
        gateTitle("Join the beta", "You need an invite code from a member.")
        TextField("Invite code", text: $code)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .gateField()
        TextField("Username", text: $username)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .gateField()
        TextField("Your name", text: $display)
            .textContentType(.name)
            .gateField()
        DatePicker("Date of birth", selection: $born, in: ...Date(), displayedComponents: .date)
            .font(zalando(.semibold, 15))
        GateButton(title: "Join", gate: gate,
                   ready: !code.isEmpty && !username.isEmpty && !display.isEmpty) {
            await gate.join(code: code, username: username, display: display, born: born)
        }
        .onAppear { if code.isEmpty { code = gate.invite } }
    }
}
