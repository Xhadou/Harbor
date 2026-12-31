import HarborKit
import HarborPlayer
import SwiftUI

/// What stands before the film or in its place: on its way, slow, or not to be had.
struct PlayerCover: View {
    let model: PlayerModel
    let app: AppModel
    /// It is still opening, though the film runs.
    @State private var opening = true
    @State private var opens: CFTimeInterval?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let failed = model.failure != nil, waits = model.awaitingFrame && !failed
        ZStack {
            if let f = model.failure { FilmFailed(model: model, app: app, failure: f).transition(.opacity) }
            else if waits || opening {
                Coming(model: model, opens: opens)
                    .allowsHitTesting(waits).accessibilityHidden(!waits || model.prompt != nil)
                    // Once it has opened there is nothing left of it to fade.
                    .transition(opens == nil ? .opacity : .asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .onChange(of: waits, initial: true) { _, waits in
            guard !waits else { opens = nil; opening = true; return }
            guard opening else { return }
            // With less movement it only fades, and before the page has come up there is nothing to open.
            if failed || reduceMotion || !FilmKeeper.shared.filmSeen { opening = false } else { opens = CACurrentMediaTime() }
        }
        .task(id: opens) {
            guard opens != nil, (try? await Task.sleep(for: .seconds(LoafOpening.length))) != nil else { return }
            opening = false
        }
        .animation(Motion.quick, value: waits || opening)
    }
}

/// The title's picture out of focus, behind the loader and what is said when a film can't be had.
private struct FilmBackdrop: View {
    /// The first of them that can be had.
    let art: [String]
    @State private var picture: CGImage?

    static func art(_ r: PlaybackRequest) -> [String] { [r.episode?.thumbnail, r.title.backdrop].compactMap { $0 } }
    @MainActor static var pixels: Int { ImageCache.bucket(960) }

    var body: some View {
        ZStack {
            Color.black
            if let picture = picture ?? FarPicture.cached(art.first) {
                Color.clear.overlay { Image(decorative: picture, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fill) }.clipped().opacity(0.4).transition(.opacity)
            }
            LinearGradient(colors: [.black.opacity(0.65), .black.opacity(0.55), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
        }
        .task(id: art) {
            if picture == nil, let here = FarPicture.cached(art.first) { picture = here; return }
            for a in art { if let far = await FarPicture.of(a, pixels: Self.pixels) { withAnimation(Motion.quick) { picture = far }; return } }
        }
    }
}

/// While the film is on its way: the cat on its bar with one line under it, and the title in the corner. Two halves
/// that meet at the bar, and open there into the film (the Mac's FilmStage).
private struct Coming: View {
    let model: PlayerModel
    let opens: CFTimeInterval?
    @State private var coat: LoafCoat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Where things are on a screen of this size.
    struct Places {
        let seam, cat: CGFloat

        init(_ size: CGSize) {
            seam = (size.height * 0.56).rounded()
            cat = min(max(size.height * 0.6, 200), 420, max(size.width - 80, 0)).rounded()
        }
    }

    private var stuck: Bool { model.pill == .failed }
    private var slow: Bool { stuck || model.pill == .stalled }
    private var says: String {
        slow ? stuck ? tr("Stream failed to load") : tr("Stream is taking a while") : model.gaveWay > 0 ? tr("Trying source {n}", ["n": model.gaveWay + 1]) : LoafWords.loafing
    }
    /// Nothing is on its way while something is asked.
    private var quiet: Double { model.prompt == nil ? 1 : 0 }

    var body: some View {
        let art = FilmBackdrop.art(model.request)
        GeometryReader { g in
            let at = Places(g.size)
            VStack(spacing: 0) {
                // It lies over the lower half, whose edge the cat hangs over.
                LoafHalf(away: -(at.seam + g.size.height * 0.12), opens: opens) { upper(at, g.size, art) }.frame(height: at.seam).zIndex(1)
                LoafHalf(away: g.size.height * 1.02 - at.seam, opens: opens) { lower(at, g.size, art) }
            }
        }
        .ignoresSafeArea()
        .contentShape(.rect)
        .animation(Motion.quick, value: model.prompt).animation(Motion.quick, value: slow)
        .accessibilityElement(children: .contain)
        .task(id: art) {
            for a in art { if let read = await FilmLight.read(a, pixels: FilmBackdrop.pixels) { coat = read; return } }
        }
    }

    private func upper(_ at: Places, _ size: CGSize, _ art: [String]) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            LoafCat(coat: coat ?? FilmLight.coat(art.first) ?? .silver, moves: !stuck && !reduceMotion && model.prompt == nil, opens: opens)
                .frame(width: at.cat, height: at.cat / LoafCat.shape)
                .accessibilityHidden(true)
        }
        // The cat's belly is on the bar, not on its middle.
        .padding(.bottom, 1)
        .frame(width: size.width, height: at.seam)
        // Behind the cat, whose chin hangs over it.
        .background(alignment: .bottom) { LoafEdge(bar: at.cat, opens: opens).frame(height: LoafOpening.thin) }
        .overlay(alignment: .bottom) {
            LoafBar(runs: !stuck).frame(width: at.cat, height: 3).offset(y: 1.5)
                .opacity(opens == nil ? 1 : 0).animation(.easeOut(duration: 0.15), value: opens == nil)
        }
        .opacity(quiet)
        .background { FilmBackdrop(art: art).frame(width: size.width, height: size.height).frame(height: at.seam, alignment: .top).clipped() }
        .overlay(alignment: .topLeading) { RoundButton("xmark", tr("Close")) { model.askToLeave() }.padding(.leading, BarsRoom.side).padding(.top, BarsRoom.top) }
    }

    private func lower(_ at: Places, _ size: CGSize, _ art: [String]) -> some View {
        VStack(spacing: 0) {
            LoafWords(says).multilineTextAlignment(.center).padding(.top, 20).padding(.horizontal, BarsRoom.side)
            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height - at.seam)
        .overlay(alignment: .bottomLeading) { FilmName(model: model, alone: true).frame(maxWidth: size.width * 0.5, alignment: .leading).padding(.leading, BarsRoom.side).padding(.bottom, 24) }
        .overlay(alignment: .bottomTrailing) {
            if slow {
                Button(tr("Choose another source")) { model.pickAnother() }.buttonStyle(.glass).controlSize(.large)
                    .padding(.trailing, BarsRoom.side).padding(.bottom, 28).transition(.opacity)
            }
        }
        .opacity(quiet)
        .background { FilmBackdrop(art: art).frame(width: size.width, height: size.height).frame(height: size.height - at.seam, alignment: .bottom).clipped() }
        .overlay(alignment: .top) { LoafEdge(bar: at.cat, opens: opens).frame(height: LoafOpening.thin) }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct FilmFailed: View {
    let model: PlayerModel
    let app: AppModel
    let failure: SourceError

    /// The film would come from other viewers, and only a debrid service can fetch it for a phone.
    private var wantsService: Bool { failure.detail == tr(PickTrouble.key("no-debrid-configured")) }

    var body: some View {
        ZStack {
            FilmBackdrop(art: FilmBackdrop.art(model.request)).ignoresSafeArea()
            VStack(spacing: 10) {
                Text(failure.title).font(.title2.bold())
                Text(failure.detail).font(.body).foregroundStyle(Theme.inkMuted).frame(maxWidth: 480)
                HStack(spacing: 12) {
                    if wantsService, app.active?.kid != true { Button(tr("Open settings"), action: settings).buttonStyle(.glass) } else { Button(tr("Retry")) { model.retry() }.buttonStyle(.glass) }
                    if model.request.hasOthers { MainButton(tr("Choose another source"), wide: false) { model.chooseSource() } }
                }
                .controlSize(.large).padding(.top, 16)
            }
            .multilineTextAlignment(.center).padding(.horizontal, 80).padding(.vertical, 24)
        }
        .contentShape(.rect)
        .overlay(alignment: .topLeading) { RoundButton("xmark", tr("Close")) { model.askToLeave() }.padding(.leading, BarsRoom.side).padding(.top, BarsRoom.top) }
        .environment(\.layoutDirection, PanelWords.direction)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func settings() {
        model.close()
        Task { while FilmKeeper.shared.pageUp { try? await Task.sleep(for: .milliseconds(40)) }; Way.shared.settings = .init(page: "streaming") }
    }
}

// MARK: Over the running film

/// Skip intro, its way back, and the episode that follows, over the line at the right.
struct PlayerPills: View {
    let model: PlayerModel
    let app: AppModel
    /// The foot of the controls while they are up.
    let over: BarsFoot?
    /// In its row, beside the buttons there: over it there is no room (BarsRoom).
    let inRow: Bool
    /// How tall they are over it, and how wide they are now.
    @Binding var size: CGSize
    @State private var height: CGFloat = 0
    @State private var seen = CGSize.zero
    @ScaledMetric(relativeTo: .headline) private var line = 22.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let hidden = model.panel != nil || model.prompt != nil || model.end.on || model.awaitingFrame || model.failure != nil
        let slide = AnyTransition.opacity.combined(with: reduceMotion ? .identity : .offset(x: 20))
        let raised = over != nil, foot = over.map { inRow ? $0.row : $0.height + BarsRoom.gap } ?? 30, card = model.upNextLeftMs != nil && model.upcoming != nil
        let all = hidden ? [] : [model.activeSkip != nil ? line + 28 : 0, model.undo != nil ? line + 28 : 0, card ? max(70, line * 2.8) + 20 : 0].filter { $0 > 0 }
        // Reckoned, not measured: where they stand depends on it, and in the row they are lower.
        let tall = all.reduce(0, +) + 12 * CGFloat(max(0, all.count - 1))
        (inRow ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .trailing, spacing: 12))) {
            if !hidden {
                if let s = model.activeSkip { skip(s).transition(slide) }
                if model.undo != nil { Button(tr("Undo skip"), systemImage: "arrow.uturn.backward") { model.undoSkip() }.buttonStyle(.glass).controlSize(.large).transition(slide) }
                if let left = model.upNextLeftMs, let next = model.upcoming { UpNext(model: model, app: app, next: next, left: left, beside: raised, inRow: inRow).transition(slide) }
            }
        }
        .font(.headline)
        // As low as the buttons beside them.
        .dynamicTypeSize(...(inRow ? DynamicTypeSize.large : .xxxLarge))
        .onGeometryChange(for: CGSize.self, of: \.size) { seen = $0 }
        .padding(.trailing, BarsRoom.side + (inRow ? (over?.buttons ?? 0) + 12 : 0)).padding(.bottom, foot)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: [model.activeSkip != nil, model.undo != nil, model.upNextLeftMs != nil, hidden, raised, inRow])
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        .onChange(of: all.isEmpty ? .zero : CGSize(width: seen.width, height: tall), initial: true) { size = $1 }
        // The card is as wide as half the screen, and subtitles stand where it is; over the controls the narrow ones reach them too.
        .onChange(of: height == 0 || all.isEmpty || inRow ? 0 : raised ? (foot + max(tall, seen.height) + BarsRoom.gap) / height : model.upNextLeftMs != nil ? 128 / height : 0, initial: true) { model.cardShare = $1 }
    }

    private func skip(_ s: SkipSegment) -> some View {
        Button { Touch.light(); model.skipNow() } label: {
            Label(s.kind == .intro ? tr("Skip Intro") : s.kind == .recap ? tr("Skip Recap") : tr("Skip Credits"), systemImage: "forward.fill").padding(.horizontal, 6)
        }
        .buttonStyle(.glass).controlSize(.large)
    }
}

private struct UpNext: View {
    let model: PlayerModel
    let app: AppModel
    let next: PlayerModel.Upcoming
    let left: Int
    /// The controls are up: without its picture it has room beside the buttons in the middle.
    let beside: Bool
    /// In the row of those at the foot: no higher than they are.
    let inRow: Bool

