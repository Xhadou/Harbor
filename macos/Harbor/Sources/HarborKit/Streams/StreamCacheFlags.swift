import Foundation

/// Whether an addon says a debrid service already holds a source. Each addon writes it its own way, so this
/// reads the marks of Torrentio, Comet, MediaFusion, StreamFusion, Jackettio, AIOStreams and ElfHosted.
enum StreamCacheFlags {
    private static func rx(_ p: String, _ f: String = "i") -> JSRegex { JSRegex(p, f) }

    private static let rdCache = rx(#"\[RD[+\#u{26A1}]\]"#)
    private static let tbCache = rx(#"\[TB[+\#u{26A1}]\]"#)
    private static let adCache = rx(#"\[AD[+\#u{26A1}]\]"#)
    private static let pmCache = rx(#"\[PM[+\#u{26A1}]\]"#)
    private static let dlCache = rx(#"\[DL[+\#u{26A1}]\]"#)
    private static let rdUncached = rx(#"\[RD(?:[\s\-]?download|\#u{2B07}\#u{FE0F}?|\#u{23F3})\]"#)
    private static let tbUncached = rx(#"\[TB(?:[\s\-]?download|\#u{2B07}\#u{FE0F}?|\#u{23F3})\]"#)
    private static let adUncached = rx(#"\[AD(?:[\s\-]?download|\#u{2B07}\#u{FE0F}?|\#u{23F3})\]"#)
    private static let pmUncached = rx(#"\[PM(?:[\s\-]?download|\#u{2B07}\#u{FE0F}?|\#u{23F3})\]"#)
    private static let dlUncached = rx(#"\[DL(?:[\s\-]?download|\#u{2B07}\#u{FE0F}?|\#u{23F3})\]"#)
    private static let jackettioBare = rx(#"\[(RD|TB|AD|PM|DL|OC|ED|Putio)\]\s+(?:Jackettio|jackettio)\b"#)
    private static let streamfusionCached = rx(#"^\#u{26A1}instant"#, "im")
    private static let streamfusionService = rx(#"^\#u{26A1}instant\s*\n([^\n]+)"#, "im")
    private static let streamfusionUncachedService = rx(#"^\#u{2B07}\#u{FE0F}?download\s*\n([^\n]+)"#, "im")
    private static let aioTorboxCached = rx(#"\(Instant\b"#)
    private static let aioPrismCached = rx(#"\#u{26A1}\s*Ready\b"#)
    private static let aioPrismUncached = rx(#"\#u{274C}\s*Not\s+Ready\b"#)
    private static let aioGDriveCached = rx(#"\#u{1F3AB}"#, "u")
    private static let aioGDriveUncached = rx(#"\#u{1F39F}\#u{FE0F}?"#, "u")
    private static let aioGenericCached = rx(#"[\#u{1F680}\#u{1F329}\#u{1F4EB}]|\bcached\b"#, "iu")
    private static let aioGenericUncached = rx(#"\#u{2601}\#u{FE0F}?|\bUNCACHED\b"#, "iu")
    private static let mediafusionService =
        "RD|TB|TRB|AD|PM|DL|OC|ED|ST|DBD|DB|PKP|PP|SDR|SAB|NZB|DAV|EN|NNTP|QB-WD|Putio|Offcloud|EasyDebrid"
    private static let mediafusionCached = rx("\\b(?:" + mediafusionService + #")\s*[+\#u{26A1}\#u{2705}]"#, "iu")
    private static let mediafusionUncached = rx(
        "\\b(?:" + mediafusionService + #")\s*[\#u{23F3}\#u{2B07}\#u{1F53B}\#u{274C}]"#, "iu")
    private static let services =
        #"(real[\s\-_]?debrid|realdebrid|rd|torbox|tb|all[\s\-_]?debrid|alldebrid|ad|premiumize|pm|debrid[\s\-_]?link|debridlink|dl)"#
    private static let serviceCached = rx(
        #"(?:\#u{26A1}\#u{FE0F}?|\#u{2705})\s*(?:cached(?:\s+on)?|instant(?:\s+on)?|ready(?:\s+on)?)?\s*"# + services)
    private static let serviceUncached = rx(
        #"(?:\#u{23F3}|\#u{2B07}\#u{FE0F}?|\#u{1F53B}|\#u{274C})\s*(?:need[\s_-]?cache|need[\s_-]?to[\s_-]?cache|download(?:\s+via)?|not\s+ready|uncached(?:\s+on)?)?\s*"#
            + services)

    private static let cometBinge = rx(#"^comet\|([a-z\-]+)\|"#)
    private static let elfCache = rx(#"\belf[\s\-_]?cache\b|cached\s+on\s+elfhosted"#)
    private static let invisibles = rx(#"[\u200B-\u200D\u2060\uFEFF]"#, "")
    private static let variationSelector = rx(#"\uFE0F"#, "")

    private static let cometServices: [String: DebridSlug] = [
        "realdebrid": .rd, "real-debrid": .rd, "rd": .rd, "torbox": .tb, "tb": .tb, "alldebrid": .ad, "ad": .ad,
        "premiumize": .pm, "pm": .pm, "debridlink": .dl, "debrid-link": .dl, "dl": .dl,
    ]

    private static func stripInvisibles(_ u: [UInt16]) -> [UInt16] {
        // Most text has none of them.
        guard u.contains(where: { $0 >= 0x200B }) else { return u }
        return StreamParser.replaceAll(variationSelector, StreamParser.replaceAll(invisibles, u, with: []), with: [])
    }

    static func parse(_ rawText: JSHaystack, bingeGroup: String?, addonName: String?, url: String?) -> [DebridSlug: Bool] {
        let stripped = stripInvisibles(rawText.units)
        let text = stripped == rawText.units ? rawText : JSHaystack(units: stripped)
        var out: [DebridSlug: Bool] = [:]
        var denied = Set<DebridSlug>()
        func markUncached(_ s: DebridSlug) {
            denied.insert(s)
            out[s] = false
        }

        if rdUncached.test(text) { markUncached(.rd) }
        if tbUncached.test(text) { markUncached(.tb) }
        if adUncached.test(text) { markUncached(.ad) }
        if pmUncached.test(text) { markUncached(.pm) }
        if dlUncached.test(text) { markUncached(.dl) }
        if let m = jackettioBare.firstMatch(text), let slug = serviceSlug(text.string(m.range(1)!)) { markUncached(slug) }
        if let m = streamfusionUncachedService.firstMatch(text), let slug = serviceSlug(JS.trim(text.string(m.range(1)!))) {
            markUncached(slug)
        }
        if let m = serviceUncached.firstMatch(text), let slug = serviceSlug(text.string(m.range(1)!)) { markUncached(slug) }
        let isAio = addonName.map { !$0.isEmpty && aioName.test($0) } ?? false
        if aioPrismUncached.test(text) || aioGDriveUncached.test(text) || mediafusionUncached.test(text)
            || (isAio && aioGenericUncached.test(text))
        {
            if let slug = templateSlug(text, bingeGroup, addonName) { markUncached(slug) }
        }

        if rdCache.test(text), !denied.contains(.rd) { out[.rd] = true }
        if tbCache.test(text), !denied.contains(.tb) { out[.tb] = true }
        if adCache.test(text), !denied.contains(.ad) { out[.ad] = true }
        if pmCache.test(text), !denied.contains(.pm) { out[.pm] = true }
        if dlCache.test(text), !denied.contains(.dl) { out[.dl] = true }

        if let m = streamfusionService.firstMatch(text), let slug = serviceSlug(JS.trim(text.string(m.range(1)!))),
            !denied.contains(slug)
        {
            out[slug] = true
        }
        if let m = serviceCached.firstMatch(text), let slug = serviceSlug(text.string(m.range(1)!)), !denied.contains(slug) {
            out[slug] = true
        }

        let templateCached =
            aioPrismCached.test(text) || aioTorboxCached.test(text) || aioGDriveCached.test(text)
            || streamfusionCached.test(text) || mediafusionCached.test(text) || (isAio && aioGenericCached.test(text))
        if templateCached, let slug = templateSlug(text, bingeGroup, addonName), !denied.contains(slug), out[slug] != true {
            out[slug] = true
        }

        if let url, !url.isEmpty, let addonName, !addonName.isEmpty {
            if let slug = addonNameSlug(addonName), !denied.contains(slug), out[slug] != true {
                if httpUrl.test(url), debridUrl.test(url) || isDebridAwareAddon(addonName) { out[slug] = true }
            }
        }

        let isElfHosted = (url.map { !$0.isEmpty && elfName.test($0) } ?? false) || (addonName.map { !$0.isEmpty && elfName.test($0) } ?? false)
        if isElfHosted, elfCache.test(text) {
            let fromBinge = bingeGroup.flatMap { $0.isEmpty ? nil : cometService($0) }
            for slug in fromBinge.map({ [$0] }) ?? DebridSlug.allCases { out[slug] = true }
        }
        return out
    }

    private static let aioName = rx(#"aiostreams"#)
    private static let elfName = rx(#"elfhosted"#)
    private static let httpUrl = rx(#"^https?:\/\/"#)
    private static let debridUrl = rx(
        #"(?:realdebrid|real-debrid|torbox|alldebrid|premiumize|debridlink|debrid-link|elfhosted)"#)
    private static let debridAware = rx(
        #"(?:mediafusion|comet|torrentio|aiostreams|knightcrawler|jackettio|streamfusion|easynews)"#)

    private static func templateSlug(_ text: JSHaystack, _ bingeGroup: String?, _ addonName: String?) -> DebridSlug? {
        if let b = bingeGroup, !b.isEmpty, let s = cometService(b) { return s }
        return mediafusionAbbrevSlug(text) ?? addonNameSlug(addonName)
    }

    private static let abbrevs: [(JSRegex, DebridSlug)] = [
        (rx(#"\bTRB\b"#), .tb), (rx(#"\bTorBox\b"#), .tb), (rx(#"\bTB\b(?!\w)"#), .tb),
        (rx(#"\bReal[\s\-]?Debrid\b"#), .rd), (rx(#"\bRD\b(?!\w)"#), .rd),
        (rx(#"\bAllDebrid\b"#), .ad), (rx(#"\bAD\b(?!\w)"#), .ad),
        (rx(#"\bPremiumize\b"#), .pm), (rx(#"\bPM\b(?!\w)"#), .pm),
        (rx(#"\bDebrid[\s\-]?Link\b"#), .dl), (rx(#"\bDL\b(?!\w)"#), .dl),
    ]

    private static func mediafusionAbbrevSlug(_ text: JSHaystack) -> DebridSlug? {
        for (r, s) in abbrevs where r.test(text) { return s }
        return nil
    }

    private static let nameSlugs: [(JSRegex, DebridSlug)] = [
        (JSRegex(#"torbox|trb"#), .tb), (JSRegex(#"real[\s\-]?debrid|\brd\b"#), .rd),
        (JSRegex(#"all[\s\-]?debrid|\bad\b"#), .ad), (JSRegex(#"premiumize|\bpm\b"#), .pm),
        (JSRegex(#"debrid[\s\-]?link|\bdl\b"#), .dl),
    ]

    private static func addonNameSlug(_ name: String?) -> DebridSlug? {
        guard let name, !name.isEmpty else { return nil }
        let lower = JSHaystack(units: JS.lowercased(Array(name.utf16)))
        for (r, s) in nameSlugs where r.test(lower) { return s }
        return nil
    }

    private static func isDebridAwareAddon(_ name: String) -> Bool { debridAware.test(name) }

    private static func cometService(_ bingeGroup: String) -> DebridSlug? {
        let h = JSHaystack(bingeGroup)
        guard let m = cometBinge.firstMatch(h) else { return nil }
        return cometServices[h.string(m.range(1)!).lowercased()]
    }

    private static let separators = JSRegex(#"[\s\-]+"#)

    private static func serviceSlug(_ s: String) -> DebridSlug? {
        let lowered = JS.lowercased(Array(s.utf16))
        let n = String(decoding: StreamParser.replaceAll(separators, lowered, with: []), as: UTF16.self)
        switch n {
        case "realdebrid", "rd": return .rd
        case "torbox", "tb": return .tb
        case "alldebrid", "ad": return .ad
        case "premiumize", "pm": return .pm
        case "debridlink", "dl": return .dl
        default: return nil
        }
    }
}
