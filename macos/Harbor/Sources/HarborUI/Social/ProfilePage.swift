import HarborKit
import SwiftUI

/// Someone's picture in a circle, with a dot that says how they can be reached.
struct FacePicture: View {
    let address: String?
    let name: String
    let size: CGFloat
    var presence: Presence?

    var body: some View {
        ZStack {
            Circle().fill(Theme.elevated)
            Text(name.prefix(1).uppercased()).font(.system(size: size * 0.42, weight: .semibold, design: .rounded)).foregroundStyle(Theme.inkMuted)
            if let address, address.hasPrefix("http") { RemoteImage(address, width: size, height: size).clipShape(Circle()) }
        }
        .frame(width: size, height: size)
        .presenceDot(presence, size: size)
        .accessibilityHidden(true)
    }
}

extension View {
    func presenceDot(_ p: Presence?, size: CGFloat) -> some View {
        let dot = max(9, (size * 0.19).rounded())
        return overlay(alignment: .bottomTrailing) {
            if let p {
                Circle().fill(p.color).frame(width: dot, height: dot).padding(max(2, dot * 0.14)).background(Theme.canvas, in: .circle)
                    .offset(x: size > 80 ? -size * 0.04 : 2, y: size > 80 ? -size * 0.04 : 2)
                    .transition(.opacity)
            }
        }
    }
}

extension Presence {
    var color: Color {
        switch self {
        case .online: Theme.success
        case .away: Color(hex: 0xF5B83D)
        case .dnd: Theme.danger
        case .offline: Theme.inkSubtle
        }
    }
}

@MainActor
@Observable
final class ProfileModel {
    enum State { case loading, ready, missing, failed }
    private(set) var state = State.loading
    var page: SocialProfile?
    private(set) var friends: [Friend] = []
    private(set) var activity: [SocialActivity] = []
    private(set) var mine: WatchedCounts?

    func load(_ handle: String, _ model: AppModel) async {
        let desk = model.extras.social, service = desk.service
        if page == nil { withAnimation(Motion.quick) { state = .loading } }
        do {
            let p = try await service.profile(handle)
            let locked = p.isPrivate && !p.isOwner
            async let f = !locked && (p.isOwner || p.friendsPublic) ? service.friends(of: handle) : []
            async let a = !locked && (p.isOwner || p.activityPublic) ? service.activity(of: handle) : []
            let own = p.isOwner ? await desk.counts() : nil
            let (people, seen) = ((try? await f) ?? [], (try? await a) ?? [])
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { page = p; friends = people; activity = seen; mine = own; state = .ready }
        } catch is CancellationError {
        } catch SocialFailure.missing { withAnimation(Motion.quick) { state = .missing } } catch {
            if page == nil { withAnimation(Motion.quick) { state = .failed } }
        }
    }

    /// The owner's own device counts what the service hasn't been told yet.
    var counts: WatchedCounts { mine.map { $0.atLeast(page?.counts ?? WatchedCounts()) } ?? page?.counts ?? WatchedCounts() }
}

/// A person's page (views/profile/profile.tsx).
struct ProfileScreen: View {
    let model: AppModel
    let handle: String
    let active: Bool
    @State private var data = ProfileModel()
    @State private var nav = CardNav()
    @State private var shown = 6
    @State private var titles = 12
    @State private var peek = FriendPeek()
    @FocusState private var focused: Bool

    private var desk: SocialDesk { model.extras.social }
    private var ordered: [Friend] { data.friends.filter { $0.presence != .offline } + data.friends.filter { $0.presence == .offline } }

    var body: some View {
        UnderPage(model: model, nav: nav, active: active, focused: $focused, toTop: true, lines: {
            [.init(row: "watched", items: data.activity.prefix(titles).map(\.id)), .init(row: "friends", items: ordered.prefix(shown).map(\.id), columns: 1)]
        }) { sizes in
            switch data.state {
            case .loading: ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(.top, 260).transition(.opacity)
            case .failed: PageNote(symbol: "wifi.exclamationmark", title: tr("Could not load this profile"), text: tr("Something went wrong reaching Harbor. Check your connection and try again."), action: (tr("Retry"), { Task { await data.load(handle, model) } })).padding(.top, 120).transition(.opacity)
            case .missing: PageNote(symbol: "person.slash", title: tr("No such captain"), text: tr("We could not find anyone at @{handle}. The handle may have changed or the profile was removed.", ["handle": handle])).padding(.top, 120).transition(.opacity)
            case .ready: if let p = data.page { page(p, sizes).transition(.opacity) }
            }
        }
        .overlay { FriendPeekLayer(model: model, peek: peek) { model.open(.profile($0), from: nil) } }
        .onChange(of: active) { _, on in if !on { peek.close() } }
        .onDisappear { peek.close() }
        .task(id: handle) { await data.load(handle, model) }
        .onChange(of: desk.edited) { Task { await data.load(handle, model) } }
    }

