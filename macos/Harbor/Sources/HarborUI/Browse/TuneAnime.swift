import HarborKit
import Observation
import SwiftUI

/// "Top Picks for You" on Anime: others on each visit. What the next visit shows is made during this
/// one, so the row stands at once and doesn't change under who is looking at it.
@MainActor
@Observable
final class AnimePicksModel {
    static let row = "topPicks"
    private struct Kept: Codable {
        var now: [TitleRef] = [], next: [TitleRef] = []
        var shown = ShownPicks()
        /// What `next` was made for, and when.
        var tuning = "", made = 0
    }
    private(set) var items: [TitleRef] = []
    @ObservationIgnored private unowned let session: BrowseSession
    @ObservationIgnored private let store = FileStore("anime-picks")
    @ObservationIgnored private var kept = Kept()
    @ObservationIgnored private var task: (mark: String, run: Task<Void, Never>)?

    init(_ session: BrowseSession) {
        self.session = session
        kept = store.string(session.profile.syncId).flatMap { try? JSONDecoder().decode(Kept.self, from: Data($0.utf8)) } ?? Kept()
        items = (kept.next.isEmpty ? kept.now : kept.next).filter { !session.isWatched($0) }
    }

    /// The page was opened, or tuned. Asked for once the page's own rows are there: MyAnimeList answers one question at a time.
    func load(_ model: AppModel, hero: [TitleRef]) {
        let tuning = AnimeTuning(model.settings), mark = "\(tuning.genres.prefix(3))|\(tuning.hiddenOrigins.sorted())|\(tuning.hideWatched)"
        guard !session.isKid, task?.mark != mark else { return }
        let watching = model.continueWatching(.anime).map(\.title), taken = Set((hero + watching).map(\.id))
        let ready = kept.tuning == mark && nowMs() - kept.made < 86_400_000 ? kept.next.filter { !session.isWatched($0) && !taken.contains($0.id) } : []
        if !ready.isEmpty { show(ready) }
        let finished = session.library.history.filter(\.watched).map { Meta(id: $0.item.id, type: $0.item.type, name: $0.item.name) }
        let seen = SeenTitles(ids: tuning.hideWatched ? session.watchedIds : [])
        task?.run.cancel()
        task = (mark, Task { [weak self, session] in
            var shows = ready.isEmpty
            while let self, !Task.isCancelled {
                let found = await session.browsing.animePicks(tuning, watching: watching.map(Meta.init), finished: finished, hero: hero.map(Meta.init), seen: seen, shown: kept.shown).map(TitleRef.init)
                guard !Task.isCancelled else { return }
                if shows, !found.isEmpty { withAnimation(Motion.quick) { self.show(found) }; shows = false; continue }
                (kept.next, kept.tuning, kept.made) = (found, mark, nowMs())
                save()
                task = nil
                return
            }
        })
    }

    private func show(_ picks: [TitleRef]) {
        items = picks
        (kept.now, kept.next) = (picks, [])
        kept.shown.show(picks.map(\.name))
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(kept) { store.set(String(decoding: d, as: UTF8.self), for: session.profile.syncId) }
    }
}

extension Meta {
    init(_ t: TitleRef) { self.init(id: t.id, type: t.type, name: t.name, poster: t.poster, background: t.background) }
}

struct TuneButton: View {
    let model: AppModel
    var body: some View {
        Button { model.desk.ask { close in TuneAnime(model: model, tuning: AnimeTuning(model.settings), close: close) } } label: { Label(tr("Tune anime"), systemImage: "slider.horizontal.3") }
            .buttonStyle(OnArtButton())
    }
}

/// Which anime the profile wants more of, and which none of (anime-genre-picker.tsx).
struct TuneAnime: View {
    let model: AppModel
    @State var tuning: AnimeTuning
    let close: () -> Void
    @State private var at: Int?
    @FocusState private var focused: Bool

