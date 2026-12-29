import HarborKit
import SwiftUI

/// A link that was pasted into the field: what it is, and Play.
struct LinkCard: View {
    let desk: LinkDesk

    var body: some View {
        if desk.link == .magnet(nil) { Nothing(symbol: "link", title: tr("That does not look like a valid magnet link or infohash.")).frame(maxWidth: .infinity).frame(minHeight: 380) }
        else {
            VStack(alignment: .leading, spacing: 20) {
                LineLook(name: name, line: line) { picture } under: { EmptyView() }
                if case .picking(let files) = desk.phase { list(files).transition(.opacity) }
                else { MainButton(tr("Play"), symbol: "play.fill", busy: desk.phase == .starting) { desk.play() } }
            }
            .padding(.top, 12).animation(Motion.quick, value: desk.phase)
        }
    }

    private var address: String? { if case .video(let a)? = desk.link { a } else { nil } }

    private var name: String {
        if let address { return PastedLink.fileName(address) ?? tr("Direct stream") }
        if case .magnet(let m?)? = desk.link { return desk.match?.meta.name ?? m.shown }
        return ""
    }

    private var line: String {
        if case .failed(let why) = desk.phase { return why }
        if let address { return TitleLine.joined([tr("Direct link"), URL(string: address)?.host()]) }
        guard let m = desk.match else { return tr("Torrent link") }
        guard let s = m.season, let e = m.episode else { return TitleLine.joined([tr("Torrent link"), m.meta.releaseInfo]) }
        return TitleLine.joined([tr("S{season} · E{episode}", ["season": s, "episode": e]), desk.episodeName])
    }

    @ViewBuilder private var picture: some View {
        if let m = desk.match { Art(url: m.meta.poster, side: LineSize.picture * 1.5).frame(width: LineSize.picture, height: LineSize.picture * 1.5).clipShape(.rect(cornerRadius: 8)).transition(.opacity) }
        else { Image(systemName: address == nil ? "square.stack.3d.down.right" : "link").font(.title3).foregroundStyle(Theme.ink).frame(width: LineSize.picture, height: LineSize.picture).background(Theme.surface, in: .rect(cornerRadius: 12)).transition(.opacity) }
    }

    private func list(_ files: [TorrentSource.File]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tr("{count} playable files", ["count": files.count])).font(.headline).foregroundStyle(Theme.ink)
                Spacer()
                Button(tr("common.cancel")) { _ = desk.stepBack() }.buttonStyle(.glass)
            }
            ForEach(files, id: \.index) { f in
                Button { desk.play(f) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "play.fill").font(.footnote).foregroundStyle(Theme.inkMuted)
                        Text(verbatim: (f.path as NSString).lastPathComponent).font(.subheadline).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 48).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
