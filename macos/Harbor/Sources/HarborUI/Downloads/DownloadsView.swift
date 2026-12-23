import AppKit
import HarborKit
import SwiftUI

/// Everything saved on this Mac or on its way (downloads.tsx): what runs first, a show's episodes
/// together, and what can be done with each. Up and Down move, Return plays or goes on, Delete asks.
struct DownloadsView: View {
    let model: AppModel
    let center: DownloadCenter
    @State private var filter = DownloadFilter.all
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var focus: String?
    @State private var asking: Asking?
    @State private var place = false
    @FocusState private var focused: Bool

    struct Asking: Identifiable {
        enum What { case delete, cancel }
        let what: What
        let items: [DownloadItem]
        var id: String { items.map(\.id).joined() }
    }

    private var shown: [DownloadItem] { center.items.filter(effective.matches) }
    private var effective: DownloadFilter { filter != .all && !center.items.contains(where: filter.matches) ? .all : filter }
    private var groups: [DownloadGroup] { DownloadGroup.of(shown) }

    var body: some View {
        let groups = groups
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if !center.items.isEmpty { filters }
                    if groups.isEmpty { nothing } else {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(groups) { g in
                                Group { if g.show { show(g) } else { row(g.items[0]).id(g.items[0].id) } }
                                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                            }
                        }
                        .id(effective)
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.pageInset)
                .padding(.top, 64)
                .padding(.bottom, 96)
            }
            .onChange(of: focus) { _, f in if let f { withAnimation(Motion.quick) { proxy.scrollTo(f, anchor: .center) } } }
        }
        .holdsKeys($focused, when: model.pages.isEmpty, model: model)
        .onKeyPress(.upArrow) { step(-1) }
        .onKeyPress(.downArrow) { step(1) }
        .onKeyPress(.return) { main(); return .handled }
        .onKeyPress(.delete) { if let d = focus.flatMap({ center[$0] }) { asking = .init(what: .delete, items: [d]) }; return .handled }
        .onKeyPress(.escape) {
            guard selecting else { return .ignored }
            endSelecting()
            return .handled
        }
        .asks($asking, on: model.desk, title: question, text: message, action: { $0.what == .cancel ? tr("Confirm cancellation") : deleteTitle($0.items.count) }, go: perform)
    }

    // MARK: The top

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("Downloads")).font(.system(size: 34, weight: .bold)).foregroundStyle(Theme.ink)
                Text(summary).font(.system(size: 13.5).monospacedDigit()).foregroundStyle(Theme.inkSubtle).contentTransition(.numericText())
            }
            Spacer(minLength: 16)
            StreamingNowButton(model: model)
            AutoDownloadButton(model: model)
            Button { place.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "folder").font(.system(size: 13, weight: .medium))
                    Text(center.folder.lastPathComponent).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkMuted)
                }
                .font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 34).contentShape(Capsule())
            }
            .buttonStyle(.plain).foregroundStyle(Theme.ink)
            .glassEffect(.regular.interactive(), in: .capsule)
            .panelPopover(isPresented: $place) { SaveLocation(model: model, center: center) }
        }
    }

    private var summary: String {
        let all = center.items.filter(DownloadFilter.all.matches)
        guard !all.isEmpty else { return tr("Saved movies and episodes for offline watching") }
        let running = all.count { $0.status == .downloading }, paused = all.count { $0.status == .paused }
        let speed = center.speeds.values.reduce(0, +), saved = all.filter { $0.status == .done }.reduce(0) { $0 + $1.bytes }
        return [all.count == 1 ? tr("1 item") : tr("{count} items", ["count": all.count]),
                running > 0 ? tr("{count} downloading", ["count": running]) : "",
                paused > 0 ? tr("{count} paused", ["count": paused]) : "",
                speed > 0 ? "↓ " + DownloadText.speed(speed) : "",
                saved > 0 ? tr("{size} saved", ["size": DownloadText.size(saved)]) : ""]
            .filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(DownloadFilter.allCases, id: \.self) { f in
                    let n = center.items.count(where: f.matches)
                    if f == .all || n > 0 {
                        Button { withAnimation(Motion.quick) { filter = f; selected = [] } } label: {
                            HStack(spacing: 6) {
                                Text(name(f))
                                Text("\(n)").monospacedDigit().foregroundStyle(effective == f ? .black.opacity(0.55) : Theme.inkSubtle)
                            }
                            .chip(on: effective == f)
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity)
                    }
                }
                Spacer(minLength: 8)
                Button { selecting ? endSelecting() : withAnimation(Motion.quick) { selecting = true } } label: {
                    Label(selecting ? tr("Done selecting") : tr("Select multiple"), systemImage: selecting ? "xmark" : "checkmark.circle").chip(on: false)
                }
                .buttonStyle(.plain)
            }
            if selecting {
                HStack(spacing: 14) {
                    Text(tr("{count} selected", ["count": chosen.count])).foregroundStyle(Theme.inkMuted).monospacedDigit().contentTransition(.numericText())
                    Spacer()
                    Button(tr("Select all")) { withAnimation(Motion.quick) { selected = Set(shown.map(\.id)) } }
                    Button(tr("Clear")) { withAnimation(Motion.quick) { selected = [] } }.disabled(chosen.isEmpty)
                    PanelMenu(tr("Actions")) { batch(chosen) }.buttonStyle(.glass).tint(Theme.ink).fixedSize().disabled(chosen.isEmpty)
                }
                .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 16).frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fillWell))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var chosen: [DownloadItem] { shown.filter { selected.contains($0.id) } }

    private func endSelecting() { withAnimation(Motion.quick) { selecting = false; selected = [] } }

    private func name(_ f: DownloadFilter) -> String {
        switch f {
        case .all: tr("All")
        case .active: tr("Active")
        case .saved: tr("Saved")
        case .issues: tr("Issues")
        case .canceled: tr("Canceled")
        }
    }

    private var nothing: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.down.to.line").font(.system(size: 22, weight: .medium)).foregroundStyle(Theme.inkMuted)
                .frame(width: 56, height: 56).background(Circle().fill(Theme.fillWell))
            Text(tr("No downloads yet")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(tr("Download a movie or episode and it will appear here with its progress and offline status."))
                .font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineSpacing(3).frame(maxWidth: 340)
            if model.canDownload {
                Button(tr("Or set a series to auto-download")) { model.desk.ask { close in AutoDownloadDialog(model: model, close: close) } }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 90)
    }

    // MARK: Rows

    private func show(_ g: DownloadGroup) -> some View {
        let first = g.items[0], saved = g.items.filter { $0.status == .done }.reduce(0) { $0 + $1.bytes }
        let all = g.items.allSatisfy { selected.contains($0.id) }
        let whole = DownloadGroup.whole(g.id, of: center.items, under: effective), n = g.items.count
        let count = whole.count == n ? tr("{count} downloads", ["count": n]) : tr("{visible} visible of {all} downloads", ["visible": n, "all": whole.count])
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                RemoteImage(first.poster, width: 36, height: 54).frame(width: 36, height: 54).background(Theme.elevated).clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 3) {
                    Text(first.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(count + (saved > 0 ? "  ·  " + DownloadText.size(saved) : ""))
                        .font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.inkSubtle)
                }
                Spacer(minLength: 0)
                if selecting { tick(all) }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .contentShape(Rectangle())
            .onTapGesture { if selecting { withAnimation(Motion.quick) { all ? selected.subtract(g.items.map(\.id)) : selected.formUnion(g.items.map(\.id)) } } }
            .panelMenu {
                if whole.count == n { batch(g.items) } else {
                    PanelMenu(tr("Visible downloads ({visible} of {all})", ["visible": n, "all": whole.count]), systemImage: "line.3.horizontal.decrease") { batch(g.items) }
                    PanelMenu(tr("All {count} downloads for this series", ["count": whole.count]), systemImage: "list.and.film") { batch(whole) }
                }
            }
            VStack(spacing: 2) { ForEach(g.items) { d in row(d, inShow: true).id(d.id) } }
                .padding([.horizontal, .bottom], 6)
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
    }

    private func row(_ d: DownloadItem, inShow: Bool = false) -> some View {
        DownloadLine(center: center, item: d, inShow: inShow, focused: focus == d.id, selecting: selecting, selected: selected.contains(d.id),
                     menu: { AnyView(DownloadActions(model: model, center: center, item: d)) })
            .onTapGesture { if selecting { withAnimation(Motion.quick) { selected.formSymmetricDifference([d.id]) } } else { focus = d.id } }
            .panelMenu { if !selecting { DownloadActions(model: model, center: center, item: d) } }
    }

    private func tick(_ on: Bool) -> some View { SelectionTick(on: on) }

    @ViewBuilder private func batch(_ all: [DownloadItem]) -> some View {
        let pausing = all.filter { center.can($0).pause }, resuming = all.filter { center.can($0).resume }
        let retrying = all.filter { center.can($0).retry }, cancelling = all.filter { center.can($0).cancel }
        if !pausing.isEmpty { Button(tr("Pause {count} downloads", ["count": pausing.count]), systemImage: "pause") { center.run(.pause, on: pausing) } }
        if !resuming.isEmpty { Button(tr("Resume {count} downloads", ["count": resuming.count]), systemImage: "play") { center.run(.resume, on: resuming) } }
        if !retrying.isEmpty { Button(tr("Retry {count} downloads", ["count": retrying.count]), systemImage: "arrow.clockwise") { center.run(.retry, on: retrying) } }
        if !cancelling.isEmpty { Button(tr("Cancel {count} downloads", ["count": cancelling.count]), systemImage: "xmark") { cancelling.count == 1 ? center.run(.cancel, on: cancelling) : (asking = .init(what: .cancel, items: cancelling)) } }
        PanelRule()
        Button(tr("Delete {count} downloads", ["count": all.count]), systemImage: "trash", role: .destructive) { asking = .init(what: .delete, items: all) }
    }

    // MARK: Asking first

    private func deleteTitle(_ n: Int) -> String { n == 1 ? tr("Delete file") : tr("Delete files ({count})", ["count": n]) }
    private func question(_ a: Asking) -> String { a.what == .cancel ? tr("Cancel download") : deleteTitle(a.items.count) }

    private func message(_ a: Asking) -> String {
        // One needs no counting: its name says what goes.
        if a.items.count == 1 { return a.items[0].file.lastPathComponent }
        let scope = ""
        let said = a.what == .cancel ? tr("Cancel {count} downloads? Partial files are kept.\n\n{scope}", ["count": a.items.count, "scope": scope])
            : tr("Remove {count} downloads and delete their saved or partial files? Folders are kept.\n\n{details}", ["count": a.items.count, "details": scope])
        return said.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func perform(_ a: Asking) {
        center.run(a.what == .cancel ? .cancel : .delete, on: a.items)
    }

    // MARK: Keys

    private func step(_ by: Int) -> KeyPress.Result {
        let ids = groups.flatMap { $0.items.map(\.id) }
        guard !ids.isEmpty else { return .ignored }
        focus = ids[focus.flatMap(ids.firstIndex(of:)).map { min(max($0 + by, 0), ids.count - 1) } ?? 0]
        return .handled
    }

    private func main() {
        guard let d = focus.flatMap({ center[$0] }) else { return }
        if selecting { withAnimation(Motion.quick) { selected.formSymmetricDifference([d.id]) }; return }
        let can = center.can(d)
        if can.play { center.play(d) } else if can.pause { center.pause(d.id) } else if can.resume { center.resume(d.id) } else if can.retry { center.retry(d.id) }
    }
}

