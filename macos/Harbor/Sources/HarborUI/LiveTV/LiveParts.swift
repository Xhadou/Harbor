import HarborKit
import SwiftUI

enum LiveWords {
    /// The time of day, as the Mac writes it.
    static func clock(_ ms: Int) -> String { Date(timeIntervalSince1970: Double(ms) / 1000).formatted(date: .omitted, time: .shortened) }

    static func left(_ endMs: Int, _ now: Int) -> String? {
        guard endMs > now else { return nil }
        let min = (endMs - now + 59_999) / 60_000
        if min >= 60 { return min % 60 == 0 ? tr("{h}h left", ["h": "\(min / 60)"]) : tr("{h}h {m}m left", ["h": "\(min / 60)", "m": "\(min % 60)"]) }
        return tr("{m}m left", ["m": "\(max(1, min))"])
    }

    static func ago(_ ms: Int, _ now: Int) -> String {
        let s = max(0, now - ms) / 1000
        if s < 60 { return tr("just now") }
        if s < 3600 { return tr("{m}m ago", ["m": "\(s / 60)"]) }
        if s < 86_400 { return tr("{h}h ago", ["h": "\(s / 3600)"]) }
        return tr("{d}d ago", ["d": "\(s / 86_400)"])
    }
}

/// "LIVE", as the released app has it on what is on now.
struct LiveBadge: View {
    var body: some View {
        Text(tr("Live")).font(.system(size: 10.5, weight: .bold)).textCase(.uppercase).foregroundStyle(.white)
            .padding(.horizontal, 7).frame(height: 20)
            .background(Theme.danger, in: .rect(cornerRadius: 5))
    }
}

/// How far a programme is.
struct OnBar: View {
    let done: Double
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(.black.opacity(0.4))
                Rectangle().fill(Theme.danger).frame(width: g.size.width * done)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A channel's mark whole within its frame, or its name's first letters until there is one.
struct ChannelLogo: View {
    let channel: LiveChannel
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            if let art = channel.art {
                RemoteImage(art, width: width, height: height, contentMode: .fit)
            } else {
                Text(verbatim: Self.letters(channel.name))
                    .font(.system(size: min(height * 0.62, 34), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.inkSubtle).lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }

    static func letters(_ name: String) -> String {
        let words = name.split { !$0.isLetter && !$0.isNumber }.prefix(2)
        return words.count > 1 ? words.compactMap(\.first).map(String.init).joined().uppercased() : String(words.first?.prefix(3) ?? "TV").uppercased()
    }
}

/// A channel: its mark or what is on, and under it the channel's name and the programme.
struct ChannelCard: View {
    let channel: LiveChannel
    let on: Programme?
    var next: Programme?
    /// The film or show it is.
    var title: LiveTitle?
    let now: Int
    let width: CGFloat
    let lit: Bool
    var favorite = false
    var pinned = false
    /// The programme leads and the channel stands under it: for a row of what is on.
    var programmeFirst = false
    /// On the first page: the channel's number, and the time of what comes next.
    var onFirstPage = false
    /// There is a guide, so there is a line for what comes next.
    var follows = false
    /// Its buttons stand where the marks are.
    var marksHidden = false

    nonisolated static func words(_ follows: Bool) -> CGFloat { follows ? 60 : 44 }
    nonisolated static func picture(_ width: CGFloat) -> CGFloat { (width * 9 / 16).rounded() }
    nonisolated static func height(_ width: CGFloat, follows: Bool) -> CGFloat { picture(width) + 8 + words(follows) }

