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

    init(account: MyAccount, onSignedOut: @escaping () -> Void) {
        _state = StateObject(wrappedValue: AppState(account: account, onSignedOut: onSignedOut))
    }

    var body: some View {
        ZStack {
            // The betslip sheet stops at 0.85 and leaves the field showing, so
            // it is deliberately not in here; these two cover it outright.
            BlobBackgroundView(teamColor: currentTeamColor,
                               paused: state.openMatch != nil || state.showNewGroupBet)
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
        .task { await state.refresh() }
        .onChange(of: phase) { phase in
            if phase == .active { Task { await state.refresh() } }
        }
        // Head-to-head panels. Overlays, not sheets — see the note above the
        // betslip sheet: a second sheet on this branch never presents.
        // Both animations sit inside their own overlay rather than on the
        // chain. Hung off the outer view they applied to everything above them
        // — the field and all four pages — so opening a match animated the
        // whole app, and anything else that changed in the same update got
        // dragged into the spring with it.
        .overlay {
            ZStack {
                if state.showChallengePicker {
                    ChallengePickerOverlay(state: state)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: state.showChallengePicker)
            .zIndex(3)
        }
        .overlay {
            ZStack {
                if let match = state.openMatch {
                    HeadToHeadOverlay(state: state, match: match)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                }
            }
            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: state.openMatch?.id)
            .zIndex(4)
        }
        .overlay(alignment: .top) {
            if let toast = state.toast {
                ToastView(text: toast)
                    .padding(.top, 8)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.toast)
        // Group bet sheet slides UP from the bottom.
        .sheet(isPresented: $state.showNewGroupBet) {
            NewGroupBetSheet(state: state)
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
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    /// Centre create (+) button — opens the group bet sheet.
    private var plusButton: some View {
        Button {
            state.newBet = NewGroupBetDraft()
            state.showNewGroupBet = true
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
