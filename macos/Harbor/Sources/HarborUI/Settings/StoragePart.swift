import HarborKit
import SwiftUI

/// Settings › Storage: what Harbor keeps on this Mac and how to make room, the downloads by title and what becomes of
/// them (storage-panel.tsx).
struct StoragePart: View {
    let model: AppModel
    /// The caches as the page opens, never the downloads.
    @State private var ticked: Set<StorageDesk.Part.ID> = [.streams, .pictures, .lists]
    @State private var open: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var desk: StorageDesk { model.extras.storage }
    private var downloads: DownloadCenter { model.extras.downloads }

    var body: some View {
        // A child's profile has no Settings; should it ever get here, there is nothing to see.
        if desk.mayBeSeen {
            VStack(alignment: .leading, spacing: 34) {
                RingLayout { ring; list }
                let titles = desk.titles
                if !titles.isEmpty { saved(titles).transition(.opacity) }
                rules
            }
            .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: desk.titles)
            .task(id: downloads.items.map { "\($0.id) \($0.status)" }) {
                await desk.measure()
                // What is on its way grows.
                while downloads.activeCount > 0, (try? await Task.sleep(for: .seconds(3))) != nil { await desk.measure() }
            }
        }
    }

    // MARK: The ring

    private func bytes(_ id: StorageDesk.Part.ID) -> Int64 { desk.parts.first { $0.id == id }?.bytes ?? 0 }

    private var ring: some View {
        let known = !desk.parts.isEmpty
        return UsageRing(name: tr("Storage"), parts: StorageDesk.Part.ID.allCases.map { RingPart(id: $0.rawValue, name: $0.name, bytes: bytes($0), shade: $0.shade, pale: !ticked.contains($0)) },
                         total: known ? desk.parts.reduce(0) { $0 + $1.bytes } : nil, under: known ? tr("{size} still free", ["size": sizeWords(desk.free)]) : nil)
    }

    private var list: some View {
        let known = !desk.parts.isEmpty, chosen = desk.parts.reduce(0) { $0 + (ticked.contains($1.id) ? $1.goes : 0) }
        return VStack(spacing: 14) {
            SettingLines {
                ForEach(StorageDesk.Part.ID.allCases.filter { $0 != .settings }, id: \.self) { id in
                    let on = ticked.contains(id)
                    SettingLine(id: "storage.\(id)", title: id.name, words: 100, press: { flip(id) }, lead: { ShadeTick(shade: id.shade, on: on) }, control: { SizeText(known ? bytes(id) : nil) })
                        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
                }
                SettingLine(id: "storage.settings", title: tr("Settings are always kept"), quiet: true, words: 100, lead: { ShadeDot(shade: UsageShade.settings).frame(width: 21) },
                            control: { SizeText(known ? bytes(.settings) : nil) })
            }
            Button(action: clear) {
                HStack(spacing: 8) {
                    ZStack {
                        if desk.clearing { ProgressView().controlSize(.mini).transition(.opacity) } else { Image(systemName: "trash").transition(.opacity) }
                    }
                    .frame(width: 16)
                    Text(tr("Clear {size}", ["size": sizeWords(chosen)])).monospacedDigit().contentTransition(reduceMotion ? .opacity : .numericText(value: Double(chosen)))
                }
            }
            .buttonStyle(SettingButtonStyle(wide: true))
            .disabled(chosen == 0 || desk.clearing)
            .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: chosen)
            .animation(Motion.quick, value: desk.clearing)
        }
    }

    private func flip(_ id: StorageDesk.Part.ID) {
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { if ticked.remove(id) == nil { ticked.insert(id) } }
    }

    private func clear() {
        let ids = ticked, all = ids.contains(.downloads) ? downloads.items.filter { !desk.plays($0) } : []
        guard !all.isEmpty else { Task { await clear(ids) }; return }
        ask(DeleteQuestion(all, bytes: desk.parts.first { $0.id == .downloads }?.goes ?? 0, for: model.active?.syncId)) { await clear(ids) }
    }

    private func clear(_ ids: Set<StorageDesk.Part.ID>) async {
        let ok = await desk.clear(ids)
        if ids.contains(.streams), desk.streamsInUse {
            model.center.say(tr("The stream cache is in use. Stop what plays, and let torrent downloads finish."), bad: true)
        } else if !ok {
            model.center.say(ids == [.downloads] ? tr("Some downloads couldn't be deleted.") : tr("Could not clear this cache. Try again."), bad: true)
        }
    }

    // MARK: By title

    private func saved(_ titles: [SavedTitle]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(title: tr("Downloads, biggest first"))
            SettingLines { ForEach(titles) { t in title(t).geometryGroup().transition(.unroll(reduce: reduceMotion)) } }
        }
        .id("storage.titles")
    }

    private func title(_ t: SavedTitle) -> some View {
        let all = t.items.compactMap { downloads[$0] }.sorted { ($0.season ?? 0, $0.episode ?? 0) < ($1.season ?? 0, $1.episode ?? 0) }
        let first = all.first, show = first?.season != nil, unrolled = show && open.contains(t.id), plays = all.allSatisfy(desk.plays)
        let turn = { (on: Bool) in withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { if on { open.insert(t.id) } else { open.remove(t.id) } } }
        let go = { delete(all, name: t.name) }
        return VStack(spacing: 0) {
            SettingLine(id: "saved.\(t.id)", title: t.name,
                        desc: facts([show ? t.count > 1 ? tr("{n} episodes", ["n": t.count]) : first.flatMap(episodeWords) : nil,
                                     t.watched == 0 ? nil : t.watched == t.count ? tr("Watched") : tr("{n} watched", ["n": t.watched])]), words: 150,
                        press: show ? { turn(!unrolled) } : plays ? nil : go, step: show ? { turn($0 > 0) } : nil, lead: { SmallPoster(url: all.lazy.compactMap(\.poster).first) }) {
                if show {
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
                        .rotationEffect(.degrees(unrolled ? 180 : 0)).frame(width: 30).accessibilityHidden(true)
                }
                SizeText(t.bytes)
                SettingIcon(symbol: "trash", label: tr("Delete {name}", ["name": t.name]), danger: true, action: go).disabled(plays)
            }
            if unrolled {
                VStack(spacing: 0) {
                    ForEach(all) { d in
                        SettingLine(id: "saved.\(d.id)", title: episodeWords(d) ?? d.name, quiet: true, press: desk.plays(d) ? nil : { delete([d], name: t.name) }, lead: { EmptyView() }) {
                            if desk.isWatched(d) { Text(tr("Watched")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).transition(.opacity) }
                            SizeText(d.bytes)
                            SettingIcon(symbol: "trash", label: tr("Delete {name}", ["name": episodeWords(d) ?? d.name]), danger: true) { delete([d], name: t.name) }.disabled(desk.plays(d))
                        }
                        .transition(.unroll(reduce: reduceMotion))
                    }
                }
                .padding(.leading, SmallPoster.width + 14)
                .padding(.bottom, 8)
                .transition(.unroll(reduce: reduceMotion))
            }
        }
    }

    private func delete(_ all: [DownloadItem], name: String) {
        let left = all.filter { !desk.plays($0) }
        ask(DeleteQuestion(left, bytes: left.reduce(0) { $0 + $1.bytes }, of: name, for: model.active?.syncId)) { say(await desk.delete(left.map(\.id))) }
    }

    private func say(_ ok: Bool) { if !ok { model.center.say(tr("Some downloads couldn't be deleted."), bad: true) } }

    private func ask(_ q: DeleteQuestion, _ yes: @escaping () async -> Void) { model.center.confirm(q.title, q.text, tr("Delete"), yes) }

    // MARK: What becomes of them

    private var rules: some View {
        let amount = desk.watchedAmount
        let go = { ask(DeleteQuestion(desk.seen, bytes: amount.bytes, for: model.active?.syncId)) { say(await desk.deleteWatched()) } }
        return VStack(alignment: .leading, spacing: 12) {
            SettingHeading(title: tr("Downloads"))
            SettingLines {
                SettingLine(id: "storage.watched", title: tr("Delete what I've watched"), press: amount.count == 0 ? nil : go, lead: { EmptyView() }) {
                    Button(action: go) {
                        HStack(spacing: 8) {
                            Image(systemName: "trash")
                            Text(sizeWords(amount.bytes)).monospacedDigit().contentTransition(reduceMotion ? .opacity : .numericText(value: Double(amount.bytes)))
                        }
                    }
                    .buttonStyle(.setting).disabled(amount.count == 0)
                }
                ForEach(SettingsCatalog.downloadRules) { CatalogRow(model: model, row: $0) }
            }
        }
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: amount)
    }
}

