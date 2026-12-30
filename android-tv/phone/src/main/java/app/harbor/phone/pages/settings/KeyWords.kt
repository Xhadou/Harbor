package app.harbor.phone.pages.settings

import app.harbor.core.base.trKey

/** Where a service's key is made and what it is good for (KeyWords.swift). */
internal class KeyHelp(val lead: String, val site: String, val address: String, val tail: String? = null, val badge: String? = null, val guide: KeyGuide? = null) {
    companion object {
        fun of(field: String): KeyHelp? = all[field]
    }
}

internal class GuideStep(val title: String, val body: String, val note: String? = null)

/** How to get a key, step by step, in the phone's words. */
internal class KeyGuide(val title: String, val about: String, val open: String, val address: String, val steps: List<GuideStep>)

private val tmdbGuide = KeyGuide(
    trKey("Get your free TMDB key"), trKey("Free forever for personal use. No payment, ever."), trKey("Open the TMDB API page"), "https://www.themoviedb.org/settings/api",
    listOf(
        GuideStep(trKey("Open the TMDB API page"), trKey("Use the button below. If you are not signed in yet TMDB says you do not have permission, which is normal. Tap the link in that message to sign in.")),
        GuideStep(trKey("Sign in, or make an account"), trKey("Already have a TMDB login? Sign in and skip ahead. Otherwise tap Register and fill in a username, password and email.")),
        GuideStep(trKey("Prove you are human"), trKey("TMDB may show a captcha while you register. Complete it to carry on.")),
        GuideStep(trKey("Your account needs activating"), trKey("Right after registering TMDB tells you the account is not active yet. Nothing is broken, the email is on its way.")),
        GuideStep(trKey("Tap Activate in the email"), trKey("Open the email TMDB sent to the address you registered with and tap the activate button inside it. Check spam if it has not arrived.")),
        GuideStep(trKey("Open your account settings"), trKey("Back on TMDB, tap your avatar in the top right and choose Settings from the menu.")),
        GuideStep(trKey("Choose API in the sidebar"), trKey("The settings page has a list down the left. Tap API near the bottom.")),
        GuideStep(trKey("Request a key"), trKey("You have no key yet, so TMDB asks you to request one. Follow the link to create it.")),
        GuideStep(trKey("Say it is for personal use"), trKey("TMDB asks what the key is for. Choose Yes, this is for my own personal use only.")),
        GuideStep(trKey("Accept the terms"), trKey("Confirm personal use once more and tick the box to agree to the API terms.")),
        GuideStep(trKey("Fill in the details, then Subscribe"), trKey("This is the part people get stuck on. None of it is checked and nothing is billed. Give the app any name, any URL, pick a type of use, and write a sentence for the summary. The contact fields can be anything real enough to look sensible. Tick the agreement and tap Subscribe."), trKey("For Application URL anything works, for example https://github.com/Xhadou/Harbor. TMDB never visits it.")),
        GuideStep(trKey("That was the hard part"), trKey("TMDB confirms the key is created. Follow the link it gives you to see your API key details.")),
        GuideStep(trKey("Copy your API Key"), trKey("Back on the API page, scroll to the bottom. Copy the value under API Key, paste it into Harbor and press Save."), trKey("Take the short API Key at the very bottom, not the long API Read Access Token above it.")),
    ),
)

private val tvdbGuide = KeyGuide(
    trKey("Get your free TheTVDB key"), trKey("About a minute. Free for personal use."), trKey("Open TheTVDB"), "https://thetvdb.com/api-information",
    listOf(
        GuideStep(trKey("Open TheTVDB API page"), trKey("Go to thetvdb.com/api-information and scroll to the bottom, past the pricing table. Tap the green Get Started button.")),
        GuideStep(trKey("Fill the form on the free tier"), trKey("For Company / Project Revenue pick 'Less than $50k per year' (Free). Company or Project Name can be anything, like Harbor, and 'This is an application that is open sourced!' works for the description."), trKey("Ignore the paid tiers. Personal use is free, you are not a company. Just pick the first option and keep going.")),
        GuideStep(trKey("Tap Submit"), trKey("Tap the green Submit button at the bottom of the form.")),
        GuideStep(trKey("Copy your key"), trKey("The success page shows your secret API key in a box. Copy it (it is also saved in your TheTVDB dashboard), then paste it into the TVDB field in Harbor.")),
    ),
)

