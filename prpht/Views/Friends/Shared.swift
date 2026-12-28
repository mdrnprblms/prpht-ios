//
//  Shared.swift
//  prpht
//
//  Pieces the friends, group bet and event screens share.
//

import SwiftUI
import UIKit
import EventKit

/// Initials on the brand colour, for anyone without a picture.
struct ZCircle: View {
    let letter: String
    let colorHex: String
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(Color(hexString: colorHex))
            .frame(width: size, height: size)
            .overlay(
                Text(letter)
                    .font(zalando(.black, size * 0.42))
                    .foregroundStyle(colorHex.uppercased() == "#A6BE47" ? Brand.onAccent : .white)
            )
    }
}

/// A person, wherever one is shown: their picture, or their initial, with the
/// founding tester frame round it if they wear it.
@MainActor
struct FriendAvatar: View {
    let who: String
    var size: CGFloat = 36
    @ObservedObject private var faces = Faces.shared

    var body: some View {
        let face = faces.face(who)
        let initial = ZCircle(letter: String((face?.name ?? who).prefix(1)).uppercased(),
                              colorHex: "#A6BE47", size: size)
        Group {
            if let url = faces.url(face) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    initial
                }
                .frame(width: size, height: size)
                .clipShape(Circle())
            } else {
                initial
            }
        }
        .overlay {
            if face?.frame == true {
                Circle().strokeBorder(Brand.winGreen, lineWidth: max(2, size * 0.07))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if face?.frame == true {
                Text("£")
                    .font(.custom(ZFont.black, fixedSize: size * 0.2))
                    .foregroundStyle(Brand.onAccent)
                    .frame(width: size * 0.34, height: size * 0.34)
                    .background(Circle().fill(Brand.whiteGrape))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The small outlined button used beside names.
struct SmallButton: View {
    let title: String
    var filled = false
    var destructive = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(zalando(.bold, 12))
                .foregroundStyle(filled ? Brand.onAccent : destructive ? Color.red : Brand.brandText(scheme))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(filled ? Brand.accent(scheme) : Color.clear))
                .overlay(Capsule().strokeBorder(filled ? Color.clear : Brand.whiteGrape))
        }
        // Each button in a list row stays its own target.
        .buttonStyle(.borderless)
    }
}

/// "14:05 - Today", from a server timestamp.
func whenLabel(_ text: String) -> String { KickoffParser.label(from: text) }

/// The time for something sent today, the date before that.
func sentLabel(_ text: String) -> String {
    guard let date = serverDate(text) else { return "" }
    return Calendar.current.isDateInToday(date)
        ? date.formatted(.dateTime.hour().minute())
        : date.formatted(.dateTime.day().month(.abbreviated))
}

/// A square cut from the middle, small. Redrawing it also drops where it was taken.
func squareJPEG(_ data: Data) -> Data? {
    guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
    let side = min(image.size.width, image.size.height) * image.scale
    let out = min(512, side)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let scale = out / side
    let width = image.size.width * image.scale * scale
    let height = image.size.height * image.scale * scale
    return UIGraphicsImageRenderer(size: CGSize(width: out, height: out), format: format)
        .jpegData(withCompressionQuality: 0.85) { _ in
            image.draw(in: CGRect(x: (out - width) / 2, y: (out - height) / 2, width: width, height: height))
        }
}

@MainActor
func addToCalendar(title: String, start: Date, state: AppState) {
    let store = EKEventStore()
    let finish: (Bool, Error?) -> Void = { granted, _ in
        Task { @MainActor in
            guard granted else { return state.showToast("Calendar access denied") }
            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = start
            event.endDate = start.addingTimeInterval(2 * 3600)
            event.calendar = store.defaultCalendarForNewEvents
            do {
                try store.save(event, span: .thisEvent)
                state.showToast("Added to calendar")
            } catch {
                state.showToast("Couldn't save event")
            }
        }
    }
    if #available(iOS 17.0, *) {
        store.requestFullAccessToEvents(completion: finish)
    } else {
        store.requestAccess(to: .event, completion: finish)
    }
}
