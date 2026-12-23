import Foundation

/// Jellyfin and Emby speak nearly alike (jellyfin-emby.ts).
struct JellyfinServer: ServerAdapter {
    let http: any HTTPClient
    let emby: Bool
    let token: ServerWay.Token

    private static let fields = "ProviderIds,MediaSources,RunTimeTicks,DateCreated,UserData,ParentId,SeriesId,IndexNumber,ParentIndexNumber,ProductionYear,Path,ImageTags,Genres"

    /// Some Jellyfins refuse a request with Emby's older header, so each gets only its own.
    private static func headers(emby: Bool, token: String?) -> [String: String] {
        let value = #"MediaBrowser Client="Harbor", Device="Harbor", DeviceId="harbor", Version="1""# + (token.map { #", Token="\#($0)""# } ?? "")
        return ["Accept": "application/json", emby ? "X-Emby-Authorization" : "Authorization": value]
    }

    private func asking(_ c: ServerConnection) -> [String: String] { Self.headers(emby: emby, token: token(c)) }
    private func door(_ c: ServerConnection) -> ServerDoor { ServerDoor(origin: c.origin, http: http) }
    private func user(_ c: ServerConnection) -> String { "Users/\(c.userId.pathPart)" }

    /// Without a comma, which mpv takes for the next header.
    func headers(for c: ServerConnection) -> [String: String] {
        guard let t = token(c), !t.isEmpty else { return [:] }
        return emby ? ["X-Emby-Token": t] : ["Authorization": #"MediaBrowser Token="\#(t)""#]
    }

    static func signIn(_ door: ServerDoor, emby: Bool, username: String, password: String) async throws -> ServerSignIn {
        let r = try await door.ask("POST", "Users/AuthenticateByName", headers: headers(emby: emby, token: nil),
                                   body: ["Username": .string(username), "Pw": .string(password)])
        guard let id = r["User"]?["Id"]?.text, let token = r["AccessToken"]?.string else { throw ServerError.unexpectedAnswer }
        return ServerSignIn(userId: id, userName: r["User"]?["Name"]?.text, token: token)
    }

    func libraries(_ c: ServerConnection) async throws -> [ServerLibrary] {
        let r = try await door(c).ask("\(user(c))/Views", headers: asking(c))
        guard let items = r["Items"]?.array else { throw ServerError.unexpectedAnswer }
        return items.compactMap { x in
            guard let id = x["Id"]?.text else { return nil }
            let kind: ServerLibrary.Kind = switch x["CollectionType"]?.string {
            case "movies": .movie
            case "tvshows": .series
            default: .mixed
            }
            return ServerLibrary(id: id, name: x["Name"]?.text ?? "", kind: kind)
        }
    }

    // MARK: What it has

    private static let pageSize = 1000

    private func items(_ c: ServerConnection, _ library: ServerLibrary, from start: Int) async throws -> (raw: [JSON], total: Int) {
        let r = try await door(c).ask("\(user(c))/Items?" + query([
            ("ParentId", library.id), ("Recursive", "true"), ("IncludeItemTypes", "Movie,Series,Season,Episode"),
            // Box sets would otherwise stand in place of their films.
            ("CollapseBoxSetItems", "false"), ("Fields", Self.fields), ("StartIndex", "\(start)"), ("Limit", "\(Self.pageSize)"), ("SortBy", "SortName"),
        ]), headers: asking(c))
        let raw = r["Items"]?.array ?? []
        return (raw, r["TotalRecordCount"]?.looseInt ?? start + raw.count)
    }

    /// One page to learn how many there are, then three more at once.
    func page(_ c: ServerConnection, _ library: ServerLibrary, cursor: String?) async throws -> ServerPage {
        let start = cursor.flatMap(Int.init) ?? 0
        let first = try await items(c, library, from: start)
        var raw = first.raw
        if raw.count == Self.pageSize {
            let rest = (1..<4).map { start + $0 * Self.pageSize }.filter { $0 < first.total }
            let pages = try await withThrowingTaskGroup(of: (Int, [JSON]).self) { group in
                for s in rest { group.addTask { (s, try await items(c, library, from: s).raw) } }
                var out: [Int: [JSON]] = [:]
                for try await (s, list) in group { out[s] = list }
                return out
            }
            for s in rest { raw += pages[s] ?? [] }
        }
        // On by what came: some servers count more than they give.
        let next = start + raw.count
        return ServerPage(items: raw.compactMap { Self.item($0, c.id, library) }, cursor: !raw.isEmpty && next < first.total ? "\(next)" : nil,
                          processed: min(first.total, next), total: first.total)
    }

    func collections(_ c: ServerConnection) async throws -> [ServerCollection] {
        let r = try await door(c).ask("\(user(c))/Items?" + query([
            ("Recursive", "true"), ("IncludeItemTypes", "BoxSet"), ("Fields", "ChildCount,ImageTags"), ("SortBy", "SortName"),
        ]), headers: asking(c))
        return (r["Items"]?.array ?? []).compactMap { x in
            guard let id = x["Id"]?.text else { return nil }
            return ServerCollection(connectionId: c.id, serverId: id, name: x["Name"]?.text ?? "", childCount: x["ChildCount"]?.looseInt, posterPath: Self.poster(x))
        }
    }

    func members(_ c: ServerConnection, of collection: String) async throws -> [String] {
        var ids: [String] = []
        while true {
            let r = try await door(c).ask("\(user(c))/Items?" + query([
                ("ParentId", collection), ("Recursive", "false"), ("IncludeItemTypes", "Movie,Series"), ("CollapseBoxSetItems", "false"),
                ("StartIndex", "\(ids.count)"), ("Limit", "500"),
            ]), headers: asking(c))
            let raw = (r["Items"]?.array ?? []).compactMap { $0["Id"]?.text }
            ids += raw
            if raw.count < 500 { return ids }
        }
    }

    private static func poster(_ raw: JSON) -> String? {
        guard let id = raw["Id"]?.text, let tag = raw["ImageTags"]?["Primary"]?.text else { return nil }
        return "Items/\(id.pathPart)/Images/Primary?tag=\(tag.pathPart)&maxHeight=600&quality=90"
    }

    static func item(_ raw: JSON, _ connection: String, _ library: ServerLibrary, now: Int = nowMs()) -> ServerItem? {
        let kinds: [String: ServerItem.Kind] = ["Movie": .movie, "Series": .series, "Season": .season, "Episode": .episode]
        guard let id = raw["Id"]?.text, let kind = raw["Type"]?.string.flatMap({ kinds[$0] }) else { return nil }
        let ids = raw["ProviderIds"]
        let filename = raw["Path"]?.string.flatMap(lastPart)
        let hint = kind == .episode ? EpisodeSpan.parse(filename ?? raw["Name"]?.text ?? "") : nil
        var identity = ServerIdentity(tmdbId: ids?["Tmdb"]?.looseInt, imdbId: ids?["Imdb"]?.content, tvdbId: ids?["Tvdb"]?.looseInt)
        if kind == .episode {
            identity.season = raw["ParentIndexNumber"]?.looseInt ?? hint?.season
            identity.episode = raw["IndexNumber"]?.looseInt ?? hint?.episode
            identity.episodeEnd = hint?.episodeEnd
        }
        let parent = raw["ParentId"]?.text
        var out = ServerItem(id: id, connectionId: connection, libraryId: library.id, kind: kind, title: raw["Name"]?.text ?? tr("Untitled"),
                             year: raw["ProductionYear"]?.looseInt, identity: identity,
                             versions: (raw["MediaSources"]?.array ?? []).map { version($0, of: raw, id: id, filename: filename) },
                             parentId: kind == .episode ? raw["SeriesId"]?.text ?? parent : parent,
                             updatedAt: raw["DateLastSaved"]?.string.flatMap(ISODate.instantMs) ?? now)
        out.libraryName = library.name
        out.posterPath = poster(raw)
        if let seen = raw["UserData"], seen.object != nil {
            out.progress = ServerProgress(positionMs: ms(seen["PlaybackPositionTicks"]) ?? 0, durationMs: ms(raw["RunTimeTicks"]),
                                          played: seen["Played"]?.looseBool ?? false, updatedAt: seen["LastPlayedDate"]?.string.flatMap(ISODate.instantMs) ?? 0)
        }
        out.addedAt = raw["DateCreated"]?.string.flatMap(ISODate.instantMs)
        out.genres = raw["Genres"]?.array?.compactMap(\.string)
        out.rating = raw["CommunityRating"]?.looseDouble
        out.runtimeMs = ms(raw["RunTimeTicks"])
        return out
    }

    private static func ms(_ ticks: JSON?) -> Int? { ticks?.double.map { Int(($0 / 10_000).rounded()) } }

    private static func version(_ s: JSON, of raw: JSON, id: String, filename: String?) -> ServerVersion {
        let streams = (s["MediaStreams"] ?? raw["MediaStreams"])?.array ?? []
        let video = streams.first { $0["Type"]?.string == "Video" }, audio = streams.first { $0["Type"]?.string == "Audio" }
        let range = video?["VideoRangeType"]?.string ?? video?["VideoRange"]?.string ?? ""
        let file = s["Path"]?.string.flatMap(lastPart) ?? filename
        var v = ServerVersion(id: s["Id"]?.text ?? id)
        v.name = s["Name"]?.text
        v.filename = file
        v.take(EpisodeSpan.parse(file ?? ""))
        v.container = s["Container"]?.string
        v.videoCodec = video?["Codec"]?.string
        v.audioCodec = audio?["Codec"]?.string
        v.width = video?["Width"]?.looseInt
        v.height = video?["Height"]?.looseInt
        v.resolution = resolution(file, height: v.height)
        v.videoProfile = video?["Profile"]?.string
        v.hdr = range.containsIgnoringCase("hdr") ? range : nil
        v.dolbyVisionProfile = range.contains(/(?i)dovi|dolby.?vision/) ? v.videoProfile ?? range : nil
        v.audioProfile = audio?["Profile"]?.string
        v.atmos = "\(audio?["Title"]?.string ?? "") \(v.audioProfile ?? "")".containsIgnoringCase("atmos")
        v.channels = audio?["Channels"]?.looseInt
        v.bitrateKbps = s["Bitrate"]?.double.flatMap { $0 > 0 ? Int(($0 / 1000).rounded()) : nil }
        v.sizeBytes = s["Size"]?.looseInt
        v.edition = raw["EditionName"]?.string ?? s["EditionName"]?.string
        v.runtimeMs = ms(s["RunTimeTicks"])
        v.directPlayable = s["SupportsDirectPlay"]?.looseBool ?? true
        v.subtitles = streams.filter { $0["Type"]?.string == "Subtitle" && $0["IsExternal"]?.looseBool != false }.compactMap { t in
            guard let index = t["Index"]?.looseInt else { return nil }
            return ServerSubtitle(id: "\(index)", language: t["Language"]?.string, title: t["DisplayTitle"]?.string ?? t["Title"]?.string,
                                  url: t["DeliveryUrl"]?.string, index: index, codec: t["Codec"]?.string)
        }
        return v
    }

    /// As the release names it: a 2:1 picture from a 1080p disc is only 960 lines high.
    static func resolution(_ name: String?, height: Int?) -> String? {
        if let name, let m = name.firstMatch(of: /(?i)(?:^|[^0-9a-z])(2160p|1440p|1080p|1080i|720p|576p|480p|360p|240p|4k|8k|uhd)(?:[^0-9a-z]|$)/) {
            let t = m.1.lowercased()
            return t == "4k" || t == "uhd" ? "2160p" : t == "8k" ? "4320p" : t
        }
        return height.flatMap { $0 > 0 ? "\($0)p" : nil }
    }

    static func lastPart(_ path: String) -> String? { path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) }

