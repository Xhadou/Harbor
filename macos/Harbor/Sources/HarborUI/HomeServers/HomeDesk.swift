import HarborKit
import Observation
import SwiftUI

/// A question over the whole window, whatever page is open: which copy to play, which episode, what
/// a title is. Settings has its own (`SettingsCenter.ask`), drawn the same way.
@MainActor
@Observable
final class HomeDesk {
    private(set) var dialog: SettingsDialog?
    /// It grows out of the window's lower corner, where it was asked for.
    private(set) var corner = false

    /// `letsGo`: Escape or a click outside puts it away.
    func ask<V: View>(corner: Bool = false, letsGo: Bool = true, @ViewBuilder _ content: (_ close: @escaping () -> Void) -> V) {
        let view = AnyView(content { [weak self] in self?.close() })
        // A page keeps the keys even while it is disabled, and Return would press what is behind the question.
        NSApp.keyWindow?.makeFirstResponder(nil)
        self.corner = corner
        withAnimation(corner ? Motion.open : Motion.quick) { dialog = SettingsDialog(content: view, letsGo: letsGo) }
    }

    /// A word on something, with nothing to choose.
    func tell(_ title: String, _ text: String) { ask { close in ToldDialog(title: title, text: text, close: close) } }

    func waveAway() { if dialog?.letsGo == true { close() } }

    func close() { withAnimation(corner ? Motion.close : Motion.quick) { dialog = nil } }

    /// Gone at once, where the player opens over it: what fades out under that is left standing.
    func drop() { dialog = nil }
}

extension View {
    /// A yes or no over the window about what `item` names.
    func asks<T>(_ item: Binding<T?>, on desk: HomeDesk, title: @escaping (T) -> String, text: @escaping (T) -> String, action: @escaping (T) -> String, go: @escaping (T) -> Void) -> some View {
        onChange(of: item.wrappedValue != nil) { _, on in
            guard on, let t = item.wrappedValue else { return }
            item.wrappedValue = nil
            desk.ask { close in ConfirmDialog(title: title(t), text: text(t), action: action(t), danger: true, go: { go(t) }, close: close) }
        }
    }
}

struct DeskLayer: View {
    let desk: HomeDesk
    let saying: Saying?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let d = desk.dialog {
                Rectangle().fill(.black.opacity(0.55)).ignoresSafeArea().onTapGesture { desk.waveAway() }.transition(.opacity)
                d.content
                    .padding(24)
                    .background(Theme.surface, in: .rect(cornerRadius: 22))
                    .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
                    .id(d.id)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: desk.corner ? .scale(scale: 0.3, anchor: .bottomTrailing) : .scale(scale: 0.95)))
                    .sounds(.open)
                    .background { Button("", action: desk.waveAway).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
                    .padding(desk.corner ? 24 : 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: desk.corner ? .bottomTrailing : .center)
                    .overlay(alignment: .bottom) { if let saying { SayingView(saying: saying).id(saying.id) } }
            }
        }
    }
}

/// One line of a chooser.
struct Choice: Identifiable {
    var id: String
    var enabled = true
    var press: () -> Void
    var menu: [MenuButton.MenuItem] = []
    /// Given whether it is the one the keys or the pointer are on.
    var line: (Bool) -> AnyView

    init(id: String, enabled: Bool = true, menu: [MenuButton.MenuItem] = [], press: @escaping () -> Void, @ViewBuilder line: @escaping (Bool) -> some View) {
        self.id = id; self.enabled = enabled; self.menu = menu; self.press = press
        self.line = { AnyView(line($0)) }
    }
}

struct ChoiceSection: Identifiable {
    var id: String
    var title: String?
    var choices: [Choice]
}

/// A list to pick from over the page: Up and Down move, Return picks, Escape leaves.
struct Chooser<Above: View>: View {
    let title: String
    var note: String?
    var poster: String?
    let sections: [ChoiceSection]
    /// The line to begin on.
    var first: String?
    /// Left and Right, where the chooser has something beside the list.
    var side: ((Int) -> Void)?
    var width: CGFloat = 580
    let close: () -> Void
    @ViewBuilder var above: () -> Above

    @State private var lit: String?
    @State private var over: String?
    @State private var height: CGFloat = 0
    @FocusState private var focused: Bool

