import AppKit
import HarborKit
import SwiftUI

/// Where a service's key is made and what it is good for, as its dialog says it (provider-keys.tsx, debrid-tab.tsx).
struct KeyHelp {
    let lead: String
    let site: String
    let address: String
    var tail: String?
    /// A quiet word beside the key's name.
    var badge: String?
    var guide: KeyGuide?

    static func of(_ field: String) -> KeyHelp? { all[field] }

    private static let all: [String: KeyHelp] = [
        "tmdbKey": KeyHelp(lead: trKey("Highly recommended. This is what gives you the full Harbor experience: Popular, Trending, In Theaters, and per-service rails. Free at"),
                           site: "themoviedb.org/settings/api", address: "https://www.themoviedb.org/settings/api", tail: trKey("Use the v3 key, not the read access token."),
                           badge: trKey("Recommended"), guide: .tmdb),
        "omdbKey": KeyHelp(lead: trKey("Free at"), site: "omdbapi.com/apikey.aspx", address: "https://www.omdbapi.com/apikey.aspx",
                           tail: trKey("They email an activation link the first time. Click it, then come back and save.")),
        "tvdbKey": KeyHelp(lead: trKey("Episode titles, alternate names, network info, and the arc/DVD/absolute orderings. Layered on TMDB so the better source wins per field. Free for personal use at"),
                           site: "thetvdb.com/api-information", address: "https://thetvdb.com/api-information", tail: trKey("Choose the \"Less than $50k per year\" tier."), guide: .tvdb),
        "mdblistKey": KeyHelp(lead: trKey("Free key at"), site: "mdblist.com", address: "https://mdblist.com/preferences/",
                              tail: trKey("Adds Letterboxd and Trakt community ratings to detail pages, covering what OMDb misses.")),
        "fanartKey": KeyHelp(lead: trKey("Fills in where TMDB comes up empty (anime, older catalog). Free at"), site: "fanart.tv/get-an-api-key", address: "https://fanart.tv/get-an-api-key/",
                             tail: trKey("Use the \"personal\" key, not the project one.")),
        "rpdbKey": KeyHelp(lead: trKey("Paid plan at"), site: "ratingposterdb.com", address: "https://ratingposterdb.com",
                           tail: trKey("Once saved, every poster gets re-rendered with IMDb, Rotten Tomatoes, and Metacritic stamped on it.")),
        "aiSearchKey": KeyHelp(lead: trKey("Get a key at"), site: "openrouter.ai/keys", address: "https://openrouter.ai/keys"),
        "aiGroqKey": KeyHelp(lead: trKey("Get a key at"), site: "console.groq.com/keys", address: "https://console.groq.com/keys"),
        "jinaKey": KeyHelp(lead: trKey("Get a key at"), site: "jina.ai/reader", address: "https://jina.ai/reader", tail: trKey("Works without a key at low volume; add a key for higher quotas.")),
        "keenableKey": KeyHelp(lead: trKey("Get a key at"), site: "keenable.ai/console", address: "https://keenable.ai/console", tail: trKey("Works without a key at low volume; add a key for higher quotas.")),
        "theIntroDbKey": KeyHelp(lead: trKey("Optional. TheIntroDB answers without a key, but a key raises your rate limit so timing keeps arriving when you binge. Get one at"),
                                 site: "theintrodb.org", address: "https://theintrodb.org"),
        "rdKey": KeyHelp(lead: trKey("Get yours at"), site: "real-debrid.com/apitoken", address: "https://real-debrid.com/apitoken",
                         tail: trKey("Used to check cache and unrestrict links. Harbor never adds or removes anything on your account on its own.")),
        "tbKey": KeyHelp(lead: trKey("Get yours at"), site: "torbox.app/settings", address: "https://torbox.app/settings",
                         tail: trKey("Same read-only usage as Real-Debrid. Also lets you queue uncached sources from the play picker.")),
        "adKey": KeyHelp(lead: trKey("Get yours at"), site: "alldebrid.com/apikeys", address: "https://alldebrid.com/apikeys/"),
        "pmKey": KeyHelp(lead: trKey("Get yours at"), site: "premiumize.me/account", address: "https://www.premiumize.me/account"),
        "dlKey": KeyHelp(lead: trKey("Get yours at"), site: "debrid-link.com/webapp/apikey", address: "https://debrid-link.com/webapp/apikey",
                         tail: trKey("EU-hosted, fast cache check. Same read-only usage as the others.")),
    ]