    var body: some View {
        let h = Self.picture(width), left = on.flatMap { LiveWords.left($0.endMs, now) }
        let art = title?.picture ?? on?.icon.flatMap { LiveAddress.isWeb($0) ? $0 : nil }
        let name = programmeFirst || onFirstPage ? channel.name : title?.name ?? channel.name
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Theme.elevated
                if let art {
                    CardPicture(art, width: width, height: h).id(art).transition(.opacity)
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                    if channel.art != nil {
                        ChannelLogo(channel: channel, width: 44, height: 24).padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    }
                } else {
                    ChannelLogo(channel: channel, width: width * 0.54, height: h * 0.5)
                }
            }
            .frame(width: width, height: h)
            .overlay(alignment: .bottom) { if let on { OnBar(done: on.progress(now)) } }
            .overlay(alignment: .topLeading) {
                if pinned, !marksHidden { Image(systemName: "pin.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.inkMuted).padding(10).transition(.opacity) }
            }
            .overlay(alignment: .topTrailing) {
                if favorite, !marksHidden { Image(systemName: "star.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ink).padding(10).transition(.opacity) }
            }
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
            .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: programmeFirst ? on?.title ?? name : name).font(Typeface.cardTitle).foregroundStyle(Theme.ink)
                HStack(spacing: 5) {
                    if onFirstPage, let n = channel.number { Text(verbatim: n).monospacedDigit().foregroundStyle(Theme.inkSubtle).fixedSize() }
                    Text(verbatim: programmeFirst && on != nil ? channel.name : on?.title ?? channel.group ?? tr("No program info"))
                    if let left { Text(verbatim: "· \(left)").fixedSize().layoutPriority(1) }
                }
                .font(Typeface.cardCaption).foregroundStyle(Theme.inkMuted)
                if follows, let next {
                    Text(verbatim: onFirstPage ? "\(tr("Next {time}", ["time": LiveWords.clock(next.startMs)])) · \(next.title)" : "\(tr("Next:")) \(next.title)").font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle)
                }
            }
            .lineLimit(1)
            .frame(width: width, height: Self.words(follows), alignment: .topLeading)
            .belowLift(lit, width: width, height: h)
        }
        .frame(width: width, alignment: .leading)
        .animation(Motion.quick, value: favorite)
        .animation(Motion.quick, value: pinned)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tr("Play {name}", ["name": channel.name]))
    }
}

/// What a right click on a channel offers.
struct ChannelMenu: View {
    let live: LiveModel
    var browse: LiveBrowse?
    let channel: LiveChannel
    var details: (() -> Void)?

    var body: some View {
        Button(tr("Play"), systemImage: "play") { live.play(channel) }
        if let details { Button(tr("View details"), systemImage: "info.circle", action: details) }
        if let t = live.titles.title(channel, live.guide?.now(channel, live.now).current?.title) {
            Button(tr("View program details"), systemImage: t.type == "movie" ? "film" : "play.tv") { live.app.open(TitleRef(t.meta)) }
        }
        PanelRule()
        let kept = live.isFavorite(channel), pinned = live.isPinned(channel)
        Button(kept ? tr("Remove from favorites") : tr("Add to favorites"), systemImage: kept ? "star.slash" : "star") { live.toggleFavorite(channel) }
        Button(pinned ? tr("Unpin channel") : tr("Pin to top"), systemImage: pinned ? "pin.slash" : "pin") { live.togglePin(channel) }
        if let g = channel.group, browse != nil { Button(tr("Hide category"), systemImage: "eye.slash") { live.change { $0.toggleHidden(g) } } }
    }
}

/// Why a playlist didn't load, in words somebody can act on (channel-grid.tsx, classifyError).
struct LiveTrouble {
    let title: String
    let hint: String