    private var open: [Choice] { sections.flatMap(\.choices).filter(\.enabled) }
    private var now: String? { open.contains { $0.id == lit } ? lit : open.first { $0.id == first }?.id ?? open.first?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                if let poster {
                    RemoteImage(poster, width: 40, height: 60).frame(width: 40, height: 60).background(Theme.elevated).clipShape(.rect(cornerRadius: 6))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    if let note { Text(note).font(.system(size: 13)).foregroundStyle(Theme.inkMuted) }
                }
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted).frame(width: 30, height: 30).background(Theme.fillWell, in: .circle)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Close"))
            }
            above()
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(sections) { s in
                            if let t = s.title {
                                Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkSubtle).padding(.horizontal, 12).padding(.top, s.id == sections.first?.id ? 0 : 12).padding(.bottom, 2)
                            }
                            ForEach(s.choices) { row($0) }
                        }
                    }
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
                }
                .scrollIndicators(.automatic)
                // As long as its lines, and shorter where the window leaves less.
                .frame(minHeight: 40, idealHeight: min(max(height, 40), 430), maxHeight: min(max(height, 40), 430))
                .onChange(of: lit) { _, l in if let l { withAnimation(Motion.quick) { proxy.scrollTo(l) } } }
                .task { try? await Task.sleep(for: .milliseconds(80)); if let now { proxy.scrollTo(now, anchor: .center) } }
            }
        }
        .frame(minWidth: 0, maxWidth: width)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .task { for wait in [0, 60, 200] { try? await Task.sleep(for: .milliseconds(wait)); focused = true } }
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onSideKeys { by in side?(by); return side == nil ? .ignored : .handled }
        .onKeyPress(.return) { open.first { $0.id == now }?.press(); return .handled }
        .onKeyPress(.escape) { close(); return .handled }
    }

    private func move(_ by: Int) -> KeyPress.Result {
        let ids = open.map(\.id)
        guard let at = now.flatMap(ids.firstIndex) else { return .handled }
        lit = ids[min(max(at + by, 0), ids.count - 1)]
        return .handled
    }

    private func row(_ c: Choice) -> some View {
        let on = c.enabled && c.id == (over ?? now)
        return Button(action: c.press) {
            c.line(on)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised.opacity(on ? 1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!c.enabled)
        .opacity(c.enabled ? 1 : 0.45)
        .animation(Motion.quick, value: on)
        .onHover { inside in if inside, c.enabled { over = c.id; lit = c.id } else if over == c.id { over = nil } }
        .panelMenu { ForEach(Array(c.menu.enumerated()), id: \.offset) { _, m in Button(m.title, action: m.action) } }
        .id(c.id)
    }
}

/// The round play mark at a line's end, which fills under the pointer or the keys.
struct PlayMark: View {
    let lit: Bool
    var symbol = "play.fill"

    var body: some View {
        Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(lit ? .black : Theme.inkSubtle)
            .frame(width: 30, height: 30).background(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fillWell), in: .circle)
    }
}

// MARK: Which copy (local-versions-modal.tsx)

extension AppModel {
    /// The files there are of a film or an episode. `online`: the addons' sources, where they were
    /// what Play was pressed for.
    /// `saving`: picked to be downloaded, not to play.
    func chooseCopy(of r: SourcesRequest, _ copies: [HeldCopy], poster: String? = nil, saving: Bool = false, online: (@MainActor () -> Void)? = nil) {
        desk.ask { close in CopyChooser(model: self, request: r, copies: copies, poster: poster ?? r.title.poster, saving: saving, online: online, close: close) }
    }

    /// Saves a server's copy. The list keeps only which copy it is; the way to it is asked for when it begins.
    @discardableResult
    func save(_ c: ServerCopy, for r: SourcesRequest) -> Bool {
        guard canDownload else { return false }
        return extras.downloads.add(r.title, video: r.episode, videoId: r.videoId, source: HeldCopy.server(c).parsed) != nil
    }

    /// Settings, at the home servers.
    func manageServers() {
        desk.close()
        openSettings(page: "sources", tab: SettingsCatalog.homeServers.id)
    }
}

private struct CopyChooser: View {
    let model: AppModel
    let request: SourcesRequest
    let copies: [HeldCopy]
    let poster: String?
    let saving: Bool
    let online: (@MainActor () -> Void)?
    let close: () -> Void
    @State private var starting: String?
    /// "Watch from the beginning" with several files: then which one.
    @State private var fromStart = false
    @State private var remember = false

    /// Where the title was left, when that is worth a question.
    private var left: Int? { saving ? nil : (request.startMs ?? model.resumeMs(request.title, videoId: request.videoId)).flatMap { $0 > 5000 ? $0 : nil } }

