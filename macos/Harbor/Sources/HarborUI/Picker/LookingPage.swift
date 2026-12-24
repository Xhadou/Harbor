import HarborKit
import SwiftUI

// What stands in place of the list: Play looking for a source by itself, nothing that plays, and nobody to ask
// (auto-play-transition.tsx, auto-exhausted-modal.tsx, add-source-dialog.tsx).

extension SourcesRequest {
    var art: String? { episode?.thumbnail ?? title.backdrop }
    var episodeLine: String? { episode.map { tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) + " · \($0.label)" } }
}

/// Play looks for a source by itself. The player's loader comes over it and looks the same.
struct LookingPage: View {
    let request: SourcesRequest
    let desk: SourceDesk
    let cancel: () -> Void

    var body: some View {
        FilmStage(title: request.title, art: request.art, line: request.episodeLine, alive: true, cancel: (tr("Cancel"), cancel)) {
            VStack(spacing: 14) {
                LoadingBar(share: nil).frame(width: 300, height: 5)
                ZStack {
                    if let name = desk.awaited {
                        VStack(spacing: 6) {
                            Text(tr("Waiting for {name}…", ["name": name])).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                            Text(tr("Keeping the source you were watching.")).font(Typeface.small).foregroundStyle(.white.opacity(0.55))
                        }
                        .multilineTextAlignment(.center).transition(.opacity)
                    } else {
                        Text(tr("Connecting")).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.7)).transition(.opacity)
                    }
                }
                .frame(minHeight: 40, alignment: .top)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Everything was looked at and nothing plays.
struct ExhaustedPage: View {
    let title: TitleRef
    let art: String?
    /// The season and episode in short; empty for a film.
    let episode: String
    let tried: Int
    /// Whose server the last one was on.
    var last: String?
    /// Reporting opens the browser, which a child's profile never does.
    let kid: Bool
    let browse: () -> Void
    let back: () -> Void
    @State private var at = 0
    @FocusState private var focused: Bool

    private static let reasons = [trKey("A debrid key (TorBox, Real-Debrid, etc.) is missing or expired."), trKey("No stream addon is installed yet (Torrentio, MediaFusion, Comet)."),
                                  trKey("This title is too new and no source has it cached yet.")]

    var body: some View {
        ZStack {
            FilmBackdrop(art: art)
            ScrollView(.vertical) {
                VStack(spacing: 22) {
                    TitleArt(title: title, height: 96, font: .system(size: 38, weight: .bold)).frame(maxWidth: 420).padding(.bottom, 6)
                    Text(tr("We could not find a working stream")).font(.system(size: 24, weight: .semibold)).multilineTextAlignment(.center)
                    Text(tr("Harbor checked every available source for {title} and none of them played. The most common reasons:", ["title": title.name + episode]))
                        .font(.system(size: 14)).foregroundStyle(.white.opacity(0.7)).lineSpacing(3).multilineTextAlignment(.center).frame(maxWidth: 480)
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(Self.reasons, id: \.self) { r in
                            HStack(alignment: .firstTextBaseline, spacing: 10) { Circle().fill(.white.opacity(0.5)).frame(width: 4, height: 4).offset(y: -3); Text(tr(r)) }
                        }
                    }
                    .font(.system(size: 13.5)).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: 480)
                    if let last { Text("\(tr("Last source tried")) · \(last)").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 480) }
                    ViewThatFits(in: .horizontal) { HStack(spacing: 20) { buttons }; VStack(spacing: 14) { buttons } }.padding(.top, 12)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 40).padding(.vertical, 64)
                .frame(maxWidth: .infinity)
                .containerRelativeFrame(.vertical, alignment: .center) { h, _ in h }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.escape) { back(); return .handled }
        .onKeyPress(keys: [.leftArrow, .upArrow]) { _ in at = max(at - 1, 0); return .handled }
        .onKeyPress(keys: [.rightArrow, .downArrow]) { _ in at = min(at + 1, presses.count - 1); return .handled }
        .onKeyPress(.return) { presses[at](); return .handled }
    }

    private var presses: [() -> Void] { kid ? [browse, back] : [browse, report, back] }