private extension View {
    func chip(on: Bool) -> some View {
        font(.system(size: 12.5, weight: .semibold)).padding(.horizontal, 13).frame(height: 30)
            .foregroundStyle(on ? .black : Theme.inkMuted)
            .background(Capsule().fill(on ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(Theme.fillWell)))
            .contentShape(Capsule())
    }
}

/// What can be done with one download, under its three dots or the right button (download-actions.tsx).
struct DownloadActions: View {
    let model: AppModel
    let center: DownloadCenter
    let item: DownloadItem

    var body: some View {
        let d = item, can = center.can(d)
        if can.play {
            let resumes = model.resumeMs(TitleRef(d), videoId: d.videoId) != nil
            if resumes { Button(tr("Resume playback"), systemImage: "play.fill") { center.play(d) } }
            Button(resumes ? tr("Play from beginning") : tr("Play"), systemImage: resumes ? "arrow.counterclockwise" : "play.fill") { center.play(d, fromStart: true) }
            PanelRule()
            Button(tr("Show in folder"), systemImage: "folder") { center.reveal(d) }
        }
        if can.pause { Button(tr("Pause download"), systemImage: "pause") { center.pause(d.id) } }
        if can.resume { Button(tr("Resume download"), systemImage: "play") { center.resume(d.id) } }
        if can.retry { Button(tr("Retry download"), systemImage: "arrow.clockwise") { center.retry(d.id) } }
        if can.cancel { Button(tr("Cancel download"), systemImage: "xmark") { center.cancel(d.id) } }
        PanelRule()
        Button(tr("Delete file"), systemImage: "trash", role: .destructive) { center.askDelete(d) }.disabled(!can.delete)
    }
}