    private var files: [LocalFile] { copies.compactMap { if case .local(let f) = $0 { f } else { nil } } }
    private var servers: [ServerCopy] { copies.compactMap { if case .server(let c) = $0 { c } else { nil } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Chooser(title: heading, note: note, poster: poster, sections: sections, close: close) { EmptyView() }
            // From now on Play goes there by itself.
            if online != nil, !files.isEmpty, servers.isEmpty {
                Toggle(tr("Remember my choice"), isOn: $remember).toggleStyle(.checkbox).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.horizontal, 12)
            }
        }
            .task { await model.servers.watchHealth() }
    }

    private var heading: String {
        guard let e = request.episode else { return request.title.name }
        return "\(request.title.name) · \(tr("S{s} E{e}", ["s": e.season, "e": e.episode]))"
    }

    private var note: String {
        if saving { return tr("Choose version to download") }
        if online != nil || !files.isEmpty && !servers.isEmpty { return tr("Choose where to watch") }
        // One copy: whose it is, not how many.
        if copies.count == 1 { return servers.first?.connection.name ?? tr("This device") }
        return files.isEmpty ? tr("{n} versions on home servers", ["n": servers.count]) : tr("{n} versions on your disk", ["n": files.count])
    }

    private var sections: [ChoiceSection] {
        var out: [ChoiceSection] = []
        if !files.isEmpty {
            var lines = files.map { f in
                Choice(id: f.path, menu: [.init(title: tr("Play this version")) { play(.local(f)) }, .init(title: tr("Show in folder")) { model.showInFinder(f) }], press: { play(.local(f)) }) { lit in
                    HeldLine(copy: .local(f), title: files.count == 1 && online != nil ? left.map { "\(tr("Continue from last watched")) · \(clockText(Double($0) / 1000))" } ?? tr("Watch my local copy") : nil, lit: lit, busy: starting == f.path)
                }
            }
            if left != nil, online != nil, !fromStart {
                lines.append(Choice(id: "again", press: { if files.count == 1 { fromStart = true; play(.local(files[0])) } else { withAnimation(Motion.quick) { fromStart = true } } }) { lit in
                    PlainLine(symbol: "arrow.counterclockwise", title: tr("Watch from the beginning"), lit: lit)
                })
            }
            out.append(ChoiceSection(id: "files", title: fromStart && files.count > 1 ? tr("Watch from the beginning") : tr("This device"), choices: lines))
        }
        if fromStart, files.count > 1 { return out }
        if !servers.isEmpty { out.append(ChoiceSection(id: "servers", title: tr("Home servers"), choices: servers.map(line))) }
        if let online {
            out.append(ChoiceSection(id: "online", title: tr("Streaming sources"), choices: [Choice(id: "online", press: { if remember { model.choose(.online) }; close(); online() }) { lit in
                PlainLine(symbol: "globe", title: tr("Browse addon sources"), lit: lit, mark: "chevron.forward")
            }]))
        }
        return out
    }

    private func line(_ c: ServerCopy) -> Choice {
        let here = model.servers.connections.first { $0.id == c.connection.id }
        let state = here.map(model.servers.state) ?? .inactive
        return Choice(id: c.id, enabled: state == .active, menu: menu(c), press: { saving ? save(c) : play(.server(c)) }) { lit in
            HeldLine(copy: .server(c), state: state, lit: lit, busy: starting == c.address, symbol: saving ? "arrow.down.to.line" : "play.fill")
        }
    }

    private func menu(_ c: ServerCopy) -> [MenuButton.MenuItem] {
        var out: [MenuButton.MenuItem] = [.init(title: tr("Play this version")) { play(.server(c)) }]
        if model.canDownload { out.append(.init(title: tr("Download this version")) { save(c) }) }
        return out + [.init(title: tr("Manage home servers"), action: model.manageServers)]
    }

    private func save(_ c: ServerCopy) {
        guard model.save(c, for: request) else { return }
        close()
        model.say(tr("Added to downloads"), "arrow.down.to.line")
    }

    private func play(_ c: HeldCopy) {
        guard starting == nil else { return }
        starting = c.id
        var r = request
        if case .local = c { if fromStart { r.startMs = 0 }; if remember { model.choose(.local) } }
        Task {
            await model.play(c, for: r)
            starting = nil
        }
    }
}

/// A line with a sign and a few words.
private struct PlainLine: View {
    let symbol: String
    let title: String
    let lit: Bool
    var mark = "play.fill"

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(Theme.inkMuted).frame(width: 34, height: 34).background(Theme.elevated, in: .rect(cornerRadius: 8))
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            PlayMark(lit: lit, symbol: mark)
        }
    }
}

/// A file at home in one line: whose it is, its name, and what is known of it.
struct HeldLine: View {
    let copy: HeldCopy
    /// In place of the file's name, where there is only this one.
    var title: String?
    var state = HomeServers.Health.active
    let lit: Bool
    var busy = false
    var playedLast = false
    var symbol = "play.fill"

    var body: some View {
        let facts = SourceDescription.facts(copy.parsed)
        HStack(spacing: 14) {
            switch copy {
            case .server(let c): ServerMark(provider: c.connection.provider, size: 34)
            case .local: Image(systemName: "internaldrive").font(.system(size: 16)).foregroundStyle(Theme.inkMuted).frame(width: 34, height: 34).background(Theme.elevated, in: .rect(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title ?? name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                    if playedLast {
                        Label(tr("Played last"), systemImage: "clock.arrow.circlepath").font(Typeface.caption.weight(.semibold)).foregroundStyle(Theme.accent).fixedSize()
                    }
                }
                Text(([title == nil ? place : name, Words.current.text(facts.quality)] + facts.facts).joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            Spacer(minLength: 0)
            if state != .active {
                Text(state == .checking ? tr("Checking…") : tr("Offline")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkMuted)
            } else if busy {
                ProgressView().controlSize(.small).frame(width: 30, height: 30)
            } else { PlayMark(lit: lit, symbol: symbol) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(state == .inactive ? "\(name). \(tr("Server unavailable"))" : name)
    }

    private var name: String {
        switch copy {
        case .server(let c): c.filename
        case .local(let f): f.filename
        }
    }

    private var place: String {
        switch copy {
        case .server(let c): c.connection.name
        case .local(let f): f.url.deletingLastPathComponent().lastPathComponent
        }
    }
    static let words = [trKey("Unknown quality")]
}
