import HarborKit
import Observation
import SwiftUI

struct LinkCard: View {
    let desk: LinkDesk
    private static let art: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if desk.link == .magnet(nil) {
                PageNote(symbol: "link", title: tr("That does not look like a valid magnet link or infohash."), text: "")
            } else {
                card
                if case .picking(let files) = desk.phase { list(files).transition(.opacity) }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.vertical, 28)
    }

    private var line: String {
        if case .failed(let why) = desk.phase { return why }
        if let m = desk.match {
            guard let s = m.season, let e = m.episode else { return m.meta.releaseInfo ?? "" }
            return [tr("S{season} · E{episode}", ["season": s, "episode": e]), desk.episodeName].compactMap { $0 }.joined(separator: " · ")
        }
        if case .video(let address)? = desk.link { return URL(string: address)?.host() ?? "" }
        return tr("Streams directly from peers over your own connection.")
    }

    private var name: String {
        switch desk.link {
        case .video(let address)?: PastedLink.fileName(address) ?? tr("Direct stream")
        case .magnet(let m?)?: desk.match?.meta.name ?? m.shown
        default: ""
        }
    }

    private var isVideo: Bool { if case .video? = desk.link { true } else { false } }

    private var card: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { picture; words.frame(minWidth: 300, maxWidth: .infinity, alignment: .leading); button }
            VStack(alignment: .leading, spacing: 18) { HStack(spacing: 18) { picture; words.frame(maxWidth: .infinity, alignment: .leading) }; button }
        }
        .padding(20)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
        .animation(Motion.quick, value: desk.phase)
    }

    @ViewBuilder private var picture: some View {
        if let m = desk.match {
            RemoteImage(m.meta.poster, width: Self.art, height: Self.art * 1.5).frame(width: Self.art, height: Self.art * 1.5)
                .background(Theme.elevated).clipShape(.rect(cornerRadius: 9)).transition(.opacity)
        } else {
            Image(systemName: isVideo ? "link" : "point.3.connected.trianglepath.dotted").font(.system(size: 22, weight: .medium)).foregroundStyle(Theme.ink)
                .frame(width: Self.art, height: Self.art).background(Theme.fillWell, in: .circle).transition(.opacity)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 5) {
            FactLabel(text: isVideo ? tr("Direct link") : tr("Torrent link"))
            Text(verbatim: name).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
            if !line.isEmpty { Text(verbatim: line).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(3).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity) }
        }
    }

    private var button: some View {
        let busy = desk.phase == .starting
        return ArtAction(id: CardID(row: LinkDesk.row, item: "play"), nav: desk.nav, primary: true, title: busy ? tr("Starting") : tr("Play"), symbol: busy ? "hourglass" : "play.fill", action: desk.play)
            .disabled(busy)
    }

    private func list(_ files: [TorrentSource.File]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("{count} playable files", ["count": files.count])).font(Typeface.heading).foregroundStyle(Theme.ink).padding(.bottom, 6)
            LazyVStack(spacing: 2) {
                ForEach(files, id: \.index) { f in
                    CardButton(id: CardID(row: LinkDesk.row, item: String(f.index)), nav: desk.nav, press: { _ in desk.play(f) }) { lit in
                        HStack(spacing: 14) {
                            Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(lit ? Theme.ink : Theme.inkSubtle)
                            Text(verbatim: f.path.split(separator: "/").last.map(String.init) ?? f.path).font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 12)
                            Text(verbatim: f.length > 0 ? ByteCountFormatter.string(fromByteCount: f.length, countStyle: .file) : "").font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                        }
                        .padding(.horizontal, 14).frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised.opacity(lit ? 0.7 : 0)))
                        .animation(Motion.quick, value: lit)
                    }
                    .help(f.path)
                }
            }
            .padding(.horizontal, -14)
        }
    }
}