    @MainActor var words: AttributedString {
        var link = AttributedString(site)
        link.link = URL(string: address)
        link.underlineStyle = .single
        link.foregroundColor = Theme.ink
        return AttributedString(tr(lead) + " ") + link + AttributedString("." + (tail.map { " " + tr($0) } ?? ""))
    }
}

/// How to get a key, step by step (tmdb-tutorial-modal.tsx, tvdb-tutorial-modal.tsx).
struct KeyGuide {
    struct Step { let title: String, body: String, picture: String; var note: String? }
    let title: String
    let about: String
    let open: String
    let address: String
    let steps: [Step]

    static let tmdb = KeyGuide(
        title: trKey("Get your free TMDB key"), about: trKey("Free forever for personal use. No payment, ever."),
        open: trKey("Open the TMDB API page"), address: "https://www.themoviedb.org/settings/api", steps: [
            Step(title: trKey("Open the TMDB API page"), body: trKey("Use the button below. If you are not signed in yet TMDB says you do not have permission, which is normal. Click the link in that message to sign in."), picture: "tmdb1"),
            Step(title: trKey("Sign in, or make an account"), body: trKey("Already have a TMDB login? Sign in and skip ahead. Otherwise press Register and fill in a username, password and email."), picture: "tmdb2"),
            Step(title: trKey("Prove you are human"), body: trKey("TMDB may show a captcha while you register. Complete it to carry on."), picture: "tmdb3"),
            Step(title: trKey("Your account needs activating"), body: trKey("Right after registering TMDB tells you the account is not active yet. Nothing is broken, the email is on its way."), picture: "tmdb4"),
            Step(title: trKey("Click Activate in the email"), body: trKey("Open the email TMDB sent to the address you registered with and press the activate button inside it. Check spam if it has not arrived."), picture: "tmdb5"),
            Step(title: trKey("Open your account settings"), body: trKey("Back on TMDB, click your avatar in the top right and choose Settings from the menu."), picture: "tmdb6"),
            Step(title: trKey("Choose API in the sidebar"), body: trKey("The settings page has a list down the left. Click API near the bottom."), picture: "tmdb7"),
            Step(title: trKey("Request a key"), body: trKey("You have no key yet, so TMDB asks you to request one. Follow the link to create it."), picture: "tmdb8"),
            Step(title: trKey("Say it is for personal use"), body: trKey("TMDB asks what the key is for. Choose Yes, this is for my own personal use only."), picture: "tmdbapi1"),
            Step(title: trKey("Accept the terms"), body: trKey("Confirm personal use once more and tick the box to agree to the API terms."), picture: "tmdbapi2"),
            Step(title: trKey("Fill in the details, then Subscribe"),
                 body: trKey("This is the part people get stuck on. None of it is checked and nothing is billed. Give the app any name, any URL, pick a type of use, and write a sentence for the summary. The contact fields can be anything real enough to look sensible. Tick the agreement and press Subscribe."),
                 picture: "tmdbapi3", note: trKey("For Application URL anything works, for example https://github.com/Xhadou/Harbor. TMDB never visits it.")),
            Step(title: trKey("That was the hard part"), body: trKey("TMDB confirms the key is created. Follow the link it gives you to see your API key details."), picture: "tmdbfinal"),
            Step(title: trKey("Copy your API Key"), body: trKey("Back on the API page, scroll to the bottom. Copy the value under API Key and paste it into Harbor. Harbor saves it on its own."),
                 picture: "tmdbdone", note: trKey("Take the short API Key at the very bottom, not the long API Read Access Token above it.")),
        ])

