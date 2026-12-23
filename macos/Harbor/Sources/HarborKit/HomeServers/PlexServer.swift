import Foundation

/// Plex (plex.ts).
struct PlexServer: ServerAdapter {
    let http: any HTTPClient
    let token: ServerWay.Token

    private static func headers(_ token: String?) -> [String: String] {
        var h = ["Accept": "application/json", "X-Plex-Product": "Harbor", "X-Plex-Client-Identifier": "harbor", "X-Plex-Version": "1"]
        if let token, !token.isEmpty { h["X-Plex-Token"] = token }
        return h
    }

    private func asking(_ c: ServerConnection) -> [String: String] { Self.headers(token(c)) }
    private func door(_ c: ServerConnection) -> ServerDoor { ServerDoor(origin: c.origin, http: http) }

    func headers(for c: ServerConnection) -> [String: String] { token(c).flatMap { $0.isEmpty ? nil : ["X-Plex-Token": $0] } ?? [:] }

    static func signIn(_ door: ServerDoor, token: String) async throws -> ServerSignIn {
        guard !token.isEmpty else { throw ServerError.status(401) }
        let r = try await door.ask("", headers: headers(token))
        guard let box = r["MediaContainer"], box.object != nil else { throw ServerError.unexpectedAnswer }
        return ServerSignIn(userId: "plex", userName: box["friendlyName"]?.text ?? "Plex", token: token)
    }

    func libraries(_ c: ServerConnection) async throws -> [ServerLibrary] {
        let r = try await door(c).ask("library/sections", headers: asking(c))
        guard let box = r["MediaContainer"] else { throw ServerError.unexpectedAnswer }
        return (box["Directory"]?.array ?? []).compactMap { x in
            guard let id = x["key"]?.text, let type = x["type"]?.string, type == "movie" || type == "show" else { return nil }
            return ServerLibrary(id: id, name: x["title"]?.text ?? "", kind: type == "show" ? .series : .movie)
        }
    }

    private static let detail = "includeGuids=1&includeMedia=1&includeExternalMedia=1"

    /// Films, or shows, then seasons, then episodes: each kind has a list of its own.
    func page(_ c: ServerConnection, _ library: ServerLibrary, cursor: String?) async throws -> ServerPage {
        let stages = library.kind == .series ? [2, 3, 4] : [1]
        let at = (cursor ?? "").split(separator: ":").compactMap { Int($0) }
        let (type, start) = at.count == 2 ? (at[0], at[1]) : (stages[0], 0)
        var h = asking(c)
        h["X-Plex-Container-Start"] = "\(start)"
        h["X-Plex-Container-Size"] = "200"
        let r = try await door(c).ask("library/sections/\(library.id.pathPart)/all?\(Self.detail)&type=\(type)", headers: h)
        let box = r["MediaContainer"], raw = box?["Metadata"]?.array ?? []
        let total = box?["totalSize"]?.looseInt ?? box?["size"]?.looseInt ?? raw.count
        let next: String? = if !raw.isEmpty, start + raw.count < total { "\(type):\(start + raw.count)" }
            else if let i = stages.firstIndex(of: type), i + 1 < stages.count { "\(stages[i + 1]):0" } else { nil }
        return ServerPage(items: raw.compactMap { Self.item($0, c.id, library) }, cursor: next, processed: min(total, start + raw.count), total: total)
    }

