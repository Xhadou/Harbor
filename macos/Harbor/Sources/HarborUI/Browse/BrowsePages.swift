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
        case .title, .sources: EmptyView()
        }
    }
}

/// The search box in the window's corner, on every page. A child has none.
struct SearchBox: ViewModifier {
    @Bindable var model: AppModel
    @FocusState private var focused: Bool

    /// The bar runs the Mac's way, whichever way the app is read, and always keeps its search on the
    /// far side of the sidebar's divider: read the other way that is over the sidebar.
    private var against: Bool { (model.language == "ar") != (NSApp.userInterfaceLayoutDirection == .rightToLeft) }

    func body(content: Content) -> some View {
        if model.active?.kid == false, let search = model.browse?.search {
            box(content, search)
                .onChange(of: focused) { _, on in if on { PlainField.apply(); model.openSearch() } else if model.searching { model.searching = false } }
                .onChange(of: model.searching) { _, on in if on != focused { focused = on } }
                .onChange(of: search.text) { _, t in if !t.isEmpty, model.pages.last?.page != .search { model.openSearch() } }
                .onChange(of: model.pages.contains { $0.page == .search }) { _, open in if !open { search.text = "" } }
                .toolbar(model.playback == nil ? .automatic : .hidden, for: .windowToolbar)
                // Settings has a search of its own.
                .onChange(of: model.center.isOpen, initial: true) { _, open in PlainField.show(!open) }
                // A change of language makes the bar's box anew.
                .task(id: against) {
                    if (try? await Task.sleep(for: .milliseconds(60))) != nil { PlainField.show(!model.center.isOpen) }
                }
        } else { content }
    }

    @ViewBuilder private func box(_ content: Content, _ search: SearchModel) -> some View {
        if against {
            content.overlay(alignment: .topTrailing) {
                if !model.center.isOpen, model.playback == nil { drawn(search).transition(.opacity) }
            }
        } else {
            content
                // Without a title beside it the box would stand at the near end.
                .toolbar { ToolbarSpacer(.flexible) }
                .searchable(text: Bindable(search).text, placement: .toolbar, prompt: tr("Search"))
                .searchFocused($focused)
                .onSubmit(of: .search) { submit(search) }
        }
    }

    /// The bar's box, drawn beside the window's buttons.
    private func drawn(_ search: SearchModel) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkMuted)
            TextField(tr("Search"), text: Bindable(search).text)
                .textFieldStyle(.plain).fieldSide().tint(.white).focused($focused)
                .onSubmit { submit(search) }
                .onExitCommand { if search.text.isEmpty { model.back() } else { search.text = "" } }
            if !search.text.isEmpty {
                Button { search.text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSubtle) }
                    .buttonStyle(.plain).accessibilityLabel(tr("Clear"))
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .frame(width: 280, height: 36)
        .glassEffect(.regular, in: .capsule)
        .padding(.top, 8)
        .padding(.trailing, 92)
        .ignoresSafeArea(.container, edges: .top)
    }

    /// Return opens the best match, or the person whose name was typed.
    private func submit(_ search: SearchModel) {
        guard !search.isEmpty else { return }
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

/// The system's search field without its blue: the ring goes, as the open page says the field has
/// the keyboard, and the caret is the colour of the words.
@MainActor private enum PlainField {
    private static var items: [NSSearchToolbarItem] { NSApp.windows.flatMap { $0.toolbar?.items ?? [] }.compactMap { $0 as? NSSearchToolbarItem } }

    static func apply() {
        for item in items {
            item.searchField.focusRingType = .none
            (item.searchField.currentEditor() as? NSTextView)?.insertionPointColor = .white
        }
    }

    static func show(_ on: Bool) {
        for item in items where item.isHidden == on {
            let field = item.searchField
            if on {
                field.alphaValue = 0
                item.isHidden = false
            }
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.25
                field.animator().alphaValue = on ? 1 : 0
            } completionHandler: { MainActor.assumeIsolated { if !on, field.alphaValue == 0 { item.isHidden = true } } }
        }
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
