import HarborKit
import SwiftUI

/// Everyone on this Harbor, side by side (profiles-strip.tsx): pressing one changes to it, pressing the one that is
/// on opens its page, as the pencil does.
struct ProfilesGrid: View {
    let model: AppModel
    @State private var plus = CGRect.zero

    var body: some View {
        let all = model.profiles.map(\.syncId) + (model.allows(.addProfiles) ? ["add"] : [])
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
            ForEach(model.profiles, id: \.syncId) { p in
                let on = p.syncId == model.active?.syncId, may = model.isMain || on
                let edit: (() -> Void)? = may ? { model.center.push(.profile(p.syncId)) } : nil
                Cell(id: p.syncId, all: all, on: on, label: on ? tr("Edit {name}", ["name": p.name]) : tr("Switch to {name}", ["name": p.name]), edit: edit, name: p.name) {
                    on ? edit?() : model.leaveProfile(for: p)
                } face: { over in
                    Avatar(profile: p, size: 72)
                        .background { Circle().fill(Color(css: p.color)).padding(-3) }
                        .scaleEffect(over ? 1.04 : 1)
                        .overlay(alignment: .bottomTrailing) {
                            if model.hasAnyPin(p) {
                                Image(systemName: "lock.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.ink)
                                    .frame(width: 24, height: 24).background(Theme.canvas, in: .circle).offset(x: 5, y: 5).accessibilityLabel(tr("PIN"))
                            }
                        }
                } mark: {
                    if on { Tag(text: tr("Active"), symbol: "checkmark") } else if p.isPrimary { Tag(text: tr("profile.primary")) }
                }
            }
            if model.allows(.addProfiles) {
                Cell(id: "add", all: all, on: false, label: tr("Add profile"), edit: nil, name: tr("Add")) { model.newProfile(from: plus) } face: { over in
                    Image(systemName: "plus").font(.system(size: 24, weight: .medium)).foregroundStyle(over ? Theme.ink : Theme.inkSubtle)
                        .frame(width: 78, height: 78).background(Theme.elevated, in: .circle)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { plus = $0 }
                        .padding(-3)
                } mark: { EmptyView() }
            }
        }
    }

    private struct Cell<Face: View, Mark: View>: View {
        let id: String
        let all: [String]
        let on: Bool
        let label: String
        let edit: (() -> Void)?
        let name: String
        let press: () -> Void
        @ViewBuilder let face: (Bool) -> Face
        @ViewBuilder let mark: Mark
        @Environment(\.settingsKeys) private var keys
        @State private var over = false
        @State private var frame = CGRect.zero

        var body: some View {
            let lit = keys?.lit == key(id), _ = keys?.refresh(key(id), press: press, step: step)
            Button(action: press) {
                VStack(spacing: 15) {
                    face(over || lit)
                    VStack(spacing: 8) {
                        Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.center).lineLimit(2)
                        mark.frame(minHeight: 22)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 21).padding(.bottom, 16).frame(maxWidth: .infinity, minHeight: 172, maxHeight: .infinity, alignment: .top)
                .background(Theme.ink.opacity(on ? 0.09 : over || lit ? 0.07 : 0.035), in: .rect(cornerRadius: 14))
                .contentShape(.rect(cornerRadius: 14))
            }
            .buttonStyle(.plain).accessibilityLabel(label)
            .overlay(alignment: .topTrailing) {
                if let edit { SettingIcon(symbol: "pencil", label: tr("Edit {name}", ["name": name]), action: edit).padding(6).opacity(over || lit || on ? 1 : 0.55) }
            }
            .onHover { over = $0 }
            .animation(Motion.quick, value: over).animation(Motion.quick, value: lit).animation(Motion.quick, value: on)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("settings")) } action: { frame = $0; tell() }
            .onAppear { tell() }
            .onDisappear { keys?.drop(key(id)) }
            .id(key(id))
        }

        private func key(_ id: String) -> String { "profile.\(id)" }
        private func tell() { keys?.place(key(id), .init(frame: frame, press: press, step: step)) }

        private func step(_ by: Int) {
            guard let i = all.firstIndex(of: id), all.indices.contains(i + by) else { return }
            keys?.lit = key(all[i + by])
        }
    }
}