    static let tvdb = KeyGuide(
        title: trKey("Get your free TheTVDB key"), about: trKey("About a minute. Free for personal use."),
        open: trKey("Open TheTVDB"), address: "https://thetvdb.com/api-information", steps: [
            Step(title: trKey("Open TheTVDB API page"), body: trKey("Go to thetvdb.com/api-information and scroll to the bottom, past the pricing table. Press the green Get Started button."), picture: "tvdb1"),
            Step(title: trKey("Fill the form on the free tier"),
                 body: trKey("For Company / Project Revenue pick 'Less than $50k per year' (Free). Company or Project Name can be anything, like Harbor, and 'This is an application that is open sourced!' works for the description."),
                 picture: "tvdb2", note: trKey("Ignore the paid tiers. Personal use is free, you are not a company. Just pick the first option and keep going.")),
            Step(title: trKey("Press Submit"), body: trKey("Hit the green Submit button at the bottom of the form."), picture: "tvdb3"),
            Step(title: trKey("Copy your key"), body: trKey("The success page shows your secret API key in a box. Copy it (it is also saved in your TheTVDB dashboard), then paste it into the TVDB field in Harbor."), picture: "tvdb4"),
        ])
}

/// One step at a time, with its picture; the arrow keys turn them.
struct KeyGuideView: View {
    let guide: KeyGuide
    let back: () -> Void
    @State private var at = 0
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let step = guide.steps[at], last = at == guide.steps.count - 1
        VStack(alignment: .leading, spacing: 16) {
            DialogText(title: tr(guide.title), text: tr(guide.about))
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(at + 1)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.inkMuted).frame(width: 24, height: 24).background(Circle().fill(Theme.canvas))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr(step.title)).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                            Text(tr(step.body)).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).lineSpacing(2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    // The pictures are of pages in English, whatever the app's own direction.
                    ZStack {
                        Theme.canvas
                        if let i = BundledArt.image("guides/\(step.picture).png") { Image(nsImage: i).resizable().interpolation(.high).scaledToFit().accessibilityHidden(true) }
                    }
                    .frame(height: 230).clipShape(.rect(cornerRadius: 10))
                    if let note = step.note {
                        Label { Text(tr(note)).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                            .font(.system(size: 13)).foregroundStyle(Theme.ink)
                    }
                }
                .id(at)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: forward ? 36 : -36).combined(with: .opacity), removal: .offset(x: forward ? -36 : 36).combined(with: .opacity)))
            }
            .frame(height: 400, alignment: .top)
            HStack(spacing: 10) {
                Button(tr(guide.open)) { if let u = URL(string: guide.address) { NSWorkspace.shared.open(u) } }.buttonStyle(.setting)
                Spacer(minLength: 0)
                Text("\(at + 1) / \(guide.steps.count)").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                Button(tr("Back")) { at == 0 ? back() : turn(-1) }.buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(last ? tr("Done") : tr("Next")) { last ? back() : turn(1) }.buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 560)
    }

    private func turn(_ by: Int) {
        forward = by > 0
        withAnimation(Motion.quick) { at += by }
    }
}

extension EnvironmentValues {
    /// How each key's subscription stands, where an addon tells.
    @Entry var keyHealth: [String: ServiceHealth.Service] = [:]
}

extension ServiceHealth.Service {
    @MainActor var words: String {
        if status == .expired { return tr("Expired") }
        if let d = daysLeft { return tr("{n}d left", ["n": d]) }
        return switch status {
        case .active: tr("Active")
        case .expiring: tr("Expiring")
        default: tr("Unknown")
        }
    }

    @MainActor var colour: Color {
        switch status {
        case .expired: Theme.danger
        case .expiring: .orange
        case .active: .green
        case .unknown: Theme.inkSubtle
        }
    }
}

/// A coloured dot, and how long the subscription still runs.
struct HealthMark: View {
    let service: ServiceHealth.Service
    var quota = false
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(service.colour).frame(width: 7, height: 7)
            Text(([service.words] + (quota ? service.quotaUsedPercent.map { ["\($0)%"] } ?? [] : [])).joined(separator: " · ")).font(.system(size: 13, weight: .semibold)).foregroundStyle(service.colour)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