    // MARK: Playing

    func playback(_ c: ServerConnection, _ item: ServerItem, version id: String?, quality: ServerQuality, startMs: Int, session: String?) async throws -> ServerPlayback {
        let door = door(c)
        var versions = item.versions
        // The list keeps no word of a title's subtitles on some servers: asked for again then.
        if (versions.first { $0.id == id } ?? versions.first)?.subtitles?.isEmpty ?? true,
           let raw = try? await door.ask("\(user(c))/Items/\(item.id.pathPart)?" + query([("Fields", Self.fields)]), headers: asking(c)),
           let fresh = Self.item(raw, c.id, ServerLibrary(id: item.libraryId, name: item.libraryName ?? "", kind: .mixed)), !fresh.versions.isEmpty {
            versions = fresh.versions
        }
        guard let v = versions.first(where: { $0.id == id }) ?? versions.first else { throw ServerError.noVersion }
        let video = "Videos/\(item.id.pathPart)"
        let subtitles = (v.subtitles ?? []).compactMap { s -> ServerSubtitle? in
            var out = s
            guard let url = try? door.url(s.url ?? "\(video)/\(v.id.pathPart)/Subtitles/\(s.index.map(String.init) ?? s.id)/Stream.\((s.codec ?? "srt").pathPart)") else { return nil }
            out.url = url
            return out
        }
        var out = ServerPlayback(url: "", headers: headers(for: c), direct: true, versionId: v.id, quality: quality, subtitles: subtitles)
        if v.directPlayable, c.directPlay, quality.fits(v) {
            out.url = try door.url("\(video)/stream?" + query([("Static", "true"), ("MediaSourceId", v.id)]))
            return out
        }
        guard c.transcodeFallback else { throw ServerError.conversionOff }
        out.direct = false
        let wanted = session ?? UUID().uuidString.lowercased(), ticks = max(0, startMs) * 10_000
        let bits = (quality.limit?.kbps ?? v.bitrateKbps ?? 100_000) * 1000
        // Older servers refuse the profile but still convert for an address that says it all.
        var info: JSON?
        do {
            info = try await door.ask("POST", "Items/\(item.id.pathPart)/PlaybackInfo?" + query([("UserId", c.userId), ("StartTimeTicks", "\(ticks)")]),
                                      headers: asking(c), body: Self.wants(c.userId, v.id, bits: bits, session: wanted))
        } catch ServerError.unreachable { throw ServerError.unreachable } catch {}
        let sources = info?["MediaSources"]?.array ?? []
        let running = info?["PlaySessionId"]?.text ?? wanted
        out.sessionId = running
        let given = (sources.first { $0["Id"]?.text == v.id } ?? sources.first)?["TranscodingUrl"]?.string
        let path = given ?? "\(video)/master.m3u8?" + query([
            ("MediaSourceId", v.id), ("VideoCodec", "h264"), ("AudioCodec", "aac"), ("MaxStreamingBitrate", "\(bits)"),
            ("VideoBitrate", "\(max(1, bits - 192_000))"), ("AudioBitrate", "192000"), ("MaxWidth", "\(quality.limit?.width ?? 3840)"),
            ("MaxHeight", "\(quality.limit?.height ?? 2160)"), ("SegmentContainer", "ts"), ("MinSegments", "1"), ("BreakOnNonKeyFrames", "true"),
            ("PlaySessionId", running), ("StartTimeTicks", "\(ticks)"),
        ])
        out.url = try door.url(path)
        // The parts of a converted film are asked for by addresses of their own, which take the token from this one.
        if let t = token(c), !t.isEmpty, URLComponents(string: out.url)?.queryItems?.contains(where: { $0.name.lowercased() == "api_key" || $0.name == "ApiKey" }) != true {
            out.url += (out.url.contains("?") ? "&" : "?") + query([("api_key", t)])
        }
        return out
    }