    var body: some View {
        let v = next.video, mask = v == nil ? AppModel.Mask() : app.mask(watched: false, next: true), counts = left > 0 && model.plan?.countdownMs != nil
        HStack(spacing: 4) {
            Button { model.playNext() } label: {
                HStack(spacing: 14) {
                    if beside { if model.startingNext { ProgressView().tint(.white) } } else { picture(v, blurred: mask.still).transition(.opacity) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(counts ? tr("Up next in {s}s", ["s": Int((Double(left) / 1000).rounded(.up))]) : tr("Up Next")).font(.footnote.weight(.medium).monospacedDigit()).foregroundStyle(Theme.inkMuted)
                        Text(v.map { tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) + (mask.title ? "" : " · \($0.label)") } ?? next.title.name).font(.subheadline.weight(.semibold)).lineLimit(inRow ? 1 : 2).multilineTextAlignment(.leading)
                    }
                    .frame(width: beside ? 146 : 170, alignment: .leading).padding(.leading, beside ? 6 : 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button { model.startingNext ? model.cancelStart() : model.dismissUpNext() } label: { Image(systemName: "xmark").font(.subheadline.weight(.bold)).foregroundStyle(Theme.inkMuted).frame(width: 44, height: inRow ? 50 : 70).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel(tr("Cancel autoplay"))
        }
        .padding(.leading, 10).padding(.vertical, inRow ? 0 : 10).glassEffect(.regular.tint(.black.opacity(0.3)), in: .rect(cornerRadius: 22))
    }

    private func picture(_ v: Video?, blurred: Bool) -> some View {
        Art(url: v?.thumbnail ?? next.title.backdrop, side: 140).blur(radius: blurred ? 14 : 0).frame(width: 124, height: 70)
            .overlay { if model.startingNext { Color.black.opacity(0.5); ProgressView().tint(.white) } else { Image(systemName: "play.fill").font(.title3).shadow(radius: 6) } }
            .clipShape(.rect(cornerRadius: 12))
    }
}

/// "+20" beside the side that was tapped.
struct SkipSign: View {
    let skipped: PlayerStage.Skipped
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: skipped.forward ? "forward.fill" : "backward.fill").font(.title2)
            Text((skipped.forward ? "+" : "−") + "\(skipped.seconds)").font(.title3.bold().monospacedDigit()).contentTransition(.numericText(value: Double(skipped.seconds)))
        }
        .frame(width: 104, height: 104).background(.black.opacity(0.32), in: .circle).padding(.horizontal, 104)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: skipped.forward ? .trailing : .leading)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// How fast it runs for as long as the finger stays.
struct FastSign: View {
    let model: PlayerModel
    var body: some View {
        Label(speedText(model.tools.held ?? 2), systemImage: "forward.fill").font(.headline).padding(.horizontal, 16).padding(.vertical, 9).glassEffect(.regular, in: .capsule)
            .padding(.top, 24).frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
    }
}

/// What the player says for a moment. Only its words for a phone: what a button did is seen.
struct PlayerWords: View {
    let model: PlayerModel
    var body: some View {
        ZStack {
            if let t = model.tools.toast {
                Text(t).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: 520)
                    .fixedSize(horizontal: false, vertical: true).glassEffect(.regular.tint(.black.opacity(0.3)), in: .rect(cornerRadius: 22)).transition(.opacity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .environment(\.layoutDirection, PanelWords.direction)
        // Below the controls while they are up, beside an open panel too.
        .padding(.top, model.controlsShown && !model.awaitingFrame ? 84 : 24).padding(.leading, 60).padding(.trailing, model.panel == nil ? 60 : PlayerPanel.width + 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(Motion.quick, value: model.controlsShown)
        .onChange(of: model.tools.toast) { _, t in if let t { System.announce(t) } }
    }
}

// MARK: Questions and the end

/// Go on where it was left, still there, or over the mobile network all the same?
struct PlayerAsk: View {
    let model: PlayerModel
    let prompt: PlayerPrompt

    var body: some View {
        let r = model.request
        ZStack {
            Color.black.opacity(0.7).contentShape(.rect)
            VStack(spacing: 8) {
                Text(prompt == .mobile ? tr("Your mobile data limit is reached") : asks ? tr("Still watching?") : tr("Pick up where you left off")).font(.title2.bold())
                Text(asks ? r.title.name + (model.upcoming?.video.map { " · " + tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) } ?? "") : r.title.name).font(.body).foregroundStyle(Theme.inkMuted).lineLimit(2)
                HStack(spacing: 12) {
                    TimelineView(.periodic(from: .now, by: 1)) { t in Button(other(t.date)) { model.answer(false) }.buttonStyle(.glass).monospacedDigit() }
                    MainButton(first, wide: false) { model.answer(true) }
                }
                .controlSize(.large).padding(.top, 18)
            }
            .multilineTextAlignment(.center).padding(.horizontal, 80)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityAddTraits(.isModal)
    }

    private var asks: Bool { if case .stillWatching = prompt { true } else { false } }
    private var first: String {
        switch prompt { case .resume(let ms): model.resumeWords(ms); case .stillWatching: tr("Keep watching"); case .mobile: tr("Play anyway") }
    }
    private func other(_ now: Date) -> String {
        switch prompt {
        case .resume: tr("Start Over")
        case .stillWatching(let until): tr("Stop ({n})", ["n": max(0, Int(until.timeIntervalSince(now).rounded(.up)))])
        case .mobile: tr("common.cancel")
        }
    }
}

/// "More like this", once nothing follows by itself.
struct PlayerEnd: View {
    let model: PlayerModel
    let app: AppModel

    var body: some View {
        let end = model.end
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: .black.opacity(end.mode == .full ? 0.9 : 0.35), location: 0), .init(color: .black.opacity(0.92), location: 0.55)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                .contentShape(.rect).onTapGesture { end.touch() }
            VStack(alignment: .leading, spacing: 14) {
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline) {
                    Text(tr("More like this")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let n = end.left { Text(verbatim: "\(n)").font(.headline.monospacedDigit()).foregroundStyle(Theme.inkMuted).contentTransition(.numericText()).accessibilityHidden(true) }
                }
                .padding(.horizontal, 60)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(end.items, id: \.id) { t in
                            Button { end.info(t, model) } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Art(url: t.backdrop ?? t.poster, side: 240, without: t.name).frame(width: 224, height: 126).clipShape(.rect(cornerRadius: Theme.card))
                                    Text(t.name).font(.subheadline.weight(.medium)).lineLimit(1).frame(width: 224, alignment: .leading)
                                }
                            }
                            .buttonStyle(.sinks).accessibilityLabel(t.name)
                        }
                    }
                    .padding(.horizontal, 60)
                }
                .scrollIndicators(.hidden).frame(height: 164)
                .onScrollPhaseChange { _, p in if p == .interacting { end.touch() } }
            }
            .padding(.bottom, 26)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    RoundButton("xmark", tr("Close")) { end.close(model) }
                    if end.mode != .full { Button(tr("Return to playback")) { end.dismiss(model) }.buttonStyle(.glass).controlSize(.large) }
                }
            }
            .padding(.leading, 60).padding(.top, 20)
        }
        .animation(Motion.quick, value: end.left)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}