extension DownloadCenter {
    /// Asks first, over whatever page is open. Its name says what goes.
    func askDelete(_ d: DownloadItem) {
        desk.ask { [self] close in
            ConfirmDialog(title: tr("Delete file"), text: d.file.lastPathComponent, action: tr("Delete file"), danger: true, go: { self.run(.delete, on: [d]) }, close: close)
        }
    }
}

private struct SelectionTick: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 19)).foregroundStyle(on ? Theme.ink : Theme.inkSubtle)
            .contentTransition(.symbolEffect(.replace)).padding(.horizontal, 6).transition(.opacity.combined(with: .scale(scale: 0.6)))
    }
}

/// One download: what it is, how far it is, and its buttons (download-row.tsx).
private struct DownloadLine: View {
    let center: DownloadCenter
    let item: DownloadItem
    let inShow: Bool
    let focused: Bool
    let selecting: Bool
    let selected: Bool
    let menu: () -> AnyView
    @State private var over = false

    var body: some View {
        HStack(spacing: 16) {
            picture
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(inShow ? episode : item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    if !inShow, let year = item.releaseInfo { Text(year).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                }
                .lineLimit(1)
                if item.active { bar.transition(.opacity) }
                Text(status).font(.system(size: 12).monospacedDigit()).foregroundStyle(item.status == .error ? Theme.danger : Theme.inkMuted).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if selecting { SelectionTick(on: selected) } else { buttons.transition(.opacity) }
        }
        .padding(inShow ? 8 : 12)
        .background(RoundedRectangle(cornerRadius: inShow ? 11 : 16).fill(fill))
        .contentShape(Rectangle())
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .animation(Motion.quick, value: focused)
        .opacity(center.removing.contains(item.id) ? 0.45 : 1)
    }

    private var fill: Color {
        if selected || focused { return Theme.raised }
        return inShow ? Theme.raised.opacity(over ? 0.55 : 0) : (over ? Theme.elevated : Theme.surface)
    }

    @ViewBuilder private var picture: some View {
        if inShow {
            RemoteImage(item.thumbnail ?? item.background, width: 80, height: 45).frame(width: 80, height: 45).background(Theme.elevated).clipShape(.rect(cornerRadius: 7))
        } else {
            RemoteImage(item.poster, width: 46, height: 69).frame(width: 46, height: 69).background(Theme.elevated).clipShape(.rect(cornerRadius: 8))
        }
    }

    private var episode: String {
        let n = tr("S{s} E{e}", ["s": item.season ?? 0, "e": item.episode ?? 0])
        return item.episodeName.map { "\(n) · \($0)" } ?? n
    }

    private var bar: some View {
        GeometryReader { g in
            Capsule().fill(Theme.fill)
            Capsule().fill(item.status == .paused ? Theme.inkMuted : Theme.accent).frame(width: g.size.width * max(0.02, item.ratio))
                .animation(.easeOut(duration: 0.4), value: item.ratio)
        }
        .frame(height: 5)
    }

    private var status: String {
        let speed = center.speeds[item.id] ?? 0
        let parts: [String] = switch item.status {
        case .downloading, .paused:
            [item.status == .paused ? tr("Paused") : "\(Int((item.ratio * 100).rounded(.down)))%",
             item.total.map { "\(DownloadText.size(item.received).isEmpty ? "0 KB" : DownloadText.size(item.received)) / \(DownloadText.size($0))" } ?? DownloadText.size(item.received),
             item.status == .paused ? "" : DownloadText.speed(speed), item.status == .paused ? "" : DownloadText.left(item, speed: speed)]
        case .done: [tr("Saved"), item.label ?? "", DownloadText.size(item.bytes)]
        case .error: [tr("Failed: {error}", ["error": item.error ?? tr("download error")])]
        case .canceled: [tr("Canceled")]
        case .interrupted: [tr("Interrupted: re-download to finish"), item.total.map { _ in "\(Int(item.ratio * 100))%" } ?? ""]
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var buttons: some View {
        let can = center.can(item)
        return HStack(spacing: 2) {
            if item.active {
                button(can.resume ? "play.fill" : "pause.fill", can.resume ? tr("Resume download") : tr("Pause download")) { can.resume ? center.resume(item.id) : center.pause(item.id) }
                button("xmark", tr("Cancel download")) { center.cancel(item.id) }
            } else {
                if can.play {
                    button("play.fill", tr("Play")) { center.play(item) }
                    button("folder", tr("Show in folder")) { center.reveal(item) }
                }
                if can.retry { button("arrow.clockwise", tr("Retry download")) { center.retry(item.id) } }
                button("trash", tr("Delete file")) { center.askDelete(item) }
            }
            PanelMenu { menu() } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).frame(width: 34, height: 34).contentShape(Circle()) }
                .buttonStyle(.plain).foregroundStyle(Theme.inkMuted).fixedSize().help(tr("More actions"))
        }
        .disabled(center.removing.contains(item.id))
    }

    private func button(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 14, weight: .medium)).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(BarButton(size: 34)).foregroundStyle(Theme.inkMuted).help(label).accessibilityLabel(label)
    }
}