    func file(_ c: ServerConnection, _ item: ServerItem, version: String) throws -> ServerFile {
        guard item.versions.contains(where: { $0.id == version }) else { throw ServerError.noVersion }
        return ServerFile(url: try door(c).url("Videos/\(item.id.pathPart)/stream?" + query([("Static", "true"), ("MediaSourceId", version)])), headers: headers(for: c))
    }

    private static func wants(_ user: String, _ version: String, bits: Int, session: String) -> JSON {
        [
            "UserId": .string(user), "MediaSourceId": .string(version), "MaxStreamingBitrate": JSON(bits), "AutoOpenLiveStream": true,
            "EnableDirectPlay": false, "EnableDirectStream": false, "EnableTranscoding": true, "AllowVideoStreamCopy": false, "AllowAudioStreamCopy": false,
            "PlaySessionId": .string(session),
            "DeviceProfile": [
                "Name": "Harbor", "MaxStreamingBitrate": JSON(bits), "MaxStaticBitrate": JSON(bits), "MusicStreamingTranscodingBitrate": 192_000,
                "DirectPlayProfiles": [],
                "TranscodingProfiles": [[
                    "Container": "ts", "Type": "Video", "VideoCodec": "h264", "AudioCodec": "aac", "Protocol": "hls", "Context": "Streaming",
                    "MaxAudioChannels": "8", "MinSegments": 1, "BreakOnNonKeyFrames": true,
                ]],
                "CodecProfiles": [],
                "SubtitleProfiles": [["Format": "srt", "Method": "External"], ["Format": "ass", "Method": "External"], ["Format": "vtt", "Method": "External"]],
            ],
        ]
    }

    // MARK: Its own record of what was watched

    func report(_ c: ServerConnection, _ item: ServerItem, positionMs: Int) async throws {
        try await door(c).ask("POST", "Sessions/Playing/Progress", headers: asking(c),
                              body: ["ItemId": .string(item.id), "PositionTicks": JSON(positionMs * 10_000), "IsPaused": false])
    }

    func stop(_ c: ServerConnection, _ item: ServerItem, session: String, positionMs: Int) async throws {
        try await door(c).ask("POST", "Sessions/Playing/Stopped", headers: asking(c), body: [
            "ItemId": .string(item.id), "MediaSourceId": JSON(item.versions.first?.id), "PlaySessionId": .string(session), "PositionTicks": JSON(positionMs * 10_000),
        ])
    }

    func setWatched(_ c: ServerConnection, _ item: ServerItem, _ on: Bool) async throws {
        try await door(c).ask(on ? "POST" : "DELETE", "\(user(c))/PlayedItems/\(item.id.pathPart)", headers: asking(c))
    }
}
