import HarborKit
import HarborPlayer
import SwiftUI

/// Where the parts of "More like this" stand in a window of a size.
struct EndPlaces {
    let size: CGSize
    let edge: CGFloat, gap: CGFloat, foot: CGFloat, between: CGFloat
    let perPage: Int
    let card: CGFloat
    /// The film while it goes on in its corner; once it is over its poster stands in the same strip.
    let film: CGSize

    init(_ s: CGSize) {
        size = s
        let scale = min(max(s.width / 1920, 0.85), 1.6), tight = s.width < 900 || s.height < 620
        edge = tight ? 24 : (38 * scale).rounded()
        gap = Theme.rowGap
        foot = tight ? 22 : 44
        between = tight ? 16 : 30
        let room = s.width - edge * 2, least = 280 * scale
        perPage = max(3, min(6, Int((room + gap) / (least + gap))))
        // Seldom more than a third of the height, in a wide and low window.
        card = min(((room - gap * CGFloat(perPage - 1)) / CGFloat(perPage)).rounded(.down), (s.height * 0.32 * 16 / 9).rounded())
        let w = min(min(max(s.width * 0.18, 340), 560), s.width * 0.34, s.height * 0.27 * 16 / 9)
        film = CGSize(width: w.rounded(), height: (w * 9 / 16).rounded())
    }

    func film(lit: Bool) -> CGRect {
        let more: CGFloat = lit ? 9 : 0
        return CGRect(x: edge, y: size.height - foot - film.height, width: film.width, height: film.height).insetBy(dx: -more, dy: -more * 9 / 16)
    }
}

/// The film's own place: the window, or its corner of this screen.
struct FilmPlace: ViewModifier {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let end = model.end, small = end.mode == .shrink
        GeometryReader { g in
            let r = small ? EndPlaces(g.size).film(lit: end.zone == .film && !reduceMotion) : CGRect(origin: .zero, size: g.size)
            ZStack {
                if small { RoundedRectangle(cornerRadius: 14).fill(.black).shadow(color: .black.opacity(0.6), radius: 22, y: 14).transition(.opacity) }
                content
            }
            .frame(width: r.width, height: r.height)
            .position(x: r.midX, y: r.midY)
            // With less movement it doesn't travel: it is in its new place at once, and comes up there.
            .transaction(value: small) { if reduceMotion { $0.animation = nil } }
            .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion && small) { v, o in v.opacity(o) } keyframes: { _ in MoveKeyframe(0); LinearKeyframe(1, duration: 0.3) }
            .opacity(end.mode == .full ? 0 : 1)
        }
        .onChange(of: small) { _, on in model.player.round(on ? 14 : 0) }
    }
}

/// Behind the film: the focused title's own picture.
struct EndBackdrop: View {
    let model: PlayerModel

    var body: some View {
        let end = model.end, art = end.title.flatMap(EndArt.page) ?? EndArt.page(model.request.title)
        ZStack {
            Theme.canvas
            GeometryReader { g in
                ZStack {
                    if let art { Backdrop(url: art).id(art).transition(.opacity) }
                }
                .frame(width: g.size.width, height: g.size.height).clipped()
                .animation(.easeOut(duration: 0.45), value: art)
            }
            .opacity(0.6)
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.55), location: 0), .init(color: Theme.canvas.opacity(0.3), location: 0.3), .init(color: Theme.canvas.opacity(0.92), location: 0.8), .init(color: Theme.canvas, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [Theme.canvas.opacity(0.88), .clear], startPoint: .leading, endPoint: .init(x: 0.62, y: 0.5))
        }
    }

    private struct Backdrop: View {
        let url: String
        @State private var image: CGImage?
        var body: some View {
            ZStack {
                if let image = image ?? ImageCache.shared.cached(url, pixels: EndArt.wide) {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
                }
            }
            .task { let got = await ImageCache.shared.image(url, pixels: EndArt.wide); if !Task.isCancelled { withAnimation(.easeOut(duration: 0.45)) { image = got } } }
        }
    }
}

