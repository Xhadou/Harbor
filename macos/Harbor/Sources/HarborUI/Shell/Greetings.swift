import HarborKit
import SwiftUI

/// What a Mac is greeted with: setup on its first run, and a word from Harbor to everybody.
@MainActor
@Observable
final class GreetingDesk {
    @ObservationIgnored private unowned let app: AppModel
    private(set) var step: SetupStep?
    /// The one that is out now; seen or not.
    private(set) var news: Announcement?
    private(set) var showsNews = false
    @ObservationIgnored private var asked = false
    @ObservationIgnored let tips: Tips

    init(app: AppModel) {
        self.app = app
        tips = Tips(app.store)
    }

    /// A profile came in.
    func greet(_ p: Profile) {
        guard !p.kid else { return }
        if !tips.setUp, app.environment["HARBOR_DEV_OPEN"] == nil {
            withAnimation(Motion.open) { step = .language }
            Task { await guess(p) }
        }
        guard !asked else { return }
        asked = true
        Task {
            guard let n = await Announcement.fetch(app.outside, api: app.harbor.api), app.store.string(Announcement.seenKey) != n.id else { return }
            news = n
            guard n.everywhere else { return }
            try? await Task.sleep(for: .milliseconds(600))
            while step != nil || app.covered { try? await Task.sleep(for: .seconds(1)) }
            showNews()
        }
    }

    /// The Mac's own language and region, for an account nobody has set anything up in.
    private func guess(_ p: Profile) async {
        let known = FirstGuess(preferred: Locale.preferredLanguages, region: Locale.current.region?.identifier, regions: Region.all)
        guard !known.isEmpty, await app.vault.settings(app.primary?.syncId ?? p.syncId) == nil, await app.vault.settings(p.syncId) == nil else { return }
        for _ in 0..<40 where app.settings == nil { try? await Task.sleep(for: .milliseconds(100)) }
        guard step != nil, app.active?.syncId == p.syncId, app.settings != nil, app.setting("uiLanguage")?.text == "en", app.setting("region")?.text == "US" else { return }
        var changes: [String: JSON] = [:]
        if let r = known.region { changes["region"] = .string(r) }
        if let l = known.language {
            changes["uiLanguage"] = .string(l)
            // Titles and sound follow where the country speaks it; elsewhere only the titles do.
            let there = known.region.flatMap(Region.languages).flatMap { $0.app == l ? $0 : nil }
            changes["tmdbLanguage"] = .string(there?.titles ?? l)
            if let there {
                changes["preferredLanguages"] = [.string(there.audio), "English"]
                changes["preferredAudioLangs"] = [.string(there.audio), "English"]
                changes["preferredSubLangs"] = [.string(there.subtitles), "English"]
            }
        }
        withAnimation(Motion.quick) { app.change(changes) }
    }

    var isUp: Bool { step != nil || showsNews }

    func showNews() { withAnimation(Motion.open) { showsNews = true } }

    func closeNews() {
        if let n = news { app.store.set(n.id, for: Announcement.seenKey) }
        withAnimation(Motion.close) { showsNews = false; news = nil }
    }

    func go(_ s: SetupStep) { withAnimation(Motion.open) { step = s } }

    func finish(then: @escaping () -> Void = {}) {
        tips.finishSetup()
        withAnimation(Motion.close) { step = nil }
        then()
    }

    func leave() { step = nil; showsNews = false }
}

struct Greetings: View {
    let model: AppModel
    let desk: GreetingDesk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if desk.step != nil || desk.showsNews { Rectangle().fill(Theme.canvas.opacity(0.8)).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { if desk.step == nil { desk.closeNews() } }.transition(.opacity) }
            if let s = desk.step { SetupCard(model: model, desk: desk, step: s).transition(card) }
            else if desk.showsNews, let n = desk.news { NewsCard(news: n, close: desk.closeNews).transition(card) }
        }
    }

    private var card: AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)) }
}

// MARK: Setup

private struct SetupCard: View {
    let model: AppModel
    let desk: GreetingDesk
    let step: SetupStep
    @State private var forward = true
    @State private var link = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var first: Bool

    private var signedIn: Bool { model.activeKey != nil }
    private var sources: [Addon] { model.addons.filter { $0.has("stream") } }