    @ViewBuilder private var buttons: some View {
        FilmPill(tr("Browse streams manually"), prominent: true, action: browse).modifier(KeysHere(on: at == 0 && focused))
        if !kid { FilmPill(tr("Report a bug"), prominent: false, action: report).modifier(KeysHere(on: at == 1 && focused)) }
        FilmPill(tr("Back"), prominent: false, action: back).modifier(KeysHere(on: at == presses.count - 1 && focused))
    }

    private func report() {
        if let url = StreamReport(title: title.name + episode, id: title.id, tried: tried).url { NSWorkspace.shared.open(url) }
    }
}

private struct KeysHere: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { content.lift(on, width: 160) }
}

/// The first Play with nowhere to look: it asks for an addon and then carries on.
struct AddSourcePage: View {
    let model: AppModel
    let title: TitleRef
    let art: String?
    let back: () -> Void
    @State private var link = ""
    @State private var busy = false
    @State private var note: String?
    @FocusState private var page: Bool
    @FocusState private var field: Bool

    var body: some View {
        ZStack {
            FilmBackdrop(art: art)
            VStack(spacing: 26) {
                TitleArt(title: title, height: 96, font: .system(size: 38, weight: .bold)).frame(maxWidth: 420)
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("Add a streaming source")).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text("\(tr("Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.")) \(tr("You need one to play {title}.", ["title": title.name]))")
                            .font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineSpacing(2)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("Addon link")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkMuted)
                        HStack(spacing: 10) {
                            SettingField(placeholder: "https://…/manifest.json", text: $link, width: 400, focus: $field, submit: add)
                            Button(busy ? tr("Adding…") : tr("Add"), action: add).buttonStyle(.settingMain).disabled(busy || link.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        if let note { Text(note).font(.system(size: 13)).foregroundStyle(Theme.danger).transition(.opacity) }
                        Text(model.activeKey != nil ? tr("Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.")
                            : tr("Paste the link from an addon's page; a stremio:// link works too.")).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).lineSpacing(2)
                    }
                    HStack {
                        Button(tr("Browse addons")) { model.goTo(.addons) }.buttonStyle(.setting)
                        Spacer()
                        Button(tr("Cancel"), action: back).buttonStyle(.setting)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(24).frame(width: 472)
                .background(Theme.surface, in: .rect(cornerRadius: 22))
                .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
            }
            .padding(24)
        }
        .contentShape(Rectangle())
        .onTapGesture { page = true }
        .environment(\.settingsLeaveField, { page = true })
        // The keys begin on the page: a field isn't typed in before it is asked for.
        .focusable().focusEffectDisabled().focused($page)
        .onAppear { page = true }
        .onKeyPress(.escape) { back(); return .handled }
        .onKeyPress(keys: [.return, .downArrow]) { _ in field = true; return .handled }
    }

    private func add() {
        guard !busy, !link.isEmpty else { return }
        busy = true; note = nil
        Task {
            defer { busy = false }
            let (added, words) = await model.addSource(link)
            if added { link = "" }
            withAnimation(Motion.quick) { note = words }
        }
    }
}

extension AppModel {
    /// Installs the addon at `link`, however it was written. What to say: why it wasn't, or that it finds no streams.
    func addSource(_ link: String) async -> (added: Bool, words: String?) {
        guard let url = AddonManager.normalise(link) else { return (false, tr("Paste a stremio:// link or an https://…/manifest.json URL.")) }
        guard let a = await extras.addons.read(url) else { return (false, tr("Couldn't read that addon URL.")) }
        if center.shelf == nil { await readShelf() }
        guard await extras.addons.apply(a, managed: nil) != nil else { return (false, tr("Install failed.")) }
        return (true, Stremio.addonOf(a)?.has("stream") == true ? nil : tr("{name} was added, but it does not find streams. Add one that does.", ["name": AddonManager.nameOf(a)]))
    }

    /// Nobody to ask for a source: no addon that finds streams, and no service with a library.
    var findsNothing: Bool { !(addons + pluginAddons).contains(where: \.givesStreams) && extras.debrids.desk.services.isEmpty }
}
