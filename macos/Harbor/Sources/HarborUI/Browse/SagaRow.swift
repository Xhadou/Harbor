import HarborKit
import SwiftUI

/// The film collections among rows of posters: posters themselves, which open as a title's does,
/// onto the trailer of the next film to watch (mac-collection-card.tsx).
struct SagaRow: View {
    let model: AppModel
    let session: BrowseSession
    let nav: CardNav
    let row: String
    let sizes: CardSizes
    @Environment(\.cardLook) private var look

    var body: some View {
        let sagas = session.sagas, tall = look.height(poster: sizes.poster * 1.5)
        let opened = look.previews && !session.isKid ? CGFloat(CardPreviewRules.width(posterHeight: Double(sizes.poster * 1.5))) : nil
        RowSlot(id: row, height: 22 + CardSizes.headGap + tall) {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("Collections"), all: { model.backToPlace(.collections) }, over: (nav, row))
                Strip(row: row, items: sagas.front, nav: nav, cell: sizes.poster, height: tall, opens: opened) { s, rect in
                    let wide = nav.previews.open == CardID(row: row, item: s.id)
                    nav.previews.stop()
                    model.open(.saga(s.saga), from: rect.map { wide ? PageOrigin(rect: $0, art: sagas.art(s.saga), aspect: 9 / 16) : PageOrigin(rect: $0, art: sagas.poster(s.saga) ?? sagas.art(s.saga)) })
                } card: { s, _, lit in
                    SagaPoster(model: model, saga: s, sagas: sagas, width: sizes.poster, lit: lit,
                               preview: opened.flatMap { nav.previews.open == CardID(row: row, item: s.id) ? .init(nav.previews, width: $0) : nil })
                }
                .onChange(of: opened == nil, initial: true) { _, shut in
                    nav.previews.model = model
                    let list = shut ? [] : sagas.front
                    // Nobody is asked about "c10": only what it looks like opened comes from here.
                    nav.previews.kinds[row] = .init(title: { id in
                        list.first { $0.id == id }.map { TitleRef(id: id, type: "movie", name: $0.saga.name, background: sagas.art($0.saga)) }
                    }, film: { id in
                        guard let s = list.first(where: { $0.id == id }) else { return nil }
                        return await sagas.film(s.saga) { session.isWatched($0) }?.film
                    })
                }
                .onDisappear { if nav.previews.open?.row == row { nav.previews.stop() } }
            }
        }
    }
}

private struct SagaPoster: View {
    let model: AppModel
    let saga: SagaItem
    let sagas: SagasModel
    let width: CGFloat
    let lit: Bool
    var preview: PosterCard.Opened?
    @Environment(\.cardLook) private var look
    @State private var found: SagasModel.Facts?
    @State private var next: SagasModel.Next?

    var body: some View {
        let s = saga.saga, height = width * 1.5, outer = preview?.width ?? width, poster = found?.poster ?? sagas.poster(s), wide = found?.backdrop ?? sagas.art(s)
        let films = (found?.count ?? sagas.count(s)).map { tr("{count} films", ["count": $0]) } ?? tr("Collection")
        let facts = preview == nil ? films : [films, (next ?? sagas.next(s))?.years].compactMap { $0 }.joined(separator: " · ")
        VStack(alignment: .leading, spacing: 8) {
            CardPicture(poster ?? wide, width: width, height: height).frame(width: width, height: height)
                .frame(width: outer, height: height)
                .overlay { if let preview { PreviewPicture(art: wide, previews: preview.previews, width: outer, height: height).transition(.opacity) } }
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: look.radius))
                .overlay(RoundedRectangle(cornerRadius: look.radius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
                .lift(lit, width: outer)
            if look.words {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(.system(size: 15 * look.titleScale, weight: .medium)).foregroundStyle(Theme.ink).opacity(lit ? 1 : 0.92)
                        Text(facts).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle)
                    }
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if let preview { buttons(preview.previews).padding(.top, 2).transition(.opacity) }
                }
                .frame(width: outer, height: look.wordsHeight, alignment: .topLeading)
                .belowLift(lit, width: outer, height: height)
            }
        }
        .overlay(alignment: .bottomLeading) { if let preview, !look.words { buttons(preview.previews).padding(12).transition(.opacity) } }
        .task { let f = await sagas.ask(s, poster: true); withAnimation(Motion.quick) { found = f } }
        .task(id: preview != nil) {
            // Looked up ahead of the card opening; asked again here where that took longer.
            guard preview != nil, let session = model.browse, let n = await sagas.film(s, watched: { session.isWatched($0) }), n != next else { return }
            withAnimation(Motion.quick) { next = n }
        }
    }

    private func buttons(_ previews: CardPreviews) -> some View {
        HStack(spacing: 8) {
            if let film = (next ?? sagas.next(saga.saga))?.film {
                Button { previews.stop(); model.playPreviewed(film) } label: { Label(model.playWord(film), systemImage: "play.fill") }.buttonStyle(PreviewButton(main: true)).transition(.opacity)
            }
            Button(tr("All films")) { previews.stop(); model.open(.saga(saga.saga)) }.buttonStyle(PreviewButton(main: false))
        }
        .lineLimit(1).fixedSize()
    }
}