private val emailed = trKey("They email an activation link the first time. Tap it, then come back and save.")
private val likeRealDebrid = trKey("Same read-only usage as Real-Debrid. Also lets you queue uncached sources when choosing what to play.")

private val all: Map<String, KeyHelp> = mapOf(
        "tmdbKey" to KeyHelp(lead = trKey("Highly recommended. This is what gives you the full Harbor experience: Popular, Trending, In Theaters, and per-service rails. Free at"),
                           site = "themoviedb.org/settings/api", address = "https://www.themoviedb.org/settings/api", tail = trKey("Use the v3 key, not the read access token."),
                           badge = trKey("Recommended"), guide = tmdbGuide),
        "omdbKey" to KeyHelp(lead = trKey("Free at"), site = "omdbapi.com/apikey.aspx", address = "https://www.omdbapi.com/apikey.aspx",
                           tail = emailed),
        "tvdbKey" to KeyHelp(lead = trKey("Episode titles, alternate names, network info, and the arc/DVD/absolute orderings. Layered on TMDB so the better source wins per field. Free for personal use at"),
                           site = "thetvdb.com/api-information", address = "https://thetvdb.com/api-information", tail = trKey("Choose the \"Less than $50k per year\" tier."), guide = tvdbGuide),
        "mdblistKey" to KeyHelp(lead = trKey("Free key at"), site = "mdblist.com", address = "https://mdblist.com/preferences/",
                              tail = trKey("Adds Letterboxd and Trakt community ratings to detail pages, covering what OMDb misses.")),
        "fanartKey" to KeyHelp(lead = trKey("Fills in where TMDB comes up empty (anime, older catalog). Free at"), site = "fanart.tv/get-an-api-key", address = "https://fanart.tv/get-an-api-key/",
                             tail = trKey("Use the \"personal\" key, not the project one.")),
        "rpdbKey" to KeyHelp(lead = trKey("Paid plan at"), site = "ratingposterdb.com", address = "https://ratingposterdb.com",
                           tail = trKey("Once saved, every poster gets re-rendered with IMDb, Rotten Tomatoes, and Metacritic stamped on it.")),
        "aiSearchKey" to KeyHelp(lead = trKey("Get a key at"), site = "openrouter.ai/keys", address = "https://openrouter.ai/keys"),
        "aiGroqKey" to KeyHelp(lead = trKey("Get a key at"), site = "console.groq.com/keys", address = "https://console.groq.com/keys"),
        "jinaKey" to KeyHelp(lead = trKey("Get a key at"), site = "jina.ai/reader", address = "https://jina.ai/reader", tail = trKey("Works without a key at low volume; add a key for higher quotas.")),
        "keenableKey" to KeyHelp(lead = trKey("Get a key at"), site = "keenable.ai/console", address = "https://keenable.ai/console", tail = trKey("Works without a key at low volume; add a key for higher quotas.")),
        "theIntroDbKey" to KeyHelp(lead = trKey("Optional. TheIntroDB answers without a key, but a key raises your rate limit so timing keeps arriving when you binge. Get one at"),
                                 site = "theintrodb.org", address = "https://theintrodb.org"),
        "rdKey" to KeyHelp(lead = trKey("Get yours at"), site = "real-debrid.com/apitoken", address = "https://real-debrid.com/apitoken",
                         tail = trKey("Used to check cache and unrestrict links. Harbor never adds or removes anything on your account on its own.")),
        "tbKey" to KeyHelp(lead = trKey("Get yours at"), site = "torbox.app/settings", address = "https://torbox.app/settings",
                         tail = likeRealDebrid),
        "adKey" to KeyHelp(lead = trKey("Get yours at"), site = "alldebrid.com/apikeys", address = "https://alldebrid.com/apikeys/"),
        "pmKey" to KeyHelp(lead = trKey("Get yours at"), site = "premiumize.me/account", address = "https://www.premiumize.me/account"),
        "dlKey" to KeyHelp(lead = trKey("Get yours at"), site = "debrid-link.com/webapp/apikey", address = "https://debrid-link.com/webapp/apikey",
                         tail = trKey("EU-hosted, fast cache check. Same read-only usage as the others.")),
)