/// "More like this" itself (end-screen.tsx): the focused title in words, the row, and under it the film
/// that goes on or has just ended.
struct EndScreen: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var end: EndDesk { model.end }

    var body: some View {
        GeometryReader { g in
            let p = EndPlaces(g.size)
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                if let t = end.title {
                    EndWords(model: model, card: t).id(t.id).transition(.opacity)
                        .frame(maxWidth: min(g.size.width - p.edge * 2, 640), alignment: .leading)
                        .padding(.bottom, p.between)
                }
                heading(p).padding(.bottom, 10)
                row(p).padding(.bottom, p.between)
                foot(p).frame(height: p.film.height)
            }
            .padding(.horizontal, p.edge).padding(.bottom, p.foot).padding(.top, 34)
            .frame(width: g.size.width, height: g.size.height, alignment: .bottomLeading)
        }
        .foregroundStyle(Theme.ink)
        .contentShape(Rectangle())
        // The picture under it is not to be clicked through.
        .onTapGesture {}
        .accessibilityElement(children: .contain)
        .accessibilityLabel(heading)
        .accessibilityAddTraits(.isModal)
    }

    private var heading: String { model.kid ? tr("More to explore") : tr("More like this") }

    private func heading(_ p: EndPlaces) -> some View {
        let pages = max(1, (end.items.count + p.perPage - 1) / p.perPage), page = end.focused / p.perPage
        return HStack(spacing: 8) {
            Text(heading).font(Typeface.heading)
            Spacer()
            if pages > 1 {
                Text("\(page + 1) / \(pages)").font(Typeface.small.monospacedDigit()).foregroundStyle(Theme.inkMuted).padding(.trailing, 4)
                turn("chevron.left", tr("Previous page"), page > 0) { end.focus((page - 1) * p.perPage, model) }
                turn("chevron.right", tr("Next page"), page < pages - 1) { end.focus((page + 1) * p.perPage, model) }
            }
        }
    }

    private func turn(_ icon: String, _ label: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: icon).font(.system(size: 12, weight: .bold)).flipsForRightToLeftLayoutDirection(true) }
            .buttonStyle(BarButton(size: 28)).disabled(!on).opacity(on ? 1 : 0.3).help(label).accessibilityLabel(label)
    }

    /// Whole cards only: a page of them is as wide as the window.
    private func row(_ p: EndPlaces) -> some View {
        let page = end.focused / p.perPage, first = page * p.perPage
        return ZStack(alignment: .topLeading) {
            HStack(alignment: .top, spacing: p.gap) {
                ForEach(Array(end.items.enumerated().dropFirst(first).prefix(p.perPage)), id: \.element.id) { i, t in
                    EndCard(title: t, width: p.card, lit: i == end.focused && end.zone == .cards, picked: i == end.focused) { end.focus(i, model); end.play(t, model) }
                        .onContinuousHover { phase in if case .active = phase, end.pointerMoved, i != end.focused || end.zone != .cards { end.focus(i, model) } }
                }
            }
            .id(page)
            .transition(.opacity)
        }
        .animation(Motion.pick(.easeOut(duration: 0.3), reduce: reduceMotion), value: page)
    }

    // MARK: The foot

    private func foot(_ p: EndPlaces) -> some View {
        HStack(alignment: .bottom, spacing: 18) {
            ZStack(alignment: .bottomLeading) {
                if end.mode == .shrink {
                    EndFilm(model: model).frame(width: p.film.width, height: p.film.height)
                        .scaleEffect(p.film(lit: end.zone == .film && !reduceMotion).width / p.film.width).transition(.opacity)
                } else {
                    RemoteImage(model.request.title.poster, width: p.film.height * 2 / 3, height: p.film.height)
                        .frame(width: (p.film.height * 2 / 3).rounded(), height: p.film.height)
                        .background(Theme.elevated).clipShape(.rect(cornerRadius: 8)).shadow(color: .black.opacity(0.5), radius: 14, y: 8).transition(.opacity)
                }
            }
            EndNow(model: model).padding(.bottom, 4)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 12) {
                if let left = end.left { EndCount(left: left, of: end.total, plays: model.appModel?.setting("endScreenOnZero")?.text == "play").transition(.opacity) }
                HStack(spacing: 10) {
                    if end.mode == .shrink { button(tr("Keep watching"), 0) { end.touch(); end.dismiss(model) } }
                    button(tr("Close"), end.mode == .shrink ? 1 : 0) { end.close(model) }
                }
            }
            .fixedSize()
        }
    }

    private func button(_ label: String, _ n: Int, _ press: @escaping () -> Void) -> some View {
        let lit = end.zone == .buttons && end.button == n
        return Button(label, action: press).buttonStyle(PillButton(large: true, lit: lit)).lift(lit, width: 220)
            .onContinuousHover { if case .active = $0 { end.point(.buttons, n) } }
    }
}

