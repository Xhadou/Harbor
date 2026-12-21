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

    func body(content: Content) -> some View {
        if model.active?.kid == false, let search = model.browse?.search {
            content
                // Without a title beside it the box would stand at the near end.
                .toolbar { ToolbarSpacer(.flexible) }
                .searchable(text: Bindable(search).text, placement: .toolbar, prompt: tr("Search"))
                .searchFocused($focused)
                .onSubmit(of: .search) { submit(search) }
                .onChange(of: focused) { _, on in if on { PlainField.apply(); model.openSearch() } else if model.searching { model.searching = false } }
                .onChange(of: model.searching) { _, on in if on != focused { focused = on } }
                .onChange(of: search.text) { _, t in if !t.isEmpty, model.pages.last?.page != .search { model.openSearch() } }
                .onChange(of: model.pages.contains { $0.page == .search }) { _, open in if !open { search.text = "" } }
                .toolbar(model.playback == nil ? .automatic : .hidden, for: .windowToolbar)
        } else { content }
    }

    /// Return opens the best match, or the person whose name was typed.
    private func submit(_ search: SearchModel) {
        guard !search.isEmpty else { return }
        search.remember()
        let q = search.text.trimmingCharacters(in: .whitespaces)
        if let p = search.people.first(where: { $0.name.caseInsensitiveCompare(q) == .orderedSame }), search.top?.name.caseInsensitiveCompare(q) != .orderedSame { model.open(.person(p), from: nil) } else if let t = search.top ?? search.groups.first?.items.first { model.open(t) }
    }
}

/// The system's search field without its blue: the ring goes, as the open page says the field has
/// the keyboard, and the caret is the colour of the words.
@MainActor private enum PlainField {
    static func apply() {
        for w in NSApp.windows {
            for case let item as NSSearchToolbarItem in w.toolbar?.items ?? [] {
                item.searchField.focusRingType = .none
                (item.searchField.currentEditor() as? NSTextView)?.insertionPointColor = .white
            }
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

extension AppModel {
    /// The window's own parts, its buttons and the search box, stand the way the language is read,
    /// whatever language the Mac is in. AppKit asks once, so this comes before the app starts and
    /// a change of language shows there at the next launch.
    public static func mirrorWindow(environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard Words.normalize(environment["HARBOR_DEV_LANGUAGE"] ?? DefaultsStore().string("uiLanguage")) == "ar" else { return }
        let d = UserDefaults.standard, own = d.volatileDomain(forName: UserDefaults.argumentDomain)
        d.setVolatileDomain(own.merging(["AppleTextDirection": true, "NSForceRightToLeftWritingDirection": true]) { _, new in new }, forName: UserDefaults.argumentDomain)
    }
}