    static func item(_ raw: JSON, _ connection: String, _ library: ServerLibrary, now: Int = nowMs()) -> ServerItem? {
        let kinds: [String: ServerItem.Kind] = ["movie": .movie, "show": .series, "season": .season, "episode": .episode]
        guard let id = raw["ratingKey"]?.text, let kind = raw["type"]?.string.flatMap({ kinds[$0] }) else { return nil }
        let versions = (raw["Media"]?.array ?? []).flatMap { media in (media["Part"]?.array ?? []).compactMap { version(media, $0, of: raw) } }
        var out = ServerItem(id: id, connectionId: connection, libraryId: library.id, kind: kind, title: raw["title"]?.text ?? tr("Untitled"),
                             year: raw["year"]?.looseInt, identity: identity(raw, episode: kind == .episode), versions: versions,
                             parentId: raw[kind == .episode ? "grandparentRatingKey" : "parentRatingKey"]?.text, updatedAt: raw["updatedAt"]?.looseInt.map { $0 * 1000 } ?? now)
        out.libraryName = library.name
        out.posterPath = raw["thumb"]?.string
        if raw["viewOffset"]?.looseInt != nil || (raw["viewCount"]?.looseInt ?? 0) > 0 {
            out.progress = ServerProgress(positionMs: raw["viewOffset"]?.looseInt ?? 0, durationMs: raw["duration"]?.looseInt,
                                          played: (raw["viewCount"]?.looseInt ?? 0) > 0, updatedAt: (raw["lastViewedAt"]?.looseInt ?? 0) * 1000)
        }
        out.addedAt = raw["addedAt"]?.looseInt.map { $0 * 1000 }
        out.genres = raw["Genre"]?.array?.compactMap { $0["tag"]?.string }
        out.rating = raw["audienceRating"]?.looseDouble ?? raw["rating"]?.looseDouble
        out.runtimeMs = raw["duration"]?.looseInt
        return out
    }

