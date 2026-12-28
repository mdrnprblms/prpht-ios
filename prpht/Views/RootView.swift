//
//  RootView.swift
//  prpht
//
//  Four pages (For You / Betslip / Fixtures / Friends) with the persistent
//  bottom bar: four page tabs + centre create button, matching the web layout.
//  Pages are switched by the bar only — there is deliberately no horizontal
//  swipe, so the vertical drag on the For You feed owns the gesture. Sheets
//  slide up from the bottom.
//

import SwiftUI

struct RootView: View {
    @StateObject private var state: AppState
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var minutesOn = 0

    init(account: MyAccount, onSignedOut: @escaping () -> Void) {
        _state = StateObject(wrappedValue: AppState(account: account, onSignedOut: onSignedOut))
    }

    var body: some View {
        ZStack {
            // The betslip sheet stops at 0.85 and leaves the field showing, so
            // it is deliberately not in here; these two cover it outright.
            BlobBackgroundView(teamColor: currentTeamColor,
                               paused: state.groupSheet != nil || state.gameRoute != nil)
                .ignoresSafeArea()

            // All four stay mounted and are cross-faded rather than rebuilt, so
            // each page keeps its scroll position and feed index across taps.
            ZStack {
                layer(.forYou)   { ForYouView(state: state) }
                layer(.betslip)  { SportsbookView(state: state) }
                layer(.fixtures) { FixturesTimelineView(state: state) }
                layer(.friends)  { FriendsView(state: state) }
            }
            // Attached here rather than to the outer ZStack: two .sheet
            // modifiers on one view fight over the presentation.
            .sheet(isPresented: $state.slipExpanded) {
                BetSlipSheet(state: state)
                    .presentationDetents([.fraction(0.85)])
                    .presentationDragIndicator(.hidden)
            }

            VStack(spacing: 0) {
                Spacer()
                if state.slipBarVisible {
                    BetSlipBar(state: state)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
                PageNavBar(state: state)
            }
            .zIndex(1)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: state.slipBarVisible)
        }
        // Read again each time the app comes back, then keep up while it is open.
        .task(id: phase) {
            guard phase == .active else { return }
            await state.refresh()
            await state.keepUpToDate()
        }
        .task { await state.loadExtras() }
        // A reminder for every half hour the app is on screen.
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await pause(1800)
                guard !Task.isCancelled else { return }
                minutesOn += 30
                state.showToast("You have been on prpht for \(minutesOn) minutes")
            }
        }
        .alert(state.namePrompt?.title ?? "", isPresented: Binding(get: { state.namePrompt != nil },
                                                                   set: { if !$0 { state.namePrompt = nil } })) {
            Button("Yes") { state.acceptNamePrompt() }
            Button("Not now", role: .cancel) {}
        } message: {
            Text(state.namePrompt?.message ?? "")
        }
        .overlay(alignment: .top) {
            if let toast = state.toast {
                ToastView(text: toast)
                    .padding(.top, 8)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.toast)
        // One sheet for group bets and events, sliding up from the bottom.
        .sheet(item: $state.groupSheet) { sheet in
            GroupSheetView(state: state, sheet: sheet)
        }
        // Games take the whole screen.
        .fullScreenCover(isPresented: Binding(get: { state.gameRoute != nil },
                                              set: { if !$0 { state.gameRoute = nil } })) {
            GameScreen(state: state)
        }
    }

    /// One page of the stack: only the selected one is visible, hit-testable
    /// and reachable by VoiceOver.
    @ViewBuilder
    private func layer<V: View>(_ p: FeedPage, @ViewBuilder _ content: () -> V) -> some View {
        let active = state.page == p
        content()
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
            .zIndex(active ? 1 : 0)
    }

    private var currentTeamColor: Color {
        // For You follows the card in view — its team/event colour, the way the
        // web reads the centred card. The other pages have no single event, so
        // each keeps a fixed stop from the companion wash.
        switch state.page {
        case .forYou:
            return state.focusColorHex.map { Color(hexString: $0) } ?? Brand.whiteGrape
        case .betslip:  return Wash.pacificCyan
        case .fixtures: return Wash.graniteGreen
        case .friends:  return Wash.lavenderBlue
        }
    }
}

// MARK: - Bottom nav bar

struct PageNavBar: View {
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            tab(.forYou)
            tab(.betslip)
            plusButton
            tab(.fixtures)
            tab(.friends)
        }
        .frame(height: 56)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .background(
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(alignment: .top) {
                    Divider().opacity(0.3)
                }
                .ignoresSafeArea(edges: .bottom)
        )
    }

    @ViewBuilder
    private func tab(_ p: FeedPage) -> some View {
        let active = state.page == p
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                state.page = p
            }
        } label: {
            Text(p.label.uppercased())
                .font(zalando(.bold, 10))
                .kerning(1.2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(active ? AnyShapeStyle(Brand.onAccent) : AnyShapeStyle(Color.secondary))
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(active ? Brand.accent(scheme) : .clear)
                )
                .overlay(alignment: .topTrailing) {
                    if p == .friends && state.hasNews {
                        Circle().fill(Color.red).frame(width: 7, height: 7)
                            .accessibilityLabel("Something new")
                    }
                }
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    /// Centre create (+) button — opens the group bet sheet.
    private var plusButton: some View {
        Button {
            state.groupSheet = .newSweep(event: nil)
        } label: {
            Image(systemName: "plus")
                .font(zalando(.bold, 18))
                .foregroundStyle(Brand.onAccent)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Brand.accent(scheme)))
                .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
        }
        .buttonStyle(SquishButtonStyle())
        .accessibilityLabel("Create group bet")
    }
}

/// Small press-in effect like the web's active:scale-90.
struct SquishButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - Toast

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(zalando(.semibold, 13))
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Capsule().fill(Color.black.opacity(0.75)))
            .foregroundStyle(.white)
            .padding(.horizontal, 40)
    }
}
