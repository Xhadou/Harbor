import HarborKit
import SwiftUI

extension TitleCollection.Item {
    init(ref t: TitleRef) { self.init(id: t.id, type: t.type, name: t.name, poster: t.poster) }
}

extension TitleCollection {
    var titles: [TitleRef] { items.compactMap(\.meta).map(TitleRef.init) }
    /// The picture its owner chose, or the first title's.
    var cover: String? { coverImage ?? bgImage ?? titles.lazy.compactMap(\.backdrop).first }
}

/// Why a change to a collection didn't happen, in words.
enum CollectionWords {
    static func why(_ f: MyCollections.Failure) -> String {
        switch f {
        case .unreadable: tr("Your collections couldn't be read, so nothing was changed.")
        case .missing: tr("This collection is no longer here.")
        case .full: tr("It is full. Take something out first.")
        case .invalid: tr("Give it a name first.")
        }
    }
}

/// One of the profile's collections: its cover, or the first of its posters side by side.
struct MineCard: View {
    let collection: TitleCollection
    let width: CGFloat
    let lit: Bool

    var body: some View {
        let height = (width * 9 / 16).rounded()
        let posters = collection.coverImage == nil ? Array(collection.titles.compactMap(\.poster).prefix(3)) : []
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Theme.elevated
                if posters.count == 3 {
                    HStack(spacing: 2) {
                        ForEach(Array(posters.enumerated()), id: \.offset) { _, p in
                            CardPicture(p, width: width / 3, height: height).frame(width: (width - 4) / 3, height: height).clipped()
                        }
                    }
                } else if let art = collection.cover {
                    CardPicture(art, width: width, height: height).frame(width: width, height: height)
                } else {
                    Image(systemName: "rectangle.stack").font(.system(size: 28, weight: .light)).foregroundStyle(Theme.inkSubtle)
                }
            }
            .frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(collection.name).font(Typeface.cardTitle).foregroundStyle(lit ? Theme.ink : Theme.ink.opacity(0.92))
                Text(tr("{n} titles", ["n": collection.items.count])).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1)
            .frame(width: width, height: CardSizes.words, alignment: .topLeading)
            .belowLift(lit, width: width, height: height)
        }
    }
}

struct MineMenu: View {
    let model: AppModel
    let collection: TitleCollection

    var body: some View {
        Button(tr("Open"), systemImage: "rectangle.stack") { model.open(.collection(collection.id), from: nil) }
        Button(tr("Edit"), systemImage: "pencil") { model.edit(collection) }
        if model.extras.social.on { Button(tr("Send to a friend"), systemImage: "paperplane") { model.send(collection) } }
        Divider()
        Button(tr("Delete collection"), systemImage: "trash", role: .destructive) { model.deleting = collection }
    }
}

/// One of the profile's collections in full: its titles, in its order, which dragging changes.
struct MyCollectionScreen: View {
    let model: AppModel
    let session: BrowseSession
    let id: String
    let active: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @State private var over: String?
    @FocusState private var focused: Bool

    private var collection: TitleCollection? { session.mine.first { $0.id == id } }

    @Environment(\.cardLook) private var look

    var body: some View {
        let titles = collection?.titles ?? [], target = over
        UnderPage(model: model, nav: nav, active: active && model.editing == nil, focused: $focused, lines: { [.init(row: "items", items: collection?.titles.map(\.id) ?? [], columns: shape.columns)] }) { sizes in
            let _ = (shape.columns = sizes.columns)
            if let c = collection {
                ArtHead(art: c.cover, title: c.name, note: ([tr("{n} titles", ["n": c.items.count])] + c.tags).joined(separator: " · "), text: c.description) {
                    if let first = titles.first(where: { !session.isWatched($0) }) ?? titles.first {
                        Button { model.playTitle(first) } label: { Label(tr("Play {name}", ["name": first.name]), systemImage: "play.fill") }.buttonStyle(OnArtButton(primary: true))
                    }
                    Button { model.edit(c) } label: { Label(tr("Edit"), systemImage: "pencil") }.buttonStyle(OnArtButton())
                    if model.extras.social.on { Button { model.send(c) } label: { Label(tr("Send to a friend"), systemImage: "paperplane") }.buttonStyle(OnArtButton()) }
                    Button { model.openSearch() } label: { Label(tr("Add titles"), systemImage: "plus") }.buttonStyle(OnArtButton())
                }
                if titles.isEmpty {
                    PageNote(symbol: "plus.rectangle.on.rectangle", title: tr("Nothing here yet."), text: tr("Search for a title, then pick this collection from its card's menu."))
                } else {
                    grid(c, titles, target, sizes).padding(.top, 8)
                }
            }
        }
        .onAppear { nav.onDwell = { i in if let t = collection?.titles.first(where: { $0.id == i.item }) { session.rested(on: t) } } }
    }