    /// An episode goes by its show's ids.
    private static func identity(_ raw: JSON, episode: Bool) -> ServerIdentity {
        let guids = episode && raw["grandparentGuid"]?.string != nil ? [raw["grandparentGuid"]!.string!] : (raw["Guid"]?.array ?? []).compactMap { $0["id"]?.text }
        func pick(_ scheme: String) -> String? { guids.first { $0.hasPrefix("\(scheme)://") }.map { String($0.dropFirst(scheme.count + 3)) }?.nilIfBlank }
        func number(_ scheme: String) -> Int? { pick(scheme).flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil } }
        return ServerIdentity(tmdbId: number("tmdb"), imdbId: pick("imdb"), tvdbId: number("tvdb"),
                              season: episode ? raw["parentIndex"]?.looseInt : nil, episode: episode ? raw["index"]?.looseInt : nil)
    }

    private static func version(_ media: JSON, _ part: JSON, of raw: JSON) -> ServerVersion? {
        guard let key = part["key"]?.text else { return nil }
        let file = part["file"]?.string.flatMap(JellyfinServer.lastPart)
        let range = media["videoDynamicRange"]?.string, profile = media["videoProfile"]?.string
        var v = ServerVersion(id: key)
        v.name = media["title"]?.string ?? file
        v.filename = file
        v.take(EpisodeSpan.parse(file ?? ""))
        v.container = media["container"]?.string ?? part["container"]?.string
        v.videoCodec = media["videoCodec"]?.string
        v.audioCodec = media["audioCodec"]?.string
        v.width = media["width"]?.looseInt
        v.height = media["height"]?.looseInt
        v.videoProfile = profile
        v.hdr = range == "SDR" ? nil : range
        v.dolbyVisionProfile = "\(range ?? "") \(profile ?? "")".contains(/(?i)dolby.?vision|dovi/) ? profile ?? range : nil
        v.audioProfile = media["audioProfile"]?.string
        v.atmos = "\(v.audioProfile ?? "") \(v.audioCodec ?? "")".containsIgnoringCase("atmos")
        v.channels = media["audioChannels"]?.looseInt
        v.resolution = media["videoResolution"]?.text.map { $0 == "4k" ? $0 : "\($0)p" }
        v.bitrateKbps = media["bitrate"]?.looseInt
        v.sizeBytes = part["size"]?.looseInt
        v.edition = media["editionTitle"]?.string ?? raw["editionTitle"]?.string
        v.runtimeMs = media["duration"]?.looseInt ?? raw["duration"]?.looseInt
        v.subtitles = (part["Stream"]?.array ?? []).compactMap { t in
            guard t["streamType"]?.looseInt == 3 || t["type"]?.string == "subtitle", let url = t["key"]?.string else { return nil }
            return ServerSubtitle(id: t["id"]?.text ?? t["index"]?.text ?? url, language: t["languageCode"]?.string ?? t["language"]?.string,
                                  title: t["title"]?.string ?? t["displayTitle"]?.string, url: url, index: t["index"]?.looseInt, codec: t["codec"]?.string)
        }
        return v
    }

    // MARK: Playing

    func playback(_ c: ServerConnection, _ item: ServerItem, version id: String?, quality: ServerQuality, startMs: Int, session: String?) async throws -> ServerPlayback {
        let door = door(c)
        var versions = item.versions
        // Plex's lists leave subtitles out; a title's own page has them.
        if (versions.first { $0.id == id } ?? versions.first)?.subtitles?.isEmpty ?? true,
           let raw = try? await door.ask("library/metadata/\(item.id.pathPart)?\(Self.detail)", headers: asking(c))["MediaContainer"]?["Metadata"]?[0],
           let fresh = Self.item(raw, c.id, ServerLibrary(id: item.libraryId, name: item.libraryName ?? "", kind: .mixed)), !fresh.versions.isEmpty {
            versions = fresh.versions
        }
        guard let v = versions.first(where: { $0.id == id }) ?? versions.first else { throw ServerError.noVersion }
        let subtitles = (v.subtitles ?? []).compactMap { s -> ServerSubtitle? in
            guard let url = s.url.flatMap({ try? door.url($0) }) else { return nil }
            var out = s
            out.url = url
            return out
        }
        var out = ServerPlayback(url: "", headers: headers(for: c), direct: true, versionId: v.id, quality: quality, subtitles: subtitles)
        if v.directPlayable, c.directPlay, quality.fits(v) {
            out.url = try door.url(v.id)
            return out
        }
        guard c.transcodeFallback else { throw ServerError.conversionOff }
        let running = session ?? UUID().uuidString.lowercased()
        let asks = query([
            ("path", "/library/metadata/\(item.id)"), ("mediaIndex", "0"), ("partIndex", "0"), ("protocol", "hls"), ("directPlay", "0"), ("directStream", "0"),
            ("hasMDE", "1"), ("fastSeek", "1"), ("subtitleSize", "100"), ("subtitles", "none"), ("audioBoost", "100"), ("location", "lan"),
            ("session", running), ("offset", "\(max(0, startMs) / 1000)"), ("maxVideoBitrate", "\(quality.limit?.kbps ?? 100_000)"),
            ("videoResolution", "\(quality.limit?.width ?? 3840)x\(quality.limit?.height ?? 2160)"), ("X-Plex-Client-Identifier", "harbor"),
            ("X-Plex-Product", "Harbor"), ("X-Plex-Platform", "Generic"), ("X-Plex-Device", "Harbor"), ("X-Plex-Client-Profile-Name", "Generic"),
            ("X-Plex-Client-Profile-Extra", "add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mpegts&videoCodec=h264&audioCodec=aac&replace=true)"),
            ("X-Plex-Token", token(c) ?? ""),
        ])
        // Asked first: refused later, the film would only fail in the player.
        try await door.ask("video/:/transcode/universal/decision?\(asks)", headers: asking(c))
        out.direct = false
        out.sessionId = running
        out.url = try door.url("video/:/transcode/universal/start.m3u8?\(asks)")
        return out
    }

    func file(_ c: ServerConnection, _ item: ServerItem, version: String) throws -> ServerFile {
        guard item.versions.contains(where: { $0.id == version }) else { throw ServerError.noVersion }
        return ServerFile(url: try door(c).url(version), headers: headers(for: c))
    }

    // MARK: Its own record of what was watched

    func report(_ c: ServerConnection, _ item: ServerItem, positionMs: Int) async throws {
        let id = item.id.pathPart
        try await door(c).ask(":/timeline?ratingKey=\(id)&key=\(id)&state=playing&time=\(positionMs)" + ((item.progress?.durationMs ?? item.runtimeMs).map { "&duration=\($0)" } ?? ""), headers: asking(c))
    }

    func stop(_ c: ServerConnection, _ item: ServerItem, session: String, positionMs: Int) async throws {
        try await door(c).ask("video/:/transcode/universal/stop?session=\(session.pathPart)", headers: asking(c))
    }

    func setWatched(_ c: ServerConnection, _ item: ServerItem, _ on: Bool) async throws {
        try await door(c).ask(":/\(on ? "scrobble" : "unscrobble")?key=\(item.id.pathPart)&identifier=com.plexapp.plugins.library", headers: asking(c))
    }
}