/// What is asked before downloads go.
struct DeleteQuestion: Equatable {
    let title: String
    let text: String

    /// `of` is the show some of it belongs to.
    @MainActor init(_ all: [DownloadItem], bytes: Int64, of name: String? = nil, for who: String?) {
        let size = sizeWords(bytes)
        var lines: [String] = []
        if let only = all.first, all.count == 1 {
            title = tr("Delete {name}", ["name": only.name])
            lines.append(facts([episodeWords(only), size]))
        } else {
            title = tr("Delete {n} downloads, {size}?", ["n": all.count, "size": size])
            if let name { lines.append(name) }
        }
        if all.contains(where: { $0.saver != nil && $0.saver != who }) { lines.append(tr("Some of these were saved by other profiles.")) }
        text = lines.joined(separator: "\n")
    }
}

@MainActor private func episodeWords(_ d: DownloadItem) -> String? {
    guard let s = d.season, let e = d.episode else { return nil }
    return facts([tr("S{s} E{e}", ["s": s, "e": e]), d.episodeName])
}

extension StorageDesk.Part.ID {
    @MainActor var name: String {
        switch self {
        case .downloads: tr("Downloads")
        case .streams: tr("Stream cache")
        case .pictures: tr("Pictures")
        case .lists: tr("Lists and pages")
        case .settings: tr("Settings")
        }
    }