    private func grid(_ c: TitleCollection, _ titles: [TitleRef], _ target: String?, _ sizes: CardSizes) -> some View {
        let w = sizes.gridPoster
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap, alignment: .top), count: sizes.columns), alignment: .leading, spacing: 24) {
            ForEach(Array(titles.enumerated()), id: \.element.id) { i, t in
                CardButton(id: CardID(row: "items", item: t.id), nav: nav, press: { rect in model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) }) }) { lit in
                    PosterCard(title: t, width: w, lit: lit, watched: session.isWatched(t), caption: c.numbered ? tr("Number {n}", ["n": i + 1]) : nil)
                        .frame(height: look.height(poster: w * 1.5), alignment: .top)
                        .contextMenu {
                            TitleMenu(model: model, session: session, title: t)
                            Divider()
                            Button(tr("Move earlier"), systemImage: "arrow.backward") { move(c, t.id, to: i - 1) }.disabled(i == 0)
                            Button(tr("Move later"), systemImage: "arrow.forward") { move(c, t.id, to: i + 1) }.disabled(i == titles.count - 1)
                            Button(tr("Take out of this collection"), systemImage: "minus.circle") { model.put(t, in: c, false) }
                        }
                }
                .opacity(target == t.id ? 0.55 : 1)
                .draggable(t.id) { RemoteImage(t.poster, width: 90, height: 135).frame(width: 90, height: 135).clipShape(.rect(cornerRadius: 8)) }
                .dropDestination(for: String.self) { dropped, _ in
                    guard let from = dropped.first, titles.contains(where: { $0.id == from }) else { return false }
                    move(c, from, to: i)
                    return true
                } isTargeted: { on in withAnimation(Motion.quick) { over = on ? t.id : over == t.id ? nil : over } }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .id("items")
    }

    private func move(_ c: TitleCollection, _ item: String, to: Int) {
        var order = c.items.map(\.id)
        guard let from = order.firstIndex(of: item), from != to, order.indices.contains(to) else { return }
        order.insert(order.remove(at: from), at: to)
        do throws(MyCollections.Failure) {
            _ = try session.collections.reorder(c.id, order)
            withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { session.reloadCollections() }
            model.collectionsOnHome()
        } catch { model.say(CollectionWords.why(error), "exclamationmark.triangle") }
    }
}

// MARK: Editing

/// A collection being made or changed. Nothing is written until it is saved.
public struct CollectionDraft: Identifiable, Hashable, Sendable {
    public let id = UUID()
    var of: String?
    var adding: TitleRef?
    var name = ""
    var about = ""
    var tags: [String] = []
    var numbered = false
    var cover: String?
    var pages: Set<CollectionRows.Page> = []

    init(adding: TitleRef? = nil) { self.adding = adding }

    init(_ c: TitleCollection, pages: Set<CollectionRows.Page>) {
        of = c.id; name = c.name; about = c.description ?? ""; tags = c.tags; numbered = c.numbered; cover = c.coverImage; self.pages = pages
    }
}

/// The sheet a collection is made and changed in: name, words, tags, numbers, cover, and the
/// pages it stands on as a row.
struct CollectionEditor: View {
    let model: AppModel
    let session: BrowseSession
    @State var draft: CollectionDraft
    @State private var tag = ""
    @State private var problem: String?
    @State private var picking = false
    @State private var reading = false
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field { case name, about, tag }

    private var titles: [TitleRef] { draft.of.flatMap { id in session.mine.first { $0.id == id }?.titles } ?? draft.adding.map { [$0] } ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(draft.of == nil ? tr("New collection") : tr("Edit collection")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 10) {
                field(tr("Name"), $draft.name, .name).onSubmit(save)
                field(tr("What it is about"), $draft.about, .about, lines: 3)
            }
            tags
            VStack(spacing: 0) {
                toggle(tr("Number the titles"), isOn: $draft.numbered)
                ForEach([(CollectionRows.Page.home, tr("Show as a row on Home")), (.movies, tr("Show as a row on Movies")), (.shows, tr("Show as a row on Shows")), (.anime, tr("Show as a row on Anime"))], id: \.0) { page, label in
                    Divider().overlay(Theme.fillWell)
                    toggle(label, isOn: Binding(get: { draft.pages.contains(page) }, set: { on in if on { draft.pages.insert(page) } else { draft.pages.remove(page) } }))
                }
            }
            .background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
            covers
            if let problem { Text(problem).font(Typeface.body).foregroundStyle(Theme.danger).transition(.opacity) }
            HStack {
                Spacer()
                Button(tr("Cancel")) { dismiss() }.buttonStyle(PillButton(large: true)).keyboardShortcut(.cancelAction)
                Button(draft.of == nil ? tr("Create") : tr("Save"), action: save).buttonStyle(PillButton(on: true, large: true)).keyboardShortcut(.defaultAction)
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(28)
        .frame(width: 520)
        .background(Theme.surface)
        .animation(Motion.quick, value: problem)
        .animation(Motion.quick, value: draft.tags)
        .onAppear { focus = .name }
    }

    private func field(_ prompt: String, _ text: Binding<String>, _ f: Field, lines: Int = 1) -> some View {
        TextField("", text: text, prompt: Text(prompt).foregroundStyle(Theme.inkSubtle), axis: lines > 1 ? .vertical : .horizontal)
            .textFieldStyle(.plain).fieldSide()
            .tint(Theme.ink)
            .font(.system(size: 14))
            .lineLimit(lines, reservesSpace: lines > 1)
            .focused($focus, equals: f)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(focus == f ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 10))
            .animation(Motion.quick, value: focus)
            .accessibilityLabel(prompt)
    }