    private func page(_ p: SocialProfile, _ sizes: CardSizes) -> some View {
        let room = sizes.available - Theme.pageInset, wide = room >= 900
        return VStack(alignment: .leading, spacing: 26) {
            ProfileHead(model: model, page: Bindable(data).page, counts: data.counts, wide: room >= 620)
            if p.isPrivate, !p.isOwner {
                PageNote(symbol: "lock", title: tr("{alias} keeps this private", ["alias": p.alias]), text: tr("This member has hidden their showcase, activity and friends from public view."))
            } else if wide {
                HStack(alignment: .top, spacing: 20) {
                    cards(p, room - 340)
                    VStack(spacing: 20) { side(p) }.frame(width: 320)
                }
            } else {
                VStack(spacing: 20) { cards(p, room); side(p) }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .background(alignment: .top) {
            LinearGradient(colors: [Theme.elevated, Theme.canvas], startPoint: .top, endPoint: .bottom).frame(height: 240).underSidebar().accessibilityHidden(true)
        }
    }

    private func cards(_ p: SocialProfile, _ room: CGFloat) -> some View {
        VStack(spacing: 20) {
            ForEach(p.cards.all.filter(p.cards.shows), id: \.self) { c in
                switch c {
                case .about: about(p)
                case .activity: activity(p, room)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func side(_ p: SocialProfile) -> some View {
        if let w = p.watching { WatchingCard(model: model, watching: w).transition(.opacity) }
        friends(p)
    }

    // MARK: Cards

    private func about(_ p: SocialProfile) -> some View {
        SocialCard(symbol: "text.alignleft", title: tr("About")) {
            if let words = p.about.map(MarkedText.init), !words.isEmpty {
                AboutText(model: model, words: words, active: active && !model.covered)
            } else if p.isOwner {
                Button(tr("Write something about yourself"), systemImage: "pencil") { model.open(.editProfile, from: nil) }.buttonStyle(PillButton(large: true))
            } else { note(tr("This user hasn't written anything yet")) }
        }
    }

    private func activity(_ p: SocialProfile, _ room: CGFloat) -> some View {
        SocialCard(symbol: "clock.arrow.circlepath", title: tr("Recent activity")) {
            if !p.isOwner, !p.activityPublic { note(tr("This user has chosen to keep activity private")) } else if data.activity.isEmpty { note(tr("No recent activity yet")) } else {
                let inner = room - 48, n = max(2, Int((inner + 14) / 134)), w = ((inner - CGFloat(n - 1) * 14) / CGFloat(n)).rounded(.down)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: 14, alignment: .top), count: n), alignment: .leading, spacing: 18) {
                    ForEach(data.activity.prefix(titles)) { a in watched(a, w) }
                }
                .id("watched")
                more(data.activity.count, $titles, 12)
            }
        }
    }

    private func watched(_ a: SocialActivity, _ w: CGFloat) -> some View {
        ToldTitle(model: model, id: a.metaId, name: a.title, poster: a.poster) { told in seen(a, told.name ?? a.title, told, w) }
    }

    private func seen(_ a: SocialActivity, _ name: String, _ told: Told, _ w: CGFloat) -> some View {
        CardButton(id: CardID(row: "watched", item: a.id), nav: nav, press: { rect in
            if let t = a.ref(name, told.poster) { model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) }) }
        }) { lit in
            let ago = a.at.map { timeAgo($0, now: nowMs()) }
            VStack(alignment: .leading, spacing: 8) {
                CardPicture(told.poster, width: w, height: w * 1.5).frame(width: w, height: w * 1.5).background(Theme.elevated)
                    .overlay { if told.known, told.poster == nil { NoPicture(lit: lit) } }.clipShape(.rect(cornerRadius: Theme.cardRadius)).lift(lit, width: w)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink)
                    Text([a.finished ? tr("Finished") : tr("Watched"), a.subtitle].compactMap { $0 }.joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    if let ago { Text(tr(ago.words, ["n": ago.n])).font(Typeface.caption).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
                }
                .lineLimit(1).frame(width: w, alignment: .leading)
                .belowLift(lit, width: w, height: w * 1.5)
            }
        }
    }

