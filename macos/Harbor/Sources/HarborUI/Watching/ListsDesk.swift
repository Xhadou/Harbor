import HarborKit
import Observation
import SwiftUI

/// "Synced to AniList", over whatever is on screen (anilist-sync-toast.tsx).
struct SyncBadge: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let desk = model.extras.lists, at = model.setting("syncIndicatorPosition")?.string ?? "top-right", low = at.hasPrefix("bottom")
        ZStack {
            if let b = desk.badge {
                pill(b).transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: low ? 14 : -14)))
            }
        }
        .padding(.horizontal, 24).padding(.top, 64).padding(.bottom, 96)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Self.places[at] ?? .topTrailing)
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: desk.badge)
        .allowsHitTesting(false)
    }

    private static let places: [String: Alignment] = ["top-left": .topLeading, "top-right": .topTrailing, "bottom-left": .bottomLeading, "bottom-right": .bottomTrailing, "bottom-center": .bottom]

    private func pill(_ b: ListsDesk.Badge) -> some View {
        let (kicker, words) = Self.words(b)
        return HStack(spacing: 11) {
            ZStack {
                if case .syncing = b.what { ProgressView().controlSize(.small) } else {
                    Image(systemName: failed(b) ? "exclamationmark" : "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(failed(b) ? Theme.inkMuted : Theme.ink)
                }
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(kicker).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.inkSubtle)
                Text(words).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail).frame(maxWidth: 300, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            }
            .contentTransition(.opacity)
        }
        .padding(.leading, 14).padding(.trailing, 20).padding(.vertical, 9)
        .background(Theme.elevated.opacity(0.95), in: .capsule).shadow(color: .black.opacity(0.45), radius: 14, y: 8)
        .accessibilityElement(children: .combine)
    }

    private func failed(_ b: ListsDesk.Badge) -> Bool { if case .failed = b.what { true } else { false } }

    private static func words(_ b: ListsDesk.Badge) -> (String, String) {
        let mal = b.tracker == .mal
        func line(_ title: String, _ episode: Int) -> String { tr("{title} · Episode {episode}", ["title": title, "episode": episode]) }
        switch b.what {
        case .syncing(let t, let e, let again): return (again ? mal ? tr("Rewatching on MyAnimeList") : tr("Rewatching on AniList") : mal ? tr("Syncing to MyAnimeList") : tr("Syncing to AniList"), line(t, e))
        case .done(let t, let e, let again): return (again ? mal ? tr("Rewatched on MyAnimeList") : tr("Rewatched on AniList") : mal ? tr("Synced to MyAnimeList") : tr("Synced to AniList"), line(t, e))
        case .watching(let t): return (mal ? tr("Now watching on MyAnimeList") : tr("Now watching on AniList"), t)
        case .failed(_, let away):
            return (mal ? tr("MyAnimeList sync") : tr("AniList sync"), away ? mal ? tr("Couldn't reach MyAnimeList.") : tr("Couldn't reach AniList.") : mal ? tr("MAL did not confirm the update.") : tr("AniList did not confirm the update."))
        }
    }
}