    var shade: Color {
        switch self {
        case .downloads: UsageShade.downloads
        case .streams: UsageShade.films
        case .pictures: UsageShade.pictures
        case .lists: UsageShade.lists
        case .settings: UsageShade.settings
        }
    }
}

// MARK: Rows that ask

extension SettingsCatalog {
    static let downloadRules: [SettingsRow] = [
        SettingsRow(id: "storage.rule", label: trKey("Delete by itself after watching"), desc: trKey("Only downloads this profile saved go by themselves."), control: .menu { _ in
            [(DeleteWatched.never, trKey("Never")), (.now, trKey("At once")), (.day, trKey("After a day")), (.week, trKey("After a week"))].map { SettingsOption(value: .string($0.0.rawValue), label: $0.1) }
        }, get: { .string($0.extras.storage.deletesWatched.rawValue) }, set: { model, v in if let rule = v.string.flatMap(DeleteWatched.init) { model.deleteWatched(rule) } }),
        SettingsRow(id: "storage.limit", label: trKey("Limit for all downloads"), control: .menu { _ in
            [SettingsOption(value: 0, label: trKey("No limit"))] + [25, 50, 100, 200, 500, 1000].map { SettingsOption(value: JSON($0), label: sizeWords(Int64($0) * 1_000_000_000), plain: true) }
        }, get: { JSON($0.extras.storage.downloadsLimit ?? 0) }, set: { $0.extras.storage.downloadsLimit = $1.looseInt },
        says: { $0.extras.storage.fits(nil) ? nil : tr(StorageDesk.waits) }),
    ]
}

extension AppModel {
    /// Where something would go at once, only after the viewer said yes to just that much.
    func deleteWatched(_ rule: DeleteWatched) {
        let desk = extras.storage, now = desk.goesNow(under: rule)
        guard now.count > 0 else {
            // More was watched since it was looked at.
            if !desk.setDeletesWatched(rule), desk.goesNow(under: rule).count > 0 { deleteWatched(rule) }
            return
        }
        center.confirm(tr("Delete by itself after watching"), tr("{size} you have already watched goes now.", ["size": sizeWords(now.bytes)]), tr("Delete")) { [self] in
            guard !desk.setDeletesWatched(rule, agreedTo: now) else { return }
            // Asked again with what it is now, once this question is away.
            Task { try? await Task.sleep(for: .milliseconds(300)); if center.isOpen { deleteWatched(rule) } }
        }
    }
}

// MARK: Pieces

/// A box of the part's own shade, filled where it is chosen.
private struct ShadeTick: View {
    let shade: Color
    let on: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 7).fill(shade.opacity(on ? 1 : 0))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(shade, lineWidth: 2))
            .overlay { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white).scaleEffect(on ? 1 : 0.5).opacity(on ? 1 : 0) }
            .frame(width: 21, height: 21)
            .animation(Motion.quick, value: on)
            .accessibilityHidden(true)
    }
}

struct ShadeDot: View {
    let shade: Color
    var body: some View { RoundedRectangle(cornerRadius: 4).fill(shade).frame(width: 11, height: 11).accessibilityHidden(true) }
}

/// A size at a row's end; nothing until it is known.
struct SizeText: View {
    let bytes: Int64?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ bytes: Int64?) { self.bytes = bytes }

    var body: some View {
        Text(bytes.map(sizeWords) ?? "").font(.system(size: 14)).monospacedDigit().foregroundStyle(Theme.inkMuted).lineLimit(1).fixedSize()
            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(bytes ?? 0)))
            .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: bytes)
    }
}

struct SmallPoster: View {
    let url: String?
    static let width: CGFloat = 34

    var body: some View {
        RemoteImage(url, width: Self.width, height: 51).frame(width: Self.width, height: 51).background(Theme.elevated).clipShape(.rect(cornerRadius: 6)).accessibilityHidden(true)
    }
}