/// The focused title: name, score, what it is, and what to do with it.
private struct EndWords: View {
    let model: PlayerModel
    let card: TitleRef
    private var end: EndDesk { model.end }

    var body: some View {
        ViewThatFits(in: .vertical) {
            words(large: true, story: true)
            words(large: false, story: true)
            words(large: false, story: false)
        }
    }

    private func words(large: Bool, story: Bool) -> some View {
        let (title, score) = end.said(of: card)
        return VStack(alignment: .leading, spacing: large ? 8 : 5) {
            Text(title.name).font(.system(size: large ? 34 : 22, weight: .bold)).lineLimit(large ? 2 : 1).minimumScaleFactor(0.8)
            let line = [score, title.releaseInfo.map { String($0.prefix(4)) }, title.runtime, title.genres.isEmpty ? nil : title.genres.prefix(3).map(GenreNames.shown).joined(separator: ", ")]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            Text(line).font(.system(size: large ? 14 : 12.5, weight: .medium)).foregroundStyle(Theme.inkMuted).lineLimit(1)
            if story {
                let said = title.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                Text(said.isEmpty ? tr("No synopsis yet.") : said)
                    .font(.system(size: large ? 14 : 12.5)).foregroundStyle(said.isEmpty ? Theme.inkSubtle : Theme.ink.opacity(0.85)).lineSpacing(2).lineLimit(2)
            }
            HStack(spacing: 10) {
                Button { end.play(card, model) } label: { Label(tr("Play"), systemImage: "play.fill") }.buttonStyle(OnArtButton(primary: true)).lift(lit(0), width: 140)
                    .onContinuousHover { if case .active = $0 { end.point(.words, 0) } }
                Button { end.info(card, model) } label: { Label(tr("More info"), systemImage: "info.circle") }.buttonStyle(OnArtButton()).lift(lit(1), width: 160)
                    .onContinuousHover { if case .active = $0 { end.point(.words, 1) } }
            }
            .padding(.top, large ? 8 : 4)
        }
    }

    private func lit(_ n: Int) -> Bool { end.zone == .words && end.button == n }
}

private struct EndCard: View {
    let title: TitleRef
    let width: CGFloat
    let lit: Bool
    let picked: Bool
    let press: () -> Void