    var body: some View {
        let next = step.forward(signedIn: signedIn, sources: sources.count), i = SetupStep.allCases.firstIndex(of: step) ?? 0
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                page.id(step).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: step == .done ? .leading : .topLeading)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: forward ? 40 : -40)), removal: .opacity.combined(with: .offset(x: forward ? -40 : 40))))
            }
            .padding(.horizontal, 36).padding(.top, 34)
            HStack(spacing: 10) {
                HStack(spacing: 7) { ForEach(SetupStep.allCases, id: \.self) { s in Circle().fill(Theme.ink.opacity(s == step ? 1 : 0.22)).frame(width: 6, height: 6) } }
                    .accessibilityElement(children: .ignore).accessibilityLabel(tr("Step {n}", ["n": i + 1]))
                Spacer()
                if i > 0 { Button(tr("Back")) { go(SetupStep.allCases[i - 1], false) }.buttonStyle(.setting) }
                Group {
                    if next == .skip { Button(tr("Skip")) { ahead(i) }.buttonStyle(.setting) }
                    else { Button(next == .finish ? tr("Enter Harbor") : tr("Continue")) { ahead(i) }.buttonStyle(.settingMain).keyboardShortcut(.defaultAction) }
                }
            }
            .padding(.horizontal, 28).padding(.vertical, 20)
        }
        .frame(width: 560, height: 440)
        .background(Theme.surface, in: .rect(cornerRadius: 20))
        .shadow(color: .black.opacity(0.5), radius: 50, y: 24)
        .environment(\.settingsLeaveField, {})
    }

    private func go(_ s: SetupStep, _ on: Bool) { forward = on; error = nil; desk.go(s) }
    private func ahead(_ i: Int) { if step == .done { desk.finish() } else { go(SetupStep.allCases[i + 1], true) } }

    @ViewBuilder private var page: some View {
        switch step {
        case .language:
            VStack(alignment: .leading, spacing: 18) {
                head(tr("Pick your language"), tr("For Harbor's menus and labels. You can change it in Settings."))
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(Words.languages) { l in
                            let on = model.language == l.code
                            Button { model.change("uiLanguage", .string(l.code)) } label: {
                                HStack {
                                    Text(l.nativeLabel).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                                    Spacer()
                                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.ink).opacity(on ? 1 : 0)
                                }
                                .padding(.horizontal, 14).frame(height: 40).background(on ? Theme.raised : Theme.elevated, in: .rect(cornerRadius: 10)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        case .stremio:
            VStack(alignment: .leading, spacing: 18) {
                if signedIn {
                    head(tr("You're in"), tr("Library and addons will sync in once you're past setup."))
                    if let user = model.center.stremioUser { StremioWho(user: user) }
                } else if let p = model.active {
                    head(tr("Sign in to Stremio"), tr("Brings your library, Continue Watching and addons with you. You can skip this and sign in later from Settings."))
                    StremioSignIn(model: model, profile: p)
                }
            }
        case .source:
            VStack(alignment: .leading, spacing: 18) {
                let about = tr("Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.")
                if sources.isEmpty, signedIn, model.homeLoading {
                    head(tr("Add a streaming source"), about)
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(tr("Looking for your addons…")).font(.system(size: 14)).foregroundStyle(Theme.inkSubtle)
                    }
                } else if sources.isEmpty {
                    head(tr("Add a streaming source"), "\(about) \(tr("You need one to play anything."))")
                    HStack(spacing: 10) {
                        SettingField(placeholder: "https://…/manifest.json", text: $link, width: 340, focus: $first, submit: add)
                        Button(busy ? tr("Adding…") : tr("Add"), action: add).buttonStyle(.setting).disabled(busy || link.isEmpty)
                    }
                    wrong
                    Text(signedIn ? tr("Your Stremio account has no streaming source yet. Paste the link from an addon's page; a stremio:// link works too.")
                        : tr("Paste the link from an addon's page; a stremio:// link works too.")).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                    Button(tr("Browse addons")) { desk.finish { model.goTo(.addons) } }.buttonStyle(.setting)
                } else {
                    head(tr("Streaming sources"), "\(about) \(tr("These are ready:"))")
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(sources, id: \.base) { a in
                                HStack(spacing: 10) {
                                    Text(a.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                                    Spacer()
                                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.inkMuted)
                                }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        case .done:
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("You're set.")).font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.ink)
                if signedIn { Text(tr("Signed in as {name}.", ["name": model.active?.name ?? ""])) }
                Text(sources.isEmpty ? tr("No streaming source yet. Harbor will ask for one the first time you press Play.")
                    : sources.count == 1 ? tr("One streaming source is ready.") : tr("{n} streaming sources are ready.", ["n": sources.count]))
                Text(tr("Subtitle languages, streaming services and the TMDB key are in Settings."))
            }
            .font(.system(size: 14)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func head(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
            Text(text).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineSpacing(2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var wrong: some View { if let error { Text(error).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) } }

    private func add() {
        guard !busy, !link.isEmpty else { return }
        busy = true; error = nil
        Task {
            defer { busy = false }
            let (added, words) = await model.addSource(link)
            if added { link = "" }
            withAnimation(Motion.quick) { error = words }
        }
    }
}

/// Whose Stremio account came in.
private struct StremioWho: View {
    let user: JSON.Object

    var body: some View {
        let address = user["email"]?.text ?? "", name = user["fullname"]?.text?.trimmingCharacters(in: .whitespaces) ?? ""
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Theme.raised)
                Text((name.isEmpty ? address : name).prefix(1).uppercased()).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                if let picture = user["avatar"]?.text, picture.hasPrefix("http") { RemoteImage(picture, width: 40, height: 40).clipShape(Circle()) }
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                if !name.isEmpty { Text(name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1) }
                if !address.isEmpty { Text(address).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).lineLimit(1) }
            }
            Spacer(minLength: 0)
            Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.inkMuted)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).background(Theme.elevated, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

// MARK: A word from Harbor

private struct NewsCard: View {
    let news: Announcement
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let l = news.label { Text(l).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.inkMuted) }
            if let logo = news.logo { RemoteImage(logo, width: 300, height: 88).accessibilityLabel(news.title) } else {
                Text(news.title).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            if let i = news.intro { Text(i).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
            if !news.sections.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(Array(news.sections.enumerated()), id: \.offset) { _, s in
                            VStack(alignment: .leading, spacing: 8) {
                                if let h = s.heading { Text(h).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted) }
                                ForEach(Array(s.items.enumerated()), id: \.offset) { _, t in
                                    HStack(alignment: .firstTextBaseline, spacing: 9) { Circle().fill(Theme.inkMuted).frame(width: 5, height: 5).offset(y: -2); Text(t).font(.system(size: 14)).foregroundStyle(Theme.ink) }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize).frame(maxHeight: 280).fixedSize(horizontal: false, vertical: true)
            }
            HStack { Spacer(); Button(tr("Close"), action: close).buttonStyle(.settingMain).keyboardShortcut(.cancelAction) }
        }
        .padding(30).frame(width: 540)
        .background(Theme.surface, in: .rect(cornerRadius: 20))
        .shadow(color: .black.opacity(0.5), radius: 50, y: 24)
    }
}

/// On the Anime page, when that is what the word is about.
struct NewsBand: View {
    let desk: GreetingDesk

    var body: some View {
        if let n = desk.news, !n.everywhere {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text([n.label, n.title].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    if let i = n.intro { Text(i).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                }
                Spacer(minLength: 0)
                Button(n.button ?? tr("Read more"), action: desk.showNews).buttonStyle(.setting)
                Button(action: desk.closeNews) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26).contentShape(Circle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.inkMuted).help(tr("Dismiss")).accessibilityLabel(tr("Dismiss"))
            }
            .padding(16).background(Theme.elevated, in: .rect(cornerRadius: 14)).padding(.horizontal, Theme.pageInset)
            .transition(.opacity)
        }
    }
}

// MARK: Tips

/// Said once, on the first page it fits: it stays for that visit and never comes back.
struct TmdbTip: View {
    let model: AppModel
    @Binding var shown: Bool

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("Add a TMDB key for the full Harbor")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(tr("Free key unlocks Trending, In Theaters, and per-service catalogs. 60 seconds.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
            }
            Spacer(minLength: 0)
            Button(tr("Set up")) { model.openSettings(page: "advanced", tab: "metadata") }.buttonStyle(.setting)
            Button { withAnimation(Motion.quick) { shown = false } } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26).contentShape(Circle()) }
                .buttonStyle(.plain).foregroundStyle(Theme.inkMuted).help(tr("Dismiss")).accessibilityLabel(tr("Dismiss"))
        }
        .padding(16).background(Theme.elevated, in: .rect(cornerRadius: 14)).padding(.horizontal, Theme.pageInset)
        .transition(.opacity)
    }

    /// Whether to say it on this visit. The page asks, so that a tip that isn't there takes no room.
    struct Asks: ViewModifier {
        let model: AppModel
        @Binding var shown: Bool

        func body(content: Content) -> some View {
            content
                .task(id: model.homeLoading) {
                    let tips = model.extras.greetings.tips
                    guard !model.homeLoading, !model.homeAwaited, model.curatesHome, model.active?.kid == false, let b = model.browse, b.tmdbKey == nil, !model.addons.contains(where: \.bringsTmdb), tips.setUp, !tips.told(.tmdb) else { return }
                    tips.tell(.tmdb)
                    withAnimation(Motion.open) { shown = true }
                }
                .onChange(of: model.browse?.tmdbKey) { _, k in if k != nil { withAnimation(Motion.quick) { shown = false } } }
        }
    }
}

/// Beside Play, where it starts the best source by itself.
struct PlayModeTip: ViewModifier {
    let model: AppModel
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .panelPopover(isPresented: $shown, quiet: true) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Auto-loading the best stream")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(tr("Switch to Manual in settings if you'd rather pick the source yourself.")).font(.system(size: 12)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                    Button(tr("Open settings")) { shown = false; model.openSettings(page: "playback") }.buttonStyle(.setting).padding(.top, 4)
                }
                .padding(16).frame(width: 300, alignment: .leading)
            }
            .task {
                let tips = model.extras.greetings.tips
                guard model.flag("instantPlay"), model.active?.kid == false, tips.setUp, !tips.told(.playMode) else { return }
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled, !model.covered else { return }
                tips.tell(.playMode)
                shown = true
            }
    }
}