    private func toggle(_ label: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(label).font(Typeface.body).foregroundStyle(Theme.ink)
            Spacer(minLength: 12)
            WhiteSwitch(on: isOn.wrappedValue) { isOn.wrappedValue.toggle() }.scaleEffect(0.86, anchor: .trailing).accessibilityLabel(label)
        }
        .padding(.leading, 14).padding(.trailing, 12).frame(height: 40)
    }

    private var tags: some View {
        VStack(alignment: .leading, spacing: 8) {
            if draft.tags.count < MyCollections.mostTags { field(tr("Add a tag"), $tag, .tag).onSubmit(addTag) }
            if !draft.tags.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(draft.tags, id: \.self) { t in
                            Button { draft.tags.removeAll { $0 == t } } label: {
                                HStack(spacing: 5) { Text(t); Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.inkMuted) }
                            }
                            .buttonStyle(PillButton())
                            .accessibilityLabel(tr("Remove {name}", ["name": t]))
                        }
                    }
                }
                .scrollIndicators(.never)
                .transition(.opacity)
            }
        }
    }

    private var covers: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Cover image")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    cover(nil)
                    fromFile
                    if let own = draft.cover, !titles.contains(where: { $0.backdrop == own }) { cover(own).transition(.opacity) }
                    if titles.count > 1 { ForEach(titles) { t in if let art = t.backdrop { cover(art) } } }
                }
            }
            .scrollIndicators(.never)
            .frame(height: 68)
        }
    }

    private var fromFile: some View {
        Button { picking = true } label: {
            VStack(spacing: 6) {
                Image(systemName: "photo.badge.plus").font(.system(size: 15, weight: .medium))
                Text(tr("Choose a file")).font(Typeface.small).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 6)
            .foregroundStyle(Theme.inkMuted)
            .frame(width: 120, height: 68)
            .background(Theme.elevated, in: .rect(cornerRadius: 8))
            .opacity(reading ? 0.4 : 1)
            .overlay { if reading { ProgressView().controlSize(.small) } }
        }
        .buttonStyle(.plain)
        .disabled(reading)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.image]) { result in
            guard case .success(let file) = result else { return }
            withAnimation(Motion.quick) { reading = true; problem = nil }
            Task {
                let made = await CoverFile.address(file)
                withAnimation(Motion.quick) {
                    reading = false
                    if let made { draft.cover = made } else { problem = tr("That image could not be read.") }
                }
            }
        }
    }

    private func cover(_ art: String?) -> some View {
        let on = draft.cover == art
        return Button { withAnimation(Motion.quick) { draft.cover = art } } label: {
            ZStack {
                Theme.elevated
                if let art { CardPicture(art, width: 120, height: 68).frame(width: 120, height: 68) } else { Text(tr("Automatic")).font(Typeface.small).foregroundStyle(Theme.inkMuted).opacity(on ? 0 : 1) }
                if on {
                    Color.black.opacity(0.45)
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                }
            }
            .frame(width: 120, height: 68)
            .clipShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func addTag() {
        let t = MyCollections.tag(tag)
        tag = ""
        if !t.isEmpty, !draft.tags.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { draft.tags.append(t) }
        focus = .tag
    }

    private func save() {
        do throws(MyCollections.Failure) {
            let all = session.collections
            let id: String
            if let of = draft.of { id = of } else { id = try all.create(draft.name, items: draft.adding.map { [.init(ref: $0)] } ?? [], description: draft.about) }
            guard var c = all.collection(id) else { throw .missing }
            c.name = draft.name; c.description = draft.about; c.tags = draft.tags; c.numbered = draft.numbered; c.coverImage = draft.cover
            try all.save(c)
            let known = all.all.map(\.id)
            for p in CollectionRows.Page.allCases where session.collectionRows.pages(with: id).contains(p) != draft.pages.contains(p) {
                _ = try session.collectionRows.set(id, on: p, draft.pages.contains(p), known: known)
            }
            withAnimation(Motion.quick) { session.reloadCollections() }
            model.collectionsOnHome()
            session.refresh(draft.pages.union(draft.of == nil ? [] : [.movies, .shows, .anime]))
            dismiss()
            if draft.of == nil { model.say(draft.adding == nil ? tr("Created \"{name}\"", ["name": c.name]) : tr("Added to \"{name}\"", ["name": c.name]), "rectangle.stack") }
        } catch { problem = CollectionWords.why(error) }
    }
}
