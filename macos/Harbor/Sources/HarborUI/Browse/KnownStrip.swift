import HarborKit
import Observation
import SwiftUI

/// The title a small poster stands for, told about in a card beside it (person-known-hover.tsx).
@MainActor
@Observable
final class KnownPeek {
    struct Open: Equatable { var title: TitleRef; var rect: CGRect }
    private(set) var open: Open?
    /// What was read of them, by their ids.
    private(set) var told: [String: Meta] = [:]
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// The poster it is for: moving on, the next one may come before the last one has gone.
    @ObservationIgnored private var holder: CardID?

    func enter(_ t: TitleRef, of id: CardID, now: Bool, model: AppModel, at rect: @escaping () -> CGRect?) {
        waiting?.cancel()
        holder = id
        waiting = Task { [weak self] in
            if !now { guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return } }
            guard let self, let rect = rect(), rect.width > 0 else { return }
            withAnimation(Motion.quick) { open = Open(title: t, rect: rect) }
            guard told[t.id] == nil, let m = try? await model.meta(t), !Task.isCancelled else { return }
            withAnimation(Motion.quick) { told[t.id] = m }
        }
    }

    func leave(_ id: CardID) {
        guard holder == id else { return }
        holder = nil
        waiting?.cancel()
        guard open != nil else { return }
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(90))) != nil else { return }
            withAnimation(Motion.quick) { self?.open = nil }
        }
    }

    func close() {
        holder = nil
        waiting?.cancel()
        if open != nil { withAnimation(Motion.quick) { open = nil } }
    }
}

/// Holds that card over the page: over the poster, or under it where there is no room.
struct KnownPeekLayer: View {
    let peek: KnownPeek
    @State private var tall: CGFloat = 270
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { g in
            if let open = peek.open {
                let at = g.frame(in: .global), w: CGFloat = 300, above = open.rect.minY - tall - 12 - at.minY
                KnownCard(title: open.title, told: peek.told[open.title.id])
                    .environment(\.layoutDirection, direction)
                    .frame(width: w)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                    .offset(x: max(12, min(open.rect.midX - w / 2 - at.minX, at.width - w - 12)), y: above >= 12 ? above : min(open.rect.maxY + 12 - at.minY, max(12, at.height - tall - 12)))
                    .id(open.title.id)
                    .transition(.opacity)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct KnownCard: View {
    let title: TitleRef
    let told: Meta?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                Theme.elevated
                CardPicture(told?.background ?? title.backdrop ?? title.poster, width: 300, height: 169).frame(width: 300, height: 169)
                LinearGradient(colors: [Theme.raised, .clear], startPoint: .bottom, endPoint: .top).frame(height: 70)
            }
            .frame(width: 300, height: 169)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                    if let y = title.releaseInfo ?? told?.releaseInfo { Text(y).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
                }
                .lineLimit(1)
                if let story = told?.description?.nilIfBlank { Text(story).font(.system(size: 12)).lineSpacing(2).foregroundStyle(Theme.inkMuted).lineLimit(3) }
                if let cast = told?.cast.prefix(3).joined(separator: ", ").nilIfBlank { Text(cast).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1) }
            }
            .padding(14)
        }
        .background(Theme.raised)
        .clipShape(.rect(cornerRadius: 14))
        .shadow(color: .black.opacity(0.6), radius: 26, y: 12)
        .preferredColorScheme(.dark)
    }
}

/// Small posters of what someone is known for, each opening its title (person-known-strip.tsx).
struct KnownStrip: View {
    let model: AppModel
    let nav: CardNav
    let row: String
    let titles: [TitleRef]
    /// The prize it won them, by the title's id.
    let prizes: [String: Award]
    let width: CGFloat
    let peek: KnownPeek

    static func item(_ i: Int) -> String { "known\(i)" }

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(titles.enumerated()), id: \.offset) { i, t in
                CardButton(id: CardID(row: row, item: Self.item(i)), nav: nav, press: { rect in peek.close(); model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) }) }) { lit in
                    KnownPoster(model: model, nav: nav, id: CardID(row: row, item: Self.item(i)), title: t, prize: prizes[t.id], width: width, lit: lit, peek: peek)
                }
                .accessibilityLabel(tr("Open {title}", ["title": t.name]))
            }
        }
    }
}

private struct KnownPoster: View {
    let model: AppModel
    let nav: CardNav
    let id: CardID
    let title: TitleRef
    let prize: Award?
    let width: CGFloat
    let lit: Bool
    let peek: KnownPeek
    @State private var place = Place()

    /// Read when the card comes, never watched.
    private final class Place { var rect: CGRect? }

    var body: some View {
        CardPicture(title.poster, width: width, height: width * 1.5)
            .frame(width: width, height: width * 1.5)
            .background(Theme.elevated)
            .overlay(alignment: .topLeading) {
                if let prize {
                    LaurelMark(award: prize, size: width * 0.42).shadow(color: .black.opacity(0.9), radius: 2, y: 1).padding(3)
                        .accessibilityHidden(false).accessibilityLabel(tr("{award} winner", ["award": prize.title])).transition(.opacity)
                }
            }
            .clipShape(.rect(cornerRadius: 6))
            .lift(lit, width: width)
            .onGeometryChange(for: CGRect?.self) { lit ? $0.frame(in: .global) : nil } action: { if let r = $0 { place.rect = r } }
            .onChange(of: lit) { _, on in if on { peek.enter(title, of: id, now: nav.justKeyed, model: model) { place.rect } } else { peek.leave(id) } }
            .onDisappear { peek.leave(id) }
    }
}
