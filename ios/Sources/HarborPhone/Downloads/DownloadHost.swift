import Foundation
import HarborKit
import SwiftUI

/// What the downloads leave to the app they run in, as the phone does it (HarborUI/Downloads/DownloadHost.swift on the
/// Mac): each file is the profile's that saved it, all lie in a folder of the app's own, and the system fetches them.
@MainActor @Observable
final class DownloadHost {
    @ObservationIgnored private unowned let extras: Extras
    @ObservationIgnored private let place: DownloadPlace
    @ObservationIgnored let phone: PhoneFetcher
    @ObservationIgnored fileprivate let net: DownloadNet
    @ObservationIgnored fileprivate var following: Task<Void, Never>?

    init(extras: Extras, place: DownloadPlace = .own, fetcher: PhoneFetcher = .shared, net: DownloadNet = .shared) {
        self.extras = extras; self.place = place; phone = fetcher; self.net = net
        mobile = Self.mayUseMobileData(extras.app.store)
        fetcher.silent = { [weak self] in self?.silent = $0 }
    }

    /// Those whose source doesn't answer.
    fileprivate(set) var silent: Set<String> = []

    /// Many addons give links and no torrents.
    static let savesLinks = true
    let isShared = false
    /// Nothing is saved for a child, nor shown to one.
    var owner: String? { extras.app.active.flatMap { $0.kid ? nil : $0.syncId } }
    var folder: URL { place.folder }
    let folderPerTitle = false

    var fetcher: (any FetchesFiles)? { phone }
    var running: (any FetchesFiles)? { phone }
    /// One that nobody here stopped goes on by itself, at the next chance.
    let stopped = DownloadItem.Status.downloading

    // MARK: Asking a source

    /// Asked with its owner's addons and services, so only while that profile is on, and once there is a connection.
    func mayAsk(_ d: DownloadItem) async throws -> Bool {
        while net.way == .none {
            guard extras.downloads[d.id]?.status == .downloading, !extras.downloads.resting else { return false }
            try await Task.sleep(for: .milliseconds(300))
        }
        guard let owner, d.owner == owner else { return false }
        if let a = d.source.url, FetchTrouble.isInPieces(a) { throw FetchTrouble.pieces }
        if let size = d.source.size, !fits(Int64(size), besides: d.id) { throw FetchTrouble.noRoom }
        return true
    }

    func fits(_ bytes: Int64, besides id: String? = nil) -> Bool {
        DownloadRoom.holds(bytes, free: DownloadRoom.free(), coming: extras.downloads.all.filter { $0.id != id }.reduce(0) { $0 + DownloadRoom.rest($1) })
    }

    /// Why a source can't be saved, before anything is asked for it.
    func refuses(_ s: ParsedStream) -> String? {
        let from = DownloadSource(s.stream)
        if let a = from.url, FetchTrouble.isInPieces(a) { return FetchTrouble.pieces.words }
        if from.url == nil, from.infoHash == nil { return FetchTrouble.noFilm.words }
        // A torrent's size can be that of a whole season.
        if let size = from.size ?? (from.infoHash == nil ? s.size.map { Double($0) } : nil), !fits(Int64(size)) { return FetchTrouble.noRoom.words }
        return nil
    }

    let renews = true
    /// Links are given for a while. A service is asked for a new one by the torrent, an addon for its whole list, and what is the same file in it is taken.
    func renewed(_ d: DownloadItem) async throws -> (source: DownloadSource, headers: [String: String]?)? {
        let numbers = d.season.flatMap { s in d.episode.map { EpisodeHint(season: s, episode: $0) } }
        if TorrentSource(d.source.stream) != nil {
            await extras.debrids.current().forget(StreamParser.parse(d.source.stream), episode: numbers)
            return (d.source, nil)
        }
        let video = d.season.flatMap { s in d.episode.map { Video(id: d.videoId, title: d.episodeName, season: s, episode: $0) } }
        let all = await extras.app.sources(SourcesRequest(title: TitleRef(d), videoId: d.videoId, episode: video), again: true)
        guard let same = Self.same(d.source, in: all.map { $0.parsed.stream }) else { return nil }
        let headers = StreamSetup.headers(of: same)
        return (DownloadSource(same), headers.isEmpty ? nil : headers)
    }

    /// The same file of the same addon: by its name, its size, or what its address ends in.
    nonisolated static func same(_ s: DownloadSource, in all: [AddonStream]) -> AddonStream? {
        let of = all.filter { $0.addonName == s.addon && $0.url != nil }.map { ($0, DownloadSource($0)) }
        func end(_ a: String?) -> String? { a.flatMap { URL(string: $0)?.lastPathComponent }.flatMap { $0.count > 1 ? $0 : nil } }
        return (of.first { $0.1.filename != nil && $0.1.filename == s.filename && ($0.1.size == nil || s.size == nil || $0.1.size == s.size) }
            ?? of.first { $0.1.size != nil && $0.1.size == s.size }
            ?? of.first { $0.1.filename == nil && end($0.1.url) != nil && end($0.1.url) == end(s.url) })?.0
    }

    func words(_ error: any Error) -> String {
        switch error {
        case let e as FetchTrouble: e.words
        case is AddressGone: FetchTrouble.noFilm.words
        case let e as OpenFailure: tr(PickTrouble.key(e.code))
        case let e as ServerError: e.text
        case let e as DebridCenter.Said: e.words
        case let e as DownloadCenter.Trouble: e.localizedDescription
        // What the system says of itself can hold an address.
        default: (error is URLError ? FetchTrouble.network : .disk).words
        }
    }

