import AppKit
import HarborKit
import SwiftUI

/// The page Browse lays over a place.
struct BrowsePageView: View {
    let model: AppModel
    let session: BrowseSession
    let page: Page
    let active: Bool

    var body: some View {
        switch page {
        case .search: SearchScreen(model: model, session: session, active: active)
        case .list(let l): ListScreen(model: model, session: session, list: l, active: active)
        case .person(let p): PersonScreen(model: model, session: session, ref: p, active: active)
        case .people: PeopleScreen(model: model, session: session, active: active)
        case .saga(let s): SagaScreen(model: model, session: session, saga: s, active: active)
        case .collection(let id): MyCollectionScreen(model: model, session: session, id: id, active: active)
        case .facts: FactsScreen(model: model, active: active)
        case .queue: QueueScreen(model: model, session: session, active: active)
        case .curated(let id): CuratedScreen(model: model, session: session, id: id, active: active)
        case .award(let a): AwardScreen(model: model, session: session, award: a, active: active)
        case .brands(let kind): BrandsScreen(model: model, session: session, kind: kind, active: active)
        case .service(let s): ServiceScreen(model: model, session: session, service: s, active: active)
        case .profile(let h): ProfileScreen(model: model, handle: h, active: active)
        case .editProfile: EditProfileScreen(model: model, active: active)
        case .stats: StatsScreen(model: model, session: session, active: active)
        case .group(let id): GroupScreen(model: model, session: session, id: id, active: active)
        case .groupList(let a, let name): GroupListScreen(model: model, session: session, address: a, name: name, active: active)
        case .folder(let source, let id): FolderScreen(model: model, session: session, source: source, id: id, active: active)
        case .folderList(let source, let id, let list): FolderListScreen(model: model, session: session, source: source, folder: id, list: list, active: active)
        case .addon(let a): AddonPage(model: model, addon: a, active: active)
        case .addonOrder: AddonOrderPage(model: model, active: active)
        case .sports(let s): SportsScreenView(model: model, screen: s, active: active)
        case .episode(let e): EpisodeScreen(model: model, session: session, ref: e, active: active).id(e)
        case .title, .sources: EmptyView()
        }
    }
}

/// The search box in the window's corner, on every page. A child has none.
struct SearchBox: ViewModifier {
    let model: AppModel

    /// Read the other way than the Mac, the box's side is the one with the window's buttons.
    private var against: Bool { (model.language == "ar") != (NSApp.userInterfaceLayoutDirection == .rightToLeft) }

    func body(content: Content) -> some View {
        if model.active?.kid == false, let search = model.browse?.search {
            content
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 10) {
                        BarBox(model: model, search: search)
                        if !model.playerCovers, model.trailer == nil, PartyButton.shown(model.extras.party) { PartyButton(party: model.extras.party).transition(.opacity) }
                    }
                    .environment(\.layoutDirection, model.language == "ar" ? .rightToLeft : .leftToRight)
                    .animation(Motion.quick, value: PartyButton.shown(model.extras.party))
                    .padding(.top, 8).padding(.trailing, against ? 92 : Theme.pageInset).ignoresSafeArea(.container, edges: .top)
                }
                .onChange(of: search.text) { _, t in if !t.isEmpty, model.pages.last?.page != .search { model.openSearch() } }
                .onChange(of: model.pages.contains { $0.page == .search }) { _, open in if !open { search.text = "" } }
        } else { content }
    }

}

/// Drawn beneath the window's bar and not an item of it: the bar runs the Mac's way, whichever way
/// the app is read, and keeps its own search nearer to the window's edge than the page's words are.
private struct BarBox: View {
    let model: AppModel
    @Bindable var search: SearchModel
    @FocusState private var focused: Bool