    private func friends(_ p: SocialProfile) -> some View {
        let closed = !p.isOwner && !p.friendsPublic, all = data.friends.count, online = data.friends.count(where: { $0.presence != .offline })
        let trailing: String? = closed ? "\(p.friendCount)" : all == 0 ? nil : "\(online)/\(all)"
        var action: (title: String, run: () -> Void)?
        if p.isOwner { action = (tr("Add"), { add() }) }
        return SocialCard(symbol: "person.2", title: tr("Friends"), trailing: trailing, action: action) { people(p, closed: closed) }
    }

    @ViewBuilder private func people(_ p: SocialProfile, closed: Bool) -> some View {
        if closed {
            note(tr("This user keeps their friends private"))
        } else if data.friends.isEmpty {
            note(p.isOwner ? tr("Add friends to see them here.") : tr("No friends to show yet"))
        } else {
            if !p.isOwner { shared(data.friends.filter(\.mutual)) }
            VStack(spacing: 2) { ForEach(ordered.prefix(shown)) { f in friend(f, owner: p.isOwner) } }
                .padding(.horizontal, -10)
                .id("friends")
            more(ordered.count, $shown, 12)
        }
    }

    @ViewBuilder private func shared(_ common: [Friend]) -> some View {
        if !common.isEmpty {
            HStack(spacing: 10) {
                HStack(spacing: -8) { ForEach(common.prefix(5)) { FacePicture(address: $0.avatar, name: $0.alias, size: 24) } }
                note(common.count == 1 ? tr("1 friend in common") : tr("{count} friends in common", ["count": common.count]))
            }
        }
    }

    private func friend(_ f: Friend, owner: Bool) -> some View {
        CardButton(id: CardID(row: "friends", item: f.id), nav: nav, press: { rect in
            peek.close()
            model.open(.profile(f.handle), from: rect.map { PageOrigin(rect: $0, art: nil) })
        }) { lit in
            PersonLine(person: f, lit: lit).onChange(of: lit) { _, on in peek.row(f, lit: on && active, service: desk.service) { nav.frames[CardID(row: "friends", item: f.id).key] } }
        }
            .panelMenu { FriendMenu(model: model, handle: f.handle, status: owner || f.mutual ? .friends : FriendStatus.none) }
    }

    @ViewBuilder private func more(_ all: Int, _ count: Binding<Int>, _ step: Int) -> some View {
        if all > count.wrappedValue {
            Button(tr("Show {count} more", ["count": min(step, all - count.wrappedValue)])) { withAnimation(Motion.quick) { count.wrappedValue += step } }.buttonStyle(PillButton())
        }
    }

    private func note(_ s: String) -> some View { Text(s).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true) }

    private func add() {
        let model = model, known = Set(data.friends.map { $0.handle.lowercased() })
        model.desk.ask { close in AddFriendDialog(model: model, known: known, close: close) }
    }
}

struct SocialCard<Content: View>: View {
    let symbol: String
    let title: String
    var trailing: String?
    var action: (title: String, run: () -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                Text(title).font(Typeface.heading).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                if let trailing { Text(trailing).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
                if let action { Button(action.title, systemImage: "plus", action: action.run).buttonStyle(PillButton()) }
            }
            .frame(minHeight: 28)
            content
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
    }
}

struct PersonLine: View {
    let person: Friend
    let lit: Bool

    var body: some View {
        HStack(spacing: 12) {
            FacePicture(address: person.avatar, name: person.alias, size: 38, presence: person.presence)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.alias).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                Text(person.slogan ?? "@\(person.handle)").font(Typeface.small).foregroundStyle(Theme.inkMuted)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(lit ? Theme.fill : .clear, in: .rect(cornerRadius: 10))
        .contentShape(Rectangle())
        .animation(Motion.quick, value: lit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(person.alias), \(tr(person.presence.seen))")
    }
}

extension SocialActivity {
    /// The title to open; the service keeps no kind, so it is read from what else is known.
    func ref(_ name: String, _ poster: String?) -> TitleRef? {
        guard let metaId else { return nil }
        let series = subtitle != nil || ["kitsu:", "mal:", "anilist:", "anidb:", "tvdb:"].contains(where: metaId.lowercased().hasPrefix) || metaId.contains(":tv:") || metaId.contains(":series:")
        return TitleRef(id: metaId, type: series ? "series" : "movie", name: name, poster: poster)
    }
}

extension MarkedText {
    static func shown(_ runs: [Run]) -> AttributedString {
        var out = AttributedString()
        for r in runs {
            var a = AttributedString(r.text)
            let size = 14.5 * r.scale * (r.heading ? 1.35 : 1)
            var f = Font.system(size: size, weight: r.bold || r.heading ? .semibold : .regular, design: r.code ? .monospaced : .default)
            if r.italic || r.quote { f = f.italic() }
            a.font = f
            if r.underlined { a.underlineStyle = .single }
            if r.struck { a.strikethroughStyle = .single }
            if r.quote { a.foregroundColor = Theme.inkMuted }
            if let c = r.color { a.foregroundColor = Color(css: c) }
            if let l = r.link.flatMap(URL.init(string:)) { a.link = l; a.underlineStyle = .single; if r.color == nil { a.foregroundColor = Theme.ink } }
            out += a
        }
        return out
    }
}

// MARK: The top

private struct ProfileHead: View {
    let model: AppModel
    @Binding var page: SocialProfile?
    let counts: WatchedCounts
    let wide: Bool

