//
//  TimelineMap.swift
//  prpht
//
//  The snaking pathway + orb nodes, sized explicitly so ScrollView gives it
//  real height (GeometryReader alone collapses inside a ScrollView), with
//  day / week / month rules ruled across it.
//

import SwiftUI

struct TimelineMap: View {
    let clusters: [FixtureCluster]
    let watchParties: [String: WatchParty]
    @Binding var expanded: String?
    @Environment(\.colorScheme) private var scheme

    // Raised from 172 to leave room for a date rule in the gap between two
    // nodes: an orb plus its two lines of label already fills ~150 of it.
    private let spacing: CGFloat = 220
    // Deep enough for the rule that opens the bottom day, under the first orb.
    private let padBottom: CGFloat = 152
    private let padTop: CGFloat = 84
    private let amplitude: CGFloat = 25   // % either side of centre
    @State private var mapWidth: CGFloat = 0

    /// index in `clusters` == chronological position; i=0 is soonest (bottom).
    private func nodeX(_ i: Int) -> CGFloat {
        mapWidth * (0.5 + amplitude / 100 * sin(Double(i) * 1.05 + 0.5))
    }
    private func nodeY(_ i: Int, height: CGFloat) -> CGFloat {
        height - padBottom - CGFloat(i) * spacing
    }
    private var mapHeight: CGFloat {
        padBottom + padTop + spacing * CGFloat(max(0, clusters.count - 1))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            pathLayer
            markerLayer
            nodeLayer
        }
        .frame(height: mapHeight)
        .background(
            GeometryReader { geo in
                Color.clear.onAppear { mapWidth = geo.size.width }
                    .onChange(of: geo.size.width) { mapWidth = $0 }
            }
        )
    }

    private func curvePoints() -> [CGPoint] {
        clusters.enumerated().map { i, _ in
            CGPoint(x: nodeX(i), y: nodeY(i, height: mapHeight))
        }
    }

    private func snakePath() -> Path {
        var p = Path()
        let pts = curvePoints()
        guard let first = pts.first else { return p }
        p.move(to: first)
        for (i, pt) in pts.enumerated() where i > 0 {
            let prev = pts[i - 1]
            let k = spacing * 0.45
            p.addCurve(to: pt,
                       control1: CGPoint(x: prev.x, y: prev.y - k),
                       control2: CGPoint(x: pt.x, y: pt.y + k))
        }
        return p
    }

    private var pathLayer: some View {
        let path = snakePath()
        return ZStack {
            path.stroke(Brand.accent(scheme).opacity(0.25),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round))
            path.stroke(Brand.accent(scheme),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                           dash: [1, 9]))
        }
    }

    private var nodeLayer: some View {
        ForEach(Array(clusters.enumerated()), id: \.element.id) { i, c in
            FixtureOrbNode(
                cluster: c,
                isNext: i == 0,
                party: watchParties[c.id],
                expanded: expanded == c.id
            )
            .position(x: nodeX(i), y: nodeY(i, height: mapHeight))
            .id(c.id)
            .onTapGesture {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                    expanded = (expanded == c.id) ? nil : c.id
                }
            }
        }
    }

    // MARK: - Date rules

    private var markerLayer: some View {
        ForEach(markers) { marker in
            DateRule(marker: marker)
                .frame(width: mapWidth)
                .position(x: mapWidth / 2, y: marker.y)
        }
    }

    /// One rule per day that actually has fixtures. Empty days are simply not
    /// drawn — the map keeps its even node rhythm and the dates on the rules
    /// say how much of the calendar was skipped.
    private var markers: [DateRule.Marker] {
        let cal = Calendar.current
        var out: [DateRule.Marker] = []
        var previousDay: Date? = nil

        for (i, c) in clusters.enumerated() {
            guard let day = KickoffParser.date(from: c.info.time) else { continue }
            if let previousDay, cal.isDate(previousDay, inSameDayAs: day) { continue }

            let kind: DateRule.Kind
            if let previousDay {
                if !cal.isDate(previousDay, equalTo: day, toGranularity: .month) {
                    kind = .month
                } else if !cal.isDate(previousDay, equalTo: day, toGranularity: .weekOfYear) {
                    kind = .week
                } else {
                    kind = .day
                }
            } else {
                kind = .day
            }

            // The rule opens its day, so it sits below that day's first orb:
            // halfway down to the previous one, or under the foot of the map
            // for the bottom day.
            let y = i == 0
                ? mapHeight - 46
                : (nodeY(i, height: mapHeight) + nodeY(i - 1, height: mapHeight)) / 2

            out.append(DateRule.Marker(id: c.id, y: y, kind: kind, date: day))
            previousDay = day
        }
        return out
    }
}

/// A day / week / month marker: the date centred on the map with a short rule
/// either side, rather than a band across the full width.
struct DateRule: View {
    enum Kind { case day, week, month }

    struct Marker: Identifiable {
        let id: String
        let y: CGFloat
        let kind: Kind
        let date: Date
    }

    let marker: Marker
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            stub
            label
            stub
        }
    }

    private var stub: some View {
        Rectangle()
            .fill(lineColour)
            .frame(width: marker.kind == .day ? 44 : 60,
                   height: marker.kind == .day ? 1 : 2)
    }

    @ViewBuilder
    private var label: some View {
        switch marker.kind {
        case .day:
            chip {
                Text(dayText)
                    .font(zalando(.bold, 10))
                    .kerning(1.2)
                    .foregroundStyle(.secondary)
            }
        case .week:
            chip {
                Text("WEEK OF \(dayText)")
                    .font(zalando(.black, 10))
                    .kerning(1.2)
                    .foregroundStyle(Brand.textBrand)
            }
        case .month:
            chip {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.month.string(from: marker.date).uppercased())
                        .font(zalando(.black, 15))
                        .kerning(1.5)
                        .foregroundStyle(Brand.textBrand)
                    Text(dayText)
                        .font(zalando(.bold, 9))
                        .kerning(1.2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Legible over the ambient blob field, which is whatever colour the card
    /// in view happens to be.
    private func chip<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(.horizontal, 10)
            .padding(.vertical, marker.kind == .month ? 7 : 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(marker.kind == .day
                                  ? Color.primary.opacity(0.08)
                                  : Brand.sageBorder)
            )
    }

    private var lineColour: Color {
        switch marker.kind {
        case .day:   return Color.primary.opacity(0.12)
        case .week:  return Brand.accent(scheme).opacity(0.5)
        case .month: return Brand.accent(scheme)
        }
    }

    /// "TODAY · WED 26 AUG" / "TOMORROW · THU 27 AUG" / "SAT 29 AUG", matching
    /// how the orbs above the rule name their kickoff.
    private var dayText: String {
        let cal = Calendar.current
        let stamp = Self.day.string(from: marker.date).uppercased()
        if cal.isDateInToday(marker.date) { return "TODAY · \(stamp)" }
        if cal.isDateInTomorrow(marker.date) { return "TOMORROW · \(stamp)" }
        return stamp
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEE d MMM"
        return f
    }()

    private static let month: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "MMMM"
        return f
    }()
}
