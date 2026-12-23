import HarborKit
import SwiftUI

/// What is this title? (identify-modal.tsx): TMDB is searched, and the one picked is what it is from now on.
struct MatchDialog: View {
    let session: BrowseSession
    /// The name it has on the server or the disk.
    let file: String
    /// More than one file goes by it.
    var count = 1
    let done: (TitleMatch, ServerIdentity, _ movie: Bool) async -> Void
    let close: () -> Void
    @State private var movie: Bool
    @State private var words: String
    @State private var found: [TitleMatch]?
    @State private var picking: Int?
    @State private var lit: Int?
    @FocusState private var typing: Bool

    init(session: BrowseSession, file: String, count: Int = 1, words: String, movie: Bool, done: @escaping (TitleMatch, ServerIdentity, Bool) async -> Void, close: @escaping () -> Void) {
        self.session = session; self.file = file; self.count = count; self.done = done; self.close = close
        _movie = State(initialValue: movie)
        _words = State(initialValue: Browsing.searchWords(words))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("What is this title?"), text: count > 1 ? tr("{n} episodes · {file}", ["n": count, "file": file]) : file)
            HStack(spacing: 12) {
                PillPicker([(true, tr("Movie")), (false, tr("Series"))], value: $movie)
                PageSearchField(prompt: tr("Search TMDB…"), text: $words, focus: $typing)
            }
            results
            HStack { Spacer(); Button(tr("common.cancel"), action: close).buttonStyle(.setting) }
        }
        .frame(width: 540)
        .task { typing = true; try? await Task.sleep(for: .milliseconds(120)); typing = true }
        .task(id: "\(movie)\(words)") { await search() }
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.return) { if let m = found?.first(where: { $0.id == lit }) ?? found?.first { pick(m) }; return .handled }
        .onKeyPress(.escape) { close(); return .handled }
    }

    @ViewBuilder private var results: some View {
        if !session.hasKey {
            Text(tr("Add a TMDB key in Settings → Library to search.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if let found, found.isEmpty, !words.isEmpty {
                            Text(tr("No matches. Try a different search.")).font(Typeface.body).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity).padding(.vertical, 40)
                        }
                        ForEach(found ?? []) { m in line(m).id(m.id) }
                    }
                }
                .onChange(of: lit) { _, l in if let l { withAnimation(Motion.quick) { proxy.scrollTo(l) } } }
            }
            .frame(height: 380)
        }
    }

    private func line(_ m: TitleMatch) -> some View {
        let on = m.id == lit ?? found?.first?.id
        return Button { pick(m) } label: {
            HStack(spacing: 14) {
                RemoteImage(m.poster, width: 46, height: 69).frame(width: 46, height: 69).background(Theme.elevated).clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(m.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                        if let y = m.year { Text(verbatim: "\(y)").font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                        if picking == m.id { ProgressView().controlSize(.mini) }
                    }
                    if !m.overview.isEmpty { Text(m.overview).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised.opacity(on ? 1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(picking != nil)
        .onHover { if $0 { lit = m.id } }
    }

    private func move(_ by: Int) -> KeyPress.Result {
        guard let ids = found?.map(\.id), !ids.isEmpty else { return .handled }
        let at = lit.flatMap(ids.firstIndex) ?? 0
        lit = ids[min(max(at + by, 0), ids.count - 1)]
        return .handled
    }

    private func search() async {
        let q = words.trimmingCharacters(in: .whitespaces)
        guard session.hasKey, !q.isEmpty else { found = []; return }
        guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
        let list = (try? await session.browsing.matches(q, movie: movie)) ?? []
        guard !Task.isCancelled else { return }
        lit = nil
        withAnimation(Motion.quick) { found = list }
    }

    private func pick(_ m: TitleMatch) {
        guard picking == nil else { return }
        picking = m.id
        Task {
            await done(m, await session.browsing.identity(m, movie: movie), movie)
            close()
        }
    }
}