    init(_ f: LiveFailure) {
        let m = f.message.lowercased()
        func has(_ s: String...) -> Bool { s.contains { m.contains($0) } }
        (title, hint) = switch true {
        case has("!doctype html", "<html"): (trKey("Provider returned a webpage, not a playlist"), trKey("Credentials are likely expired or the subscription is inactive. Edit the playlist URL above, or contact your provider."))
        case has("inactive", "expired", "banned", "disabled"): (trKey("Account is not active"), trKey("This Xtream account is expired, banned, or disabled on the provider side. Renew or confirm with your provider."))
        case has("auth failed", "rejected these credentials"): (trKey("Xtream login was rejected"), trKey("The server URL, username, or password is wrong. Edit the playlist and re-check the credentials your provider sent."))
        case has("non-json", "webpage instead"): (trKey("Provider did not return valid data"), trKey("The server replied with a webpage instead of Xtream data. The account may be expired, or the server URL is not an Xtream panel."))
        case has("401"): (trKey("Bad username or password"), trKey("The credentials in the URL are wrong. Edit the playlist and double check the username and password against what your provider sent."))
        case has("403"): (trKey("Provider blocked the request"), trKey("Your IP or device is blocked. Some providers geo restrict or limit how many devices can connect at once."))
        case has("404"): (trKey("Playlist URL not found"), trKey("The server responded but the playlist is not at that URL. Check for typos and verify with your provider."))
        case has("429"): (trKey("Provider is rate limiting"), trKey("Too many requests from your IP. Wait a minute and try again."))
        case has("503", "max-connections", "max connections"): (trKey("Provider refused service"), trKey("Most common cause: this account is at its max simultaneous connections. Close other devices and players using these credentials."))
        case has("did not respond", "gave up after", "timeout", "timed out"): (trKey("Server did not respond"), trKey("The playlist server is down or your network is blocking it. Try again in a few minutes."))
        case has("dns", "resolve"): (trKey("Could not resolve hostname"), trKey("The URL hostname is wrong or no longer exists. Many providers rotate domains; ask your provider for an updated playlist URL."))
        case has("refused"): (trKey("Connection refused"), trKey("The playlist server actively refused the connection."))
        case has("reset"): (trKey("Connection reset by server"), trKey("The server rejected the request. Some providers block generic clients; verify the credentials work in their official app first."))
        case has("network error", "unreachable"): (trKey("Could not reach playlist server"), trKey("The host did not respond. The URL may have expired (many providers rotate domains), the server is down, or your network is blocking it. Contact your provider for an updated URL."))
        case has("empty body", "empty response"): (trKey("Server returned an empty response"), trKey("The server is reachable but is not sending any data. Check the URL or contact your provider."))
        case has("no channels"): (trKey("Playlist contained no channels"), trKey("The URL is valid but the playlist is empty. The provider may be in maintenance, or the URL is misconfigured."))
        case has("80 mb"): (trKey("Playlist is too large"), trKey("Harbor caps playlists at 80 MB to stay responsive. Most providers offer a filtered URL with fewer channels."))
        default: (trKey("Could not load this playlist"), f.message)
        }
    }
}

struct LiveFailureView: View {
    let failure: LiveFailure
    let retry: () -> Void
    var edit: (() -> Void)?
    @State private var open = false
    @State private var copied = false

    var body: some View {
        let t = LiveTrouble(failure)
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.inkSubtle).padding(.bottom, 4)
            Text(tr(t.title)).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(tr(t.hint)).font(Typeface.lead).foregroundStyle(Theme.inkMuted).frame(maxWidth: 480)
            HStack(spacing: 10) {
                Button(tr("Try again"), action: retry).buttonStyle(PillButton(on: true, large: true))
                if let edit { Button(tr("Edit"), action: edit).buttonStyle(PillButton(large: true)) }
                Button(copied ? tr("Copied") : tr("Copy error")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(failure.message, forType: .string)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.4)); copied = false }
                }
                .buttonStyle(PillButton(large: true))
            }
            .padding(.top, 6)
            if t.hint != failure.message {
                Button { withAnimation(Motion.quick) { open.toggle() } } label: {
                    HStack(spacing: 5) { Text(tr("Technical details")); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0)) }
                        .font(Typeface.small).foregroundStyle(Theme.inkSubtle).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open { Text(verbatim: failure.message).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.inkSubtle).textSelection(.enabled).frame(maxWidth: 480).transition(.opacity) }
            }
            Text(tr("Heads up: most IPTV providers cap how many streams an account can run at the same time. If other devices or players are using these credentials, close them and try again."))
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle).frame(maxWidth: 480).padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .padding(.horizontal, Theme.pageInset)
    }
}