/// Where downloads go (save-location.tsx).
private struct SaveLocation: View {
    let model: AppModel
    let center: DownloadCenter
    /// The settings themselves are not watched.
    @State private var folder: URL?
    @State private var each = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(center.settings.folder == nil ? tr("Saving to system default") : tr("Saving to")).font(Typeface.caption.weight(.semibold)).foregroundStyle(Theme.inkSubtle)
                Button { NSWorkspace.shared.open(center.folder) } label: {
                    Text((folder ?? center.folder).path(percentEncoded: false)).font(Typeface.body).foregroundStyle(Theme.ink).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
            }
            HStack {
                Button(tr("Change"), action: pick)
                if center.settings.folder != nil { Button(tr("Reset to default")) { set("") } }
            }
            Divider()
            Toggle(isOn: $each) {
                Text(tr("Organize downloads into folders"))
                Text(tr("Create a folder by movie or series name")).font(Typeface.small).foregroundStyle(Theme.inkMuted)
            }
            .toggleStyle(InkToggleStyle())
            .onChange(of: each) { _, on in if on != center.settings.folderPerTitle { model.change("downloadCreateFolders", .bool(on)) } }
        }
        .padding(18).frame(width: 330)
        .onAppear { folder = center.folder; each = center.settings.folderPerTitle }
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = center.folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        set(url.path(percentEncoded: false))
    }

    private func set(_ path: String) {
        model.change("downloadDir", .string(path))
        folder = center.folder
    }
}
