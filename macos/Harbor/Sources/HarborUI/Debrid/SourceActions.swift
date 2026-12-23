import AppKit
import HarborKit
import SwiftUI

/// Where a source would come from, in words (modern-row.tsx `Availability`), and how many share it.
@MainActor
func sourceNotes(_ s: ParsedStream, _ center: DebridCenter) -> [String] {
    let services = center.desk.services, torrent = TorrentSource(s.stream) != nil
    let names = { (has: [DebridSlug: Bool]) in services.filter { has[$0.slug] == true }.map(\.name).joined(separator: " + ") }
    let library = names(s.inLibrary), cached = names(s.cached)
    let seeders = torrent ? s.seeders.map { tr("{n} seeders", ["n": Int($0)]) } : nil
    var where_: String?
    if s.stream.opensPage { where_ = tr("External") }
    else if !library.isEmpty { where_ = tr("In your {providers} library", ["providers": library]) }
    else if !cached.isEmpty { where_ = tr("Cached on {providers}", ["providers": cached]) }
    else if center.isQueued(s) { where_ = tr("Queued on {provider}", ["provider": center.desk.fetcher?.name ?? tr("debrid")]) }
    else if torrent { where_ = services.isEmpty ? "P2P" : tr("Not cached yet") }
    return [where_, seeders].compactMap(\.self)
}

/// Beside a source while it is lit: its link to the clipboard, and a torrent no service holds told to one.
struct SourceActions: View {
    let model: AppModel
    let source: ParsedStream
    let shown: Bool
    @State private var copied = false

    static func has(_ s: ParsedStream, _ model: AppModel) -> Bool { model.active?.kid != true && s.stream.link != nil }

    var body: some View {
        let center = model.extras.debrids
        HStack(spacing: 6) {
            if center.canQueue(source), let service = center.desk.fetcher {
                let queued = center.isQueued(source), sending = center.sending == source.stream.infoHash?.lowercased()
                let words = tr(queued ? "Queued on {provider}" : sending ? "Sending to {provider}" : "Cache on {provider}", ["provider": service.name])
                button(queued ? "checkmark" : "icloud.and.arrow.down", words) { center.queue(source) }
                    .disabled(queued || sending).opacity(sending ? 0.5 : 1)
            }
            if let link = source.stream.link {
                let words = tr(copied ? "Copied to clipboard" : link.hasPrefix("magnet:") ? "Copy magnet link" : "Copy link")
                button(copied ? "checkmark" : link.hasPrefix("magnet:") ? "link.badge.plus" : "link", words) {
                    Clipboard.copy(link)
                    withAnimation(Motion.quick) { copied = true }
                    Task { try? await Task.sleep(for: .milliseconds(1400)); withAnimation(Motion.quick) { copied = false } }
                }
            }
        }
        .opacity(shown || copied ? 1 : 0)
        .animation(Motion.quick, value: shown)
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
    }

    private func button(_ symbol: String, _ words: String, _ press: @escaping () -> Void) -> some View {
        Button(action: press) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 32).background(Circle().fill(Theme.fill)).contentShape(Circle())
        }
        .buttonStyle(.plain).foregroundStyle(Theme.ink).help(words).accessibilityLabel(words)
    }
}

/// The same in the source's own menu.
struct SourceMenuItems: View {
    let model: AppModel
    let source: ParsedStream

    var body: some View {
        let center = model.extras.debrids
        if SourceActions.has(source, model) {
            PanelRule()
            if center.canQueue(source), let service = center.desk.fetcher {
                Button(tr(center.isQueued(source) ? "Queued on {provider}" : "Cache on {provider}", ["provider": service.name]), systemImage: "icloud.and.arrow.down") { center.queue(source) }
                    .disabled(center.isQueued(source) || center.sending != nil)
            }
            if let link = source.stream.link {
                Button(tr(link.hasPrefix("magnet:") ? "Copy magnet link" : "Copy link"), systemImage: "link") {
                    Clipboard.copy(link)
                    model.say(tr("Copied to clipboard"), "checkmark")
                }
            }
            if let page = source.stream.webAddress { Button(tr("Open in browser"), systemImage: "safari") { NSWorkspace.shared.open(page) } }
        }
    }
}

/// A service that couldn't say what it holds: some of its sources may be missing from the list.
struct DebridTroubleNote: View {
    let model: AppModel
    let again: () -> Void

    var body: some View {
        if let t = model.extras.debrids.troubles.first {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.title(t)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(tr("Some of your cached sources may be missing from this list. This is a debrid-side issue, not a problem with your subscription."))
                        .font(Typeface.small).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(tr("Recheck"), action: again).buttonStyle(.setting)
            }
            .padding(18)
            .background(Theme.raised.opacity(0.7), in: .rect(cornerRadius: 16))
            .padding(.bottom, 6)
            .transition(.opacity)
        }
    }

    static func title(_ t: DebridDesk.Trouble) -> String {
        let name = ["name": t.slug.name]
        return switch t.code {
        case "traffic-limit": tr("{name} is over its traffic or fair-use limit right now.", name)
        case "rate-limited": tr("{name} is rate-limiting Harbor right now.", name)
        case "unauthorized": tr("{name} rejected your API key.", name)
        case "not-premium": tr("Your {name} subscription looks expired.", name)
        case "upstream-unavailable": tr("{name} is temporarily unavailable (server error).", name)
        default: tr("{name} returned an error ({code}).", ["name": t.slug.name, "code": t.code])
        }
    }
}

/// The services stopped answering (debrid-down-modal.tsx).
struct DebridDownCard: View {
    let retry: () -> Void
    let back: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Text(tr("Debrid is down")).font(.system(size: 12, weight: .bold)).textCase(.uppercase).tracking(1.4)
                .foregroundStyle(Theme.danger).padding(.horizontal, 14).frame(height: 28).background(Theme.danger.opacity(0.18), in: .capsule)
            Text(tr("Your debrid service can't process this right now.")).font(.system(size: 40, weight: .bold)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 680)
            Text(tr("Stremio hits the same wall when this happens. Real-Debrid, TorBox, AllDebrid and Premiumize all have brief outages where they stop returning links. Wait a few minutes and try again, or check the service's status page."))
                .font(Typeface.lead).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 580)
            HStack(spacing: 12) {
                FilmPill(tr("Back"), prominent: false, action: back)
                FilmPill(tr("Try again"), prominent: true, action: retry)
            }
            .padding(.top, 4)
        }
        .foregroundStyle(.white).padding(40)
    }
}
