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