    private var desk: SocialDesk { model.extras.social }

    var body: some View {
        if let p = page {
            let own = p.isOwner, presence = own ? desk.presence : p.presence
            VStack(alignment: .leading, spacing: 24) {
                Group {
                    if wide { HStack(alignment: .bottom, spacing: 24) { picture(p, presence); words(p, presence); Spacer(minLength: 12); actions(p) } } else {
                        VStack(alignment: .leading, spacing: 16) { picture(p, presence); words(p, presence); actions(p) }
                    }
                }
                stats(p)
            }
            .padding(.top, 76)
        }
    }

    @ViewBuilder private func picture(_ p: SocialProfile, _ presence: Presence) -> some View {
        if p.isOwner, let me = model.active, me.avatar != nil { Avatar(profile: me, size: 124).presenceDot(presence, size: 124) } else { FacePicture(address: p.avatar, name: p.alias, size: 124, presence: presence) }
    }

    private func words(_ p: SocialProfile, _ presence: Presence) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            StatusBubble(model: model, page: $page)
            Text(p.alias).font(.system(size: 32, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).accessibilityAddTraits(.isHeader)
            FlowLine(spacing: 14) {
                Text("@\(p.handle)").foregroundStyle(Theme.inkMuted)
                    .panelMenu { Button(tr("Copy username"), systemImage: "doc.on.doc") { model.copy("@\(p.handle)") } }
                if let s = p.pronouns { Text(s) }
                Text(presence == .online ? tr("Online now") : tr(p.isOwner ? presence.label : presence.seen)).foregroundStyle(presence == .offline ? Theme.inkSubtle : presence.color)
                if let l = p.location { Text([Countries.flag(l), Countries.name(l)].compactMap { $0 }.joined(separator: "  ")) }
            }
            .font(.system(size: 14)).foregroundStyle(Theme.inkSubtle)
        }
    }

    @ViewBuilder private func actions(_ p: SocialProfile) -> some View {
        if p.isOwner {
            Button(tr("Edit profile"), systemImage: "slider.horizontal.3") { model.open(.editProfile, from: nil) }.buttonStyle(PillButton(large: true))
        } else {
            HStack(spacing: 10) {
                FriendButton(model: model, handle: p.handle, was: p.friend, edge: p.edge)
                Button(tr("Report this profile"), systemImage: "flag") { model.reportProfile(p.handle) }.labelStyle(.iconOnly).buttonStyle(PillButton(large: true)).help(tr("Report this profile"))
            }
        }
    }

    /// In one text, so that it shrinks as a whole where a language's units are long.
    private func clock(_ minutes: Int) -> AttributedString {
        var out = AttributedString()
        for t in watchTime(minutes) {
            var n = AttributedString((out.characters.isEmpty ? "" : "  ") + t.value.formatted(.number.precision(.integerLength(2...)))), u = AttributedString("\u{2009}" + tr(t.unit))
            n.font = .system(size: 20, weight: .semibold); n.foregroundColor = Theme.ink
            u.font = .system(size: 12, weight: .semibold); u.foregroundColor = Theme.inkMuted
            out += n + u
        }
        return out
    }