/// What the primary has, ticked and brought into a profile that stands on its own.
struct ImportPanel: View {
    let model: AppModel
    let from: Profile
    let to: Profile
    let close: () -> Void
    @State private var bring = ProfileBring()
    @State private var theirs: ProfileSource?
    @State private var mine: ProfileSource?
    @State private var sure = false
    @State private var busy = false
    @State private var tall: CGFloat = 0
    @State private var keys = SpotKeys()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DialogText(title: tr("Import data from {name}", ["name": from.name]), text: tr("Areas where data already exists let you choose how to combine it."))
            ScrollViewReader { scroll in
                ScrollView {
                    rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in withAnimation(tall == 0 ? nil : Motion.quick) { tall = h } }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onAppear { keys.moved = { id in withAnimation(Motion.quick) { scroll.scrollTo(id) } } }
            }
            .frame(height: min(tall, 420))
            HStack(spacing: 10) {
                if sure { Text(tr("Import selected data?")).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).transition(.opacity) }
                Spacer()
                Button(tr("common.cancel"), action: back).buttonStyle(.setting).spot("cancel", radius: 10, press: back)
                Button(busy ? tr("Working…") : sure ? tr("common.confirm") : tr("Import"), action: go).buttonStyle(.settingMain).disabled(busy || bring.isEmpty)
                    .spot("go", on: !busy && !bring.isEmpty, radius: 10, press: go)
            }
        }
        .frame(width: 440)
        .animation(Motion.quick, value: sure)
        .onChange(of: bring) { sure = false }
        .focusable().focusEffectDisabled().focused($focused)
        .spotKeys(keys, start: "bring.settings", back: back)
        .task { await claimKeys($focused) }
        .task {
            async let a = model.source(of: from), b = model.source(of: to)
            let (them, me) = await (a, b)
            withAnimation(Motion.quick) { theirs = them; mine = me }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            BringRows(bring: $bring, source: theirs)
            if let theirs, let mine {
                let list = theirs.overlap(with: mine), addons = ProfileCopy.overlap(bring.addons, mine.addons)
                if bring.parts.contains(.watchlist), list > 0 { how(tr("Watchlist overlaps ({n})", ["n": list]), $bring.watchlistHow, "list") }
                if bring.parts.contains(.addons), addons > 0 { how(tr("Addons overlap ({n})", ["n": addons]), $bring.addonsHow, "addons") }
            }
        }
    }

    private func how(_ label: String, _ picked: Binding<ProfileCopy.How>, _ id: String) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity, alignment: .leading)
            Segments(options: [(.merge, tr("Merge")), (.replace, tr("Replace"))], picked: picked.wrappedValue) { picked.wrappedValue = $0 }
        }
        .padding(.horizontal, 4)
        .spot("how.\(id)", radius: 10) { picked.wrappedValue = picked.wrappedValue == .merge ? .replace : .merge }
        .transition(.opacity)
    }

    private func back() { if sure { sure = false } else if !busy { close() } }

    private func go() {
        guard !busy, !bring.isEmpty else { return }
        guard sure else { sure = true; return }
        busy = true
        Task {
            await model.bring(bring, from: from, to: to)
            close()
        }
    }
}

/// Whom the primary role goes to.
struct TransferPanel: View {
    let model: AppModel
    let others: [Profile]
    let close: () -> Void
    @State private var picked: String?
    @State private var busy = false
    @State private var keys = SpotKeys()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DialogText(title: tr("Transfer to another profile"), text: tr("It manages profiles and can't be deleted. Hand primary to another profile to delete this one."))
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(others, id: \.syncId) { p in
                        Card(on: picked == p.syncId, id: p.syncId, inset: 8, press: { picked = p.syncId }) {
                            HStack(spacing: 12) {
                                Avatar(profile: p, size: 32).background { Circle().fill(Color(css: p.color)).padding(-2) }
                                Text(p.name).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).opacity(picked == p.syncId ? 1 : 0)
                            }
                        }
                    }
                }
                .padding(1)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(CGFloat(others.count) * 56, 336))
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: leave).buttonStyle(.setting).disabled(busy).spot("cancel", radius: 10, press: leave)
                Button(busy ? tr("Transferring...") : tr("Transfer primary"), action: go).buttonStyle(.settingMain).disabled(busy || picked == nil)
                    .spot("go", on: !busy && picked != nil, radius: 10, press: go)
            }
        }
        .frame(width: 420)
        .focusable().focusEffectDisabled().focused($focused)
        .spotKeys(keys, start: others.first?.syncId, back: leave)
        .task { await claimKeys($focused) }
    }

    private func leave() { if !busy { close() } }

    private func go() {
        guard !busy, let p = others.first(where: { $0.syncId == picked }) else { return }
        busy = true
        Task { if await model.makePrimary(p) { close(); model.center.pop() } else { busy = false } }
    }
}