    var body: some View {
        let height = (width * 9 / 16).rounded()
        Button(action: press) {
            VStack(alignment: .leading, spacing: 8) {
                CardPicture(title.backdrop, width: width, height: height).frame(width: width, height: height).background(Theme.elevated)
                    .clipShape(.rect(cornerRadius: Theme.cardRadius)).lift(lit, width: width)
                Text(title.name).font(.system(size: width > 230 ? 14 : 12.5, weight: .medium)).lineLimit(1).foregroundStyle(picked ? Theme.ink : Theme.inkMuted)
                    .frame(width: width, alignment: .leading).belowLift(lit, width: width, height: height)
            }
            .opacity(picked ? 1 : 0.8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .zIndex(lit ? 1 : 0)
        .accessibilityLabel(title.name)
    }
}

/// "Closing in 12s", with the time as a ring that empties.
private struct EndCount: View {
    let left: Int
    let of: Int
    let plays: Bool

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(.white.opacity(0.16), lineWidth: 3)
                Circle().trim(from: 0, to: of > 0 ? Double(left) / Double(of) : 0).stroke(.white, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: left)
                Text("\(left)").font(.system(size: 13, weight: .bold).monospacedDigit())
            }
            .frame(width: 38, height: 38)
            Text(plays ? tr("Up next in {s}s", ["s": left]) : tr("Closing in {n}s", ["n": left])).font(.system(size: 14).monospacedDigit()).foregroundStyle(Theme.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The film that goes on in the corner, or the one just seen.
private struct EndNow: View {
    let model: PlayerModel

    var body: some View {
        let r = model.request, over = model.end.mode == .full, t = r.title
        let genres = (r.meta?.genres ?? t.genres).prefix(2).map(GenreNames.shown)
        VStack(alignment: .leading, spacing: 4) {
            Text(over ? tr("You just finished") : tr("Now playing")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkMuted)
            Text(t.name).font(.system(size: 18, weight: .bold)).lineLimit(2)
            let line = ([(r.meta?.releaseInfo ?? t.releaseInfo).map { String($0.prefix(4)) }].compactMap { $0 } + genres).filter { !$0.isEmpty }.joined(separator: " · ")
            if !line.isEmpty { Text(line).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).lineLimit(1) }
            if !over { EndLeft(model: model, score: (r.meta?.imdbRating ?? t.imdbRating).flatMap { $0.isEmpty ? nil : "IMDb \($0)" }) }
        }
        .contentTransition(.opacity)
    }
}

/// A view of its own, so that only this line is drawn again as the film goes on.
private struct EndLeft: View {
    let model: PlayerModel
    let score: String?
    var body: some View {
        let left = max(0, (model.state.duration ?? 0) - model.state.position)
        Text([tr("{time} left", ["time": clockText(left)]), score].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Theme.inkMuted).lineLimit(1)
    }
}

/// Over the film in its corner: a click puts it back, and what it needs most is on it.
private struct EndFilm: View {
    let model: PlayerModel
    private var end: EndDesk { model.end }

    var body: some View {
        ZStack(alignment: .bottom) {
            Button { end.touch(); end.dismiss(model) } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain).help(tr("Return to playback")).accessibilityLabel(tr("Return to playback"))
            HStack(spacing: 4) {
                Button { end.touch(); model.togglePause() } label: { Image(systemName: model.state.paused ? "play.fill" : "pause.fill").font(.system(size: 14, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
                    .buttonStyle(BarButton(size: 28)).accessibilityLabel(model.state.paused ? tr("Play") : tr("Pause"))
                EndBar(model: model)
                SmallVolume(model: model, used: { end.touch() })
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(.horizontal, 8).padding(.bottom, 6).padding(.top, 20)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false))
            .clipShape(.rect(bottomLeadingRadius: 14, bottomTrailingRadius: 14))
        }
        .foregroundStyle(.white)
        .onContinuousHover { if case .active = $0 { end.point(.film) } }
    }
}

private struct EndBar: View {
    let model: PlayerModel
    var body: some View {
        let d = model.state.duration ?? 0
        GeometryReader { g in
            Capsule().fill(.white.opacity(0.25))
            Capsule().fill(.white).frame(width: d > 0 ? g.size.width * min(1, max(0, model.state.position / d)) : 0)
        }
        .frame(height: 4).accessibilityHidden(true)
    }
}