    private func stats(_ p: SocialProfile) -> some View {
        HStack(spacing: 12) {
            ForEach(p.stats.shown, id: \.self) { s in
                VStack(spacing: 4) {
                    if s == .watchTime {
                        Text(clock(counts.minutes))
                    } else {
                        Text(s == .episodes ? counts.episodes : s == .movies ? counts.movies : p.friendCount, format: .number.notation(.compactName)).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                    }
                    Text(tr(s.label)).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                }
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 8).padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// What someone has on their mind; the owner writes it in place.
private struct StatusBubble: View {
    let model: AppModel
    @Binding var page: SocialProfile?
    @State private var writing = false
    @State private var text = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        if let p = page, p.isOwner || p.slogan != nil {
            if p.isOwner {
                Button { text = p.slogan ?? ""; writing = true } label: { bubble(p.slogan ?? tr("Add status"), dim: p.slogan == nil) }
                    .buttonStyle(.plain)
                    .panelPopover(isPresented: $writing) { editor(p) }
            } else { bubble(linked(p.slogan ?? ""), dim: false).environment(\.openURL, OpenURLAction { url in model.leave(to: url.absoluteString); return .handled }) }
        }
    }

    private func bubble(_ s: String, dim: Bool) -> some View { bubble(AttributedString(s), dim: dim) }

    /// The addresses in it can be gone to (linkify.tsx).
    private func linked(_ s: String) -> AttributedString {
        LinkOut.parts(s).reduce(into: AttributedString()) { out, p in
            var a = AttributedString(p.text)
            if let l = p.link.flatMap(URL.init(string:)) { a.link = l; a.underlineStyle = .single; a.foregroundColor = Theme.ink }
            out += a
        }
    }

    private func bubble(_ s: AttributedString, dim: Bool) -> some View {
        Text(s).font(.system(size: 13.5)).foregroundStyle(dim ? Theme.inkMuted : Theme.ink).lineLimit(2)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Theme.raised, in: .rect(cornerRadius: 14))
            .contentShape(Rectangle())
    }

    private func editor(_ p: SocialProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(tr("What's on your mind?"), text: $text).textFieldStyle(.plain).fieldSide().font(.system(size: 14)).focused($focused).onSubmit { save(text) }
                .padding(.horizontal, 12).frame(height: 36).background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
                .onChange(of: text) { _, s in if s.count > 100 { text = String(s.prefix(100)) } }
            HStack {
                if p.slogan != nil { Button(tr("Clear status")) { save("") }.buttonStyle(PillButton()) }
                Spacer()
                Button(tr("Save")) { save(text) }.buttonStyle(PillButton(on: true)).disabled(busy)
            }
        }
        .foregroundStyle(Theme.ink).padding(16).frame(width: 320)
        .task { focused = true }
        .preferredColorScheme(.dark)
    }

    private func save(_ s: String) {
        guard !busy else { return }
        busy = true
        Task {
            var e = Social.Edit()
            e.slogan(s)
            do {
                if let next = try await model.extras.social.service.edit(e) { withAnimation(Motion.quick) { page = next } }
                writing = false
            } catch { model.say(model.extras.social.why(error), "exclamationmark.triangle") }
            busy = false
        }
    }
}

/// What they are watching now, with how far they are.
private struct WatchingCard: View {
    let model: AppModel
    let watching: NowWatching

    var body: some View {
        let w = watching, label = w.party ? tr("Watch party") : w.paused ? tr("Paused") : tr("Watch now")
        let sub = [w.party ? w.partySize.map { tr("{count} aboard", ["count": $0]) } : nil, w.sub].compactMap { $0 }.joined(separator: " · ")
        ToldTitle(model: model, id: w.metaId, kind: w.metaType, name: w.title, poster: w.poster) { told in
            card(told.known ? told.poster : nil, told.known && told.poster == nil, told.name ?? tr("something"), label, sub, ref(told.name, told.poster))
        }
    }

    private func card(_ poster: String?, _ none: Bool, _ name: String, _ label: String, _ sub: String, _ ref: TitleRef?) -> some View {
        let w = watching
        return Button { if let ref { model.open(ref) } } label: {
            HStack(spacing: 14) {
                CardPicture(poster, width: 58, height: 87).frame(width: 58, height: 87).background(Theme.elevated)
                    .overlay { if none { NoPicture(lit: false) } }.clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 5) {
                    Label(label, systemImage: w.party ? "person.2.fill" : w.paused ? "pause.fill" : "play.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.success)
                    Text(name).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2)
                    if !sub.isEmpty { Text(sub).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1) }
                    if let all = w.duration, all > 0 {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            let at = w.place(now: nowMs()) ?? 0
                            VStack(alignment: .leading, spacing: 4) {
                                Capsule().fill(Theme.fill).frame(height: 3).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Theme.ink).frame(width: g.size.width * Double(at) / Double(all)) } }
                                Text("\(Self.clock(at)) / \(Self.clock(all))").font(Typeface.caption).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                            }
                        }
                        .environment(\.layoutDirection, .leftToRight)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(ref == nil)
    }

    private func ref(_ name: String?, _ poster: String?) -> TitleRef? {
        guard let id = watching.metaId, watching.metaType != "manga" else { return nil }
        return TitleRef(id: id, type: watching.metaType == "series" || watching.metaType == "anime" ? "series" : "movie", name: name ?? "", poster: poster)
    }

    private static func clock(_ s: Int) -> String { s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60) }
}