    var body: some View {
        // Settings has a search of its own, and tiles that fill the window have no room for one.
        let there = !model.center.isOpen && model.playback == nil && !(model.wide && model.pages.isEmpty)
        return HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkMuted)
            TextField(tr("Search"), text: $search.text)
                .textFieldStyle(.plain).fieldSide().tint(.white).focused($focused)
                .onSubmit(submit)
                .onExitCommand { if search.text.isEmpty { model.back() } else { search.text = "" } }
            if !search.text.isEmpty {
                Button { search.text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSubtle) }
                    .buttonStyle(.plain).accessibilityLabel(tr("Clear"))
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .frame(width: 280, height: 36)
        .background {
            BarClicks { far in
                guard there else { return false }
                if far, !search.text.isEmpty { search.text = "" } else { model.openSearch() }
                return true
            }
        }
        .glassEffect(.regular, in: .capsule)
        .opacity(there ? 1 : 0)
        .disabled(!there)
        .animation(Motion.quick, value: there)
        .onChange(of: focused) { _, on in
            guard on, !model.searching else { return }
            // Come to by Tab, or handed on by the window when a page let go of the keyboard: that one is not for searching.
            if let e = NSApp.currentEvent, e.type == .keyDown, e.keyCode == 48 { model.openSearch() } else { focused = false }
        }
        .task(id: model.searching) {
            guard model.searching else { focused = false; return }
            // The page beneath loses the keyboard as this one's opens, and the box's with it: asked
            // for again. Not while it has it, which would end the typing.
            for wait in [0, 60, 300, 700] {
                guard (try? await Task.sleep(for: .milliseconds(wait))) != nil else { return }
                if !(NSApp.keyWindow?.firstResponder is NSTextView) { focused = false; focused = true }
            }
        }
    }

    /// Return opens the best match, or the person whose name was typed.
    private func submit() {
        guard !search.isEmpty, let ai = model.browse?.ai else { return }
        // With Shift, or while it is on already, the words are for the model.
        if ai.on || NSEvent.modifierFlags.union(NSApp.currentEvent?.modifierFlags ?? []).contains(.shift) { withAnimation(Motion.quick) { ai.on = true }; ai.ask(); return }
        search.remember()
        let q = search.text.trimmingCharacters(in: .whitespaces)
        if let p = search.people.first(where: { $0.name.caseInsensitiveCompare(q) == .orderedSame }), search.top?.name.caseInsensitiveCompare(q) != .orderedSame { model.open(.person(p), from: nil) } else if let t = search.top ?? search.groups.first?.items.first { model.open(t) }
    }
}

extension View {
    /// A field's words start at the side the language is read from; the system would take the Mac's.
    func fieldSide() -> some View { modifier(FieldSide()) }
}

private struct FieldSide: ViewModifier {
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        let mac: LayoutDirection = NSApp.userInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
        content.multilineTextAlignment(direction == mac ? .leading : .trailing).environment(\.layoutDirection, mac)
    }
}

/// The window's bar takes the clicks on what is beneath it, so what stands there gets its own from here.
struct BarClicks: NSViewRepresentable {
    /// With whether it was at the end of the box, where its cross is. True when it was used.
    let clicked: (Bool) -> Bool

    func makeNSView(context: Context) -> Spot { Spot() }
    func updateNSView(_ view: Spot, context: Context) { view.clicked = clicked }
    static func dismantleNSView(_ view: Spot, coordinator: ()) { view.stop() }

    final class Spot: NSView {
        var clicked: (Bool) -> Bool = { _ in false }
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in
                nonisolated(unsafe) let e = e
                return MainActor.assumeIsolated { self?.takes(e) == true } ? nil : e
            }
        }

        private func takes(_ e: NSEvent) -> Bool {
            guard let window, e.window === window else { return false }
            let at = convert(e.locationInWindow, from: nil)
            guard bounds.contains(at) else { return false }
            let far = userInterfaceLayoutDirection == .rightToLeft ? at.x < 34 : at.x > bounds.width - 34
            // In a box that has the keyboard already a click places the caret or marks words.
            if !far, let words = window.firstResponder as? NSTextView, words.bounds.contains(words.convert(e.locationInWindow, from: nil)) {
                words.mouseDown(with: e)
                return true
            }
            return clicked(far)
        }

        func stop() { monitor.map(NSEvent.removeMonitor); monitor = nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

struct CollectionSheets: ViewModifier {
    @Bindable var model: AppModel

    func body(content: Content) -> some View {
        content
            .sheet(item: $model.editing) { draft in if let b = model.browse { CollectionEditor(model: model, session: b, draft: draft) } }
            .confirmationDialog(tr("Remove {name}?", ["name": model.deleting?.name ?? ""]), isPresented: Binding(get: { model.deleting != nil }, set: { if !$0 { model.deleting = nil } })) {
                Button(tr("Delete collection"), role: .destructive) { if let c = model.deleting { model.delete(c) } }
                Button(tr("Cancel"), role: .cancel) {}
            } message: { Text(tr("The titles in it stay where they are.")) }
    }
}