    func show(_ p: DownloadProgress?) {}
    /// The list couldn't be read yet: nothing is written over it.
    @ObservationIgnored private(set) var shut = false
    /// `now`: what was saved since, while it couldn't be.
    func kept(besides now: [DownloadItem] = []) -> [DownloadItem] {
        do {
            let all = try place.kept(besides: now)
            shut = false
            lost = place.left(besides: all + now)
            return all
        } catch { shut = true; return [] }
    }
    func keep(_ all: [DownloadItem]) { if !shut { place.keep(all) } }

    /// Files of a list that made no sense. Whose they were nobody knows, so only whoever the account belongs to sees their names.
    private var lost: [LeftFile] = []
    var left: [LeftFile] { extras.app.active.map { $0.isPrimary && !$0.kid } == true ? lost : [] }
    func delete(_ f: LeftFile) async throws {
        guard left.contains(f) else { return }
        defer { lost = place.left(besides: extras.downloads.all) }
        // As it is now: a download may stand for some of it since the list was read.
        for file in place.left(besides: extras.downloads.all).first(where: { $0.name == f.name })?.files ?? [] { try await phone.delete(file, playing: nil, inUse: [], expected: nil) }
        place.forgetAside(besides: extras.downloads.all)
    }

    /// Counts what was asked for, for the tap that is felt.
    fileprivate(set) var asked = 0

    // MARK: Mobile data

    nonisolated private static let mobileKey = "downloadsOnMobileData"
    nonisolated static func mayUseMobileData(_ s: any Store = DefaultsStore()) -> Bool { s.string(mobileKey) == "true" }
    fileprivate(set) var mobile: Bool
    fileprivate func allow(mobile on: Bool) {
        mobile = on
        extras.app.store.set(String(on), for: Self.mobileKey)
        phone.allow(mobile: on)
    }
}

extension DownloadCenter {
    /// Files with no more to them than a name (`LeftFile`).
    var left: [LeftFile] { host.left }
    func delete(_ f: LeftFile) { Task { do { try await host.delete(f) } catch { complain(error) } } }

    /// What the profile's downloads take up here.
    var bytes: Int64 { DownloadsList(items).bytes + left.reduce(0) { $0 + $1.bytes } }

    /// Whether films are saved over the mobile network as well, for this page and Settings'.
    var usesMobileData: Bool {
        get { host.mobile }
        set { if newValue != host.mobile { host.allow(mobile: newValue) } }
    }

    /// Its source took the question and says nothing.
    func isSilent(_ d: DownloadItem) -> Bool { d.status == .downloading && host.silent.contains(d.id) }

    /// Why what is under way doesn't come for now.
    var waits: DownloadNet.Wait? { DownloadNet.wait(host.net.way, mobile: usesMobileData) }

    /// Felt under the finger that asked for it.
    var asked: Int { host.asked }
    func feel() { host.asked += 1 }

    func complain(_ error: any Error) { desk.tell(tr("Downloads"), host.words(error)) }

    /// Does it to several, and says what of it didn't work.
    func run(_ act: Act, on items: [DownloadItem]) {
        Task { if let said = await each(items.map(\.id), act).message { desk.tell(tr("Downloads"), said) } }
    }

    // MARK: Whose they are

    private struct Standing: Equatable, Sendable { var signedIn: Bool, who: String?, roster: Set<String> }

    /// The list, once the phone lets it be read.
    func readAgain() {
        let late = host.kept(besides: all)
        if !host.shut { take(late) }
    }

    /// Goes on with what was under way, rests while nobody is signed in, and drops what belonged to a profile that is gone.
    func follow(_ app: AppModel) {
        host.phone.allow(mobile: host.mobile)
        host.following?.cancel()
        host.following = Task { [weak self, weak app] in
            while let self, host.shut { try? await Task.sleep(for: .seconds(1)); guard !Task.isCancelled else { return }; readAgain() }
            var stopping: Task<Void, Never>?
            for await now in Observations({ app.map { Standing(signedIn: $0.phase != .signIn, who: $0.active?.syncId, roster: Set($0.profiles.map(\.syncId))) } }) {
                guard let self, let now else { return }
                // Truly nobody: the app isn't made before the keychain can be read (`Running`).
                guard now.signedIn else { stopping = Task { await stopAll(); await host.phone.stopAll() }; continue }
                await stopping?.value
                stopping = nil
                resting = false
                if !now.roster.isEmpty { await forget(Set(all.compactMap(\.owner)).subtracting(now.roster)) }
                for d in all where d.status == .downloading && !isRunning(d.id) { begin(d.id) }
            }
        }
    }

    /// Before another account's things take their place.
    func leave() async {
        host.following?.cancel()
        await stopAll()
    }
}

extension AppModel {
    /// Saves a source; else why it can't be.
    func save(_ s: ScoredStream, for r: SourcesRequest) -> String? {
        let center = extras.downloads
        if let why = center.host.refuses(s.parsed) { return why }
        let stuck = center.items.filter { $0.titleId == r.title.id && $0.videoId == r.videoId && ($0.status == .error || center.isSilent($0)) }
        guard let id = center.add(r.title, video: r.episode, videoId: r.videoId, source: s.parsed) else { return FetchTrouble.noFilm.words }
        // The new source is in the old one's place.
        for d in stuck where d.id != id { Task { try? await center.delete(d.id) } }
        center.feel()
        say(tr("Added to downloads"), "arrow.down")
        return nil
    }
}
