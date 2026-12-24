import AppKit
import HarborKit
import SwiftUI

/// A circuit drawn from its outline ("M x,y L x,y …").
struct TrackShape: Shape {
    let path: String

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let scale = min(rect.width / 600, rect.height / 330), dx = rect.midX - 300 * scale, dy = rect.midY - 165 * scale
        for step in path.split(separator: " ") {
            guard let kind = step.first else { continue }
            if kind == "Z" || kind == "z" { p.closeSubpath(); continue }
            let xy = (kind.isLetter ? step.dropFirst() : step).split(separator: ",").compactMap { Double($0) }
            guard xy.count == 2 else { continue }
            let at = CGPoint(x: dx + xy[0] * scale, y: dy + xy[1] * scale)
            if kind == "M" { p.move(to: at) } else { p.addLine(to: at) }
        }
        return p
    }
}

/// The circuit of a race (f1-track.tsx).
struct TrackPart: View {
    let race: F1.Race
    let width: CGFloat
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let track = F1.track(race.circuit), wide = width > 640
        let words = VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: race.circuitName).font(Typeface.title).foregroundStyle(Theme.ink)
            Text(verbatim: race.place).font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            if let track { Text(verbatim: "\((Double(track.length) / 1000).formatted(.number.precision(.fractionLength(3)).locale(SportsWords.locale))) km").font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink).padding(.top, 6) }
            Text(track == nil ? tr("A circuit map is not available yet.") : tr("Circuit outline · not live car positions")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
        }
        let map = Group {
            if let track {
                TrackShape(path: track.path).trim(from: 0, to: drawn || reduceMotion ? 1 : 0).stroke(Theme.ink, style: .init(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .frame(height: wide ? 240 : 190).accessibilityLabel(Text(verbatim: "\(race.circuitName) — \(tr("Circuit layout"))"))
                    .onAppear { withAnimation(.easeInOut(duration: 1.1)) { drawn = true } }
            }
        }
        Group {
            if wide { HStack(spacing: 32) { words.frame(maxWidth: 300, alignment: .leading); map.frame(maxWidth: .infinity) } } else { VStack(alignment: .leading, spacing: 20) { words; map } }
        }
        .slab(24)
        .environment(\.layoutDirection, .leftToRight)
        .id(race.id).transition(.opacity)
    }
}

/// The track of a race as its publisher shows it (racing-venue.tsx).
struct VenuePart: View {
    let app: AppModel
    let game: SportsGame
    var track: String?
    var trackId: Int?
    let width: CGFloat
    @State private var photo = false

    var body: some View {
        if let v = RacingVenues.venue(league: game.league, venue: track ?? game.context?.venue, name: game.context?.name ?? game.home.name, startMs: game.startMs, trackId: trackId) {
            let picture = photo ? v.photo ?? v.map : v.map ?? v.photo, isMap = picture == v.map && picture != nil
            VStack(alignment: .leading, spacing: 16) {
                if let picture {
                    let tall: CGFloat = width < 640 ? 220 : 340, name = "\(v.name) · \(isMap ? tr("Circuit map") : tr("Venue photo"))"
                    let whole = { app.desk.ask { close in WholePicture(address: picture, name: name, drawn: isMap, room: PlayerModel.window?.contentView?.bounds.size ?? CGSize(width: 1000, height: 700), close: close) } }
                    Button(action: whole) { Group {
                        // Drawn dark on nothing or on white: turned over, only its lines stay.
                        if isMap { RemoteImage(picture, width: min(width, 1000) - 48, height: tall - 48, contentMode: .fit).frame(width: min(width, 1000) - 48, height: tall - 48).colorInvert().hueRotation(.degrees(180)).blendMode(.screen) }
                        else { RemoteImage(picture, width: min(width, 1000), height: tall, contentMode: .fit) }
                    }
                    .frame(maxWidth: .infinity).frame(height: tall)
                    .background(Theme.surface).compositingGroup().clipShape(.rect(cornerRadius: Theme.panelRadius)).contentShape(Rectangle())
                    }
                        .buttonStyle(.plain).help(tr("Open full-size image")).accessibilityLabel(Text(verbatim: "\(tr("Open full-size image")), \(name)"))
                        .spot("venue-whole", radius: Theme.panelRadius, press: whole)
                        .id(picture).transition(.opacity)
                }
                HStack(alignment: .top, spacing: 14) {
                    if let logo = v.logo { SportsMark([logo], size: 48) { Image(systemName: "mappin.and.ellipse").foregroundStyle(Theme.inkSubtle) } }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: v.name).font(Typeface.heading).foregroundStyle(Theme.ink)
                        Text(verbatim: [v.location, v.length, v.layout == "oval" ? tr("Oval") : v.layout == "street" ? tr("Street circuit") : tr("Road course")].compactMap { $0 }.joined(separator: " · ")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                        if isMap { Text(tr("Circuit map · not live car positions")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                    }
                }
                Flow(spacing: 10) {
                    if v.map != nil, v.photo != nil {
                        let turn = { withAnimation(Motion.open) { photo.toggle() } }
                        Button(photo ? tr("Circuit map") : tr("Venue photo"), action: turn).buttonStyle(PillButton()).spot("venue-picture", radius: 19, press: turn)
                    }
                    OutLink(label: v.sourceName, address: v.sourceUrl)
                    if let w = v.website { OutLink(label: tr("Venue website"), address: w) }
                }
            }
        }
    }
}

/// A picture as large as the window has room for.
private struct WholePicture: View {
    let address: String
    let name: String
    /// Drawn dark on nothing: turned over, as in the page.
    let drawn: Bool
    let room: CGSize
    let close: () -> Void

    var body: some View {
        let w = room.width - 160, h = room.height - 210
        VStack(spacing: 14) {
            Button(action: close) {
                Group {
                    if drawn { RemoteImage(address, width: w, height: h, contentMode: .fit).colorInvert().hueRotation(.degrees(180)) } else { RemoteImage(address, width: w, height: h, contentMode: .fit) }
                }
                .frame(width: w, height: h).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(tr("Close"))
            HStack(spacing: 10) {
                Text(verbatim: name).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(1)
                Spacer()
                OutLink(label: tr("Open in browser"), address: address)
                Button(tr("Close"), action: close).buttonStyle(PillButton()).keyboardShortcut(.cancelAction)
            }
        }
        .frame(width: w)
    }
}