    private static let art = [
        1: "attack-on-titan-551eb271053e8", 2: "hunter-x-hunter-2011-61d34c13e5bc6", 4: "spy-x-family-679872d27d81e", 8: "violet-evergarden-5a926cb105c69",
        10: "frieren-beyond-journeys-end-651b2c7b0eecb", 24: "cowboy-bebop-51322407067f9", 22: "your-name-5845e4f97e1b1", 36: "laid-back-camp-6528cfaede29d",
        37: "bleach-thousand-year-blood-war-6212a47d81e0d", 7: "monster-56af5105558dc", 40: "death-note-52ef42c02c464", 14: "tokyo-ghoul-606328ac1e044",
        41: "psycho-pass-53db3233c7256", 18: "neon-genesis-evangelion-5191ddf7b5d95", 30: "haikyuu-5fae8651d2f9f", 19: "bocchi-the-rock-63b695bd6e991",
    ]
    static let names = [trKey("Action"), trKey("Adventure"), trKey("Comedy"), trKey("Drama"), trKey("Fantasy"), trKey("Sci-Fi"), trKey("Romance"), trKey("Slice of Life"), trKey("Supernatural"),
                        trKey("Mystery"), trKey("Psychological"), trKey("Horror"), trKey("Thriller"), trKey("Mecha"), trKey("Sports"), trKey("Music"),
                        trKey("Chinese (Donghua)"), trKey("Korean (Aeni)"), trKey("Taiwanese")]
    private static let columns = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DialogText(title: tr("Shape your anime feed."), text: tr("Steer your Top Picks and hero toward what you love, and hide what you don't."))
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 22) {
                    part(tr("Genres you want more of")) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: Self.columns), spacing: 10) {
                            ForEach(Array(AnimeTuning.genres.enumerated()), id: \.element.id) { i, g in tile(i, g.id, g.name) }
                        }
                    }
                    .focusable().focusEffectDisabled().focused($focused)
                    .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { step($0.key) }
                    .onKeyPress(.space) { if let at { toggle(at) }; return .handled }
                    part(tr("Hide from your picks")) {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                ForEach(AnimeTuning.origins, id: \.code) { o in
                                    let on = tuning.hiddenOrigins.contains(o.code)
                                    Button { withAnimation(Motion.quick) { tuning.toggle(origin: o.code) } } label: { Label(Words.current.text(o.name), systemImage: on ? "eye.slash" : "eye") }
                                        .buttonStyle(PillButton(on: on)).accessibilityAddTraits(on ? .isSelected : [])
                                }
                            }
                            Toggle(tr("Hide anime I've already watched"), isOn: $tuning.hideWatched).toggleStyle(.checkbox).font(.system(size: 13))
                        }
                    }
                }
                .padding(2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 440)
            HStack(spacing: 14) {
                if !tuning.genres.isEmpty { Button(tr("Clear all")) { withAnimation(Motion.quick) { tuning.genres = [] } }.buttonStyle(QuietButtonStyle()).transition(.opacity) }
                Spacer()
                Text(tuning.genres.isEmpty ? tr("None yet") : tr("{count} selected", ["count": tuning.genres.count])).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(tr("Done"), action: save).buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
            }
        }
        .frame(minWidth: 460, idealWidth: 660, maxWidth: 660)
        .task { try? await Task.sleep(for: .milliseconds(120)); focused = true }
    }

    private func part<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
            content()
        }
    }

    private func tile(_ i: Int, _ id: Int, _ name: String) -> some View {
        let on = tuning.genres.contains(id), lit = focused && at == i
        return Button { at = i; toggle(i) } label: {
            GeometryReader { g in
                ZStack(alignment: .bottomLeading) {
                    Theme.canvas
                    if let a = Self.art[id] {
                        RemoteImage("https://assets.fanart.tv/fanart/\(a).jpg", width: g.size.width, height: g.size.height).frame(width: g.size.width, height: g.size.height).clipped()
                            .saturation(on ? 1 : 0.35).opacity(on ? 0.9 : lit ? 0.55 : 0.4)
                    }
                    LinearGradient(colors: [.black.opacity(0.8), .clear], startPoint: .bottom, endPoint: .center)
                    HStack(spacing: 6) {
                        Text(Words.current.text(name)).font(.system(size: 13, weight: on ? .semibold : .medium)).foregroundStyle(on ? Theme.ink : Theme.inkMuted).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.ink).transition(.scale.combined(with: .opacity)) }
                    }
                    .padding(10)
                }
            }
            .aspectRatio(16 / 10, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 10))
            .lift(lit, width: 150)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Words.current.text(name)).accessibilityAddTraits(on ? .isSelected : [])
        .animation(Motion.quick, value: on)
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
    }

    private func toggle(_ i: Int) { withAnimation(Motion.quick) { tuning.toggle(genre: AnimeTuning.genres[i].id) } }

    private func step(_ k: KeyEquivalent) -> KeyPress.Result {
        guard let now = at else { at = 0; return .handled }
        let back = Words.current.language == "ar" ? 1 : -1
        let by = switch k { case .leftArrow: back; case .rightArrow: -back; case .upArrow: -Self.columns; default: Self.columns }
        let to = now + by
        guard AnimeTuning.genres.indices.contains(to) else { return .ignored }
        at = to
        return .handled
    }

    private func save() {
        model.change(Dictionary(uniqueKeysWithValues: tuning.changes(now: Int(Date().timeIntervalSince1970 * 1000)).map { ($0.0, Optional($0.1)) }))
        close()
        guard let b = model.browse else { return }
        b.picks.load(model, hero: b.feed(.anime).hero)
    }
}
