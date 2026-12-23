import Foundation
@testable import HarborKit
import Testing

/// Answers by a piece of the address, and keeps what was asked.
private final class Answers: HTTPClient {
    let asked = Locked<[HTTPRequest]>([])
    let answer: @Sendable (HTTPRequest) -> HTTPResponse
    init(_ answer: @escaping @Sendable (HTTPRequest) -> HTTPResponse) { self.answer = answer }
    func send(_ request: HTTPRequest) async throws -> HTTPResponse { asked.withLock { $0.append(request) }; return answer(request) }
}

@Suite struct AiSearchTests {
    private func said(_ text: String) -> HTTPResponse { HTTPResponse(200, JSON.object(["choices": [["message": ["content": .string(text)]]]]).serialized) }

    @Test func readsAnswersHoweverTheyAreWrapped() {
        let list = #"[{"title":"Heat","year":1995,"type":"movie"},{"title":"heat"},{"title":" "},{"title":"Seinfeld","type":"show","season":5,"episode":2,"episodeTitle":"The [Puffy] Shirt"}]"#
        for text in [list, "Sure! Here:\n```json\n\(list)\n```\nEnjoy [these].", #"{"results": \#(list)}"#] {
            let l = AiSearch.read(text)
            #expect(l.map(\.title) == ["Heat", "Seinfeld"])
            #expect(l[0].year == 1995 && l[0].type == "movie" && l[0].episode == nil)
            #expect(l[1].type == nil && l[1].episode == SeasonEpisode(season: 5, episode: 2) && l[1].episodeTitle == "The [Puffy] Shirt")
        }
        #expect(AiSearch.read("I don't know.").isEmpty && AiSearch.read("").isEmpty && AiSearch.read("[{\"title\":").isEmpty)
        #expect(AiSearch.read("[" + (0..<20).map { #"{"title":"T\#($0)"}"# }.joined(separator: ",") + "]").count == 12)
    }

    @Test func choosesWhatIsStored() {
        #expect(AiChoice(settings: nil) == AiChoice(settings: ["aiSearchModel": ""]))
        #expect(AiChoice(settings: nil).model == AiModel.usual && AiChoice(settings: nil).web == nil)
        let moved = AiChoice(settings: ["aiSearchModel": "anthropic/claude-3.5-sonnet", "aiSearchProvider": "openrouter", "aiWebSearch": true, "aiWebSource": "keenable"])
        #expect(moved.model == "anthropic/claude-sonnet-5" && moved.web == .keenable)
        #expect(AiChoice(settings: ["aiSearchModel": "llama-3.1-8b-instant"]).service == .groq)
        #expect(AiChoice(settings: ["aiSearchProvider": "groq"]).model == AiModel.groq[0].id)
        #expect(moved.model(at: .openRouter) == "anthropic/claude-sonnet-5" && moved.model(at: .groq) == AiModel.groq[0].id)
        #expect(AiModel.of("mistralai/something:free").maker == .mistral && AiModel.of("nobody/x").maker == .openai)
    }

    @Test func asksTheServiceWithTheKeyInItsHeaderOnly() async throws {
        let http = Answers { _ in said("[]") }
        let search = AiSearch(http: http, catalogue: http)
        _ = try await search.ask("a heist", AiChoice(settings: nil), "secret-key", "the web")
        _ = try await search.ask("a heist", AiChoice(settings: ["aiSearchModel": "anthropic/claude-sonnet-5"]), "secret-key", nil)
        _ = try await search.ask("a heist", AiChoice(settings: ["aiSearchProvider": "groq"]), "secret-key", nil)
        let r = http.asked.withLock { $0 }
        #expect(r.map { URL(string: $0.url)!.host() } == ["openrouter.ai", "openrouter.ai", "api.groq.com"])
        #expect(r.allSatisfy { $0.headers["Authorization"] == "Bearer secret-key" && !$0.url.contains("secret") && !$0.bodyText.contains("secret") })
        let bodies = try r.map { try JSON(parsing: $0.bodyText) }
        #expect(bodies[0]["temperature"] != nil && bodies[0]["response_format"] == nil)
        #expect(bodies[1]["temperature"] == nil && bodies[1]["response_format"]?["type"]?.string == "json_schema")
        #expect(bodies[0]["messages"]?.array?.first?["content"]?.string?.hasSuffix("the web") == true)
        #expect(r[2].headers["HTTP-Referer"] == nil)
    }

    @Test func findsAnEpisodeAmongThoseThereAre() async throws {
        let http = Answers { _ in said("Probably [{\"season\":2,\"episode\":1},{\"season\":9,\"episode\":9},{\"season\":2,\"episode\":1},{\"season\":1,\"episode\":1}].") }
        let search = AiSearch(http: http, catalogue: http), choice = AiChoice(settings: nil)
        func video(_ s: Int, _ e: Int, _ name: String, _ plot: String?) -> Video { var v = Video(id: "x:\(s):\(e)", season: s, episode: e); v.name = name; v.overview = plot; return v }
        let all = [video(0, 1, "Special", nil), video(1, 1, "Pilot", "A teacher learns bad news."), video(2, 1, "Seven Thirty-Seven", nil)]
        #expect(try await search.episodes("the desert one", of: "Breaking Bad", among: all, choice: choice, key: "k") == [SeasonEpisode(season: 2, episode: 1), SeasonEpisode(season: 1, episode: 1)])
        let asked = try JSON(parsing: http.asked.withLock { $0[0].bodyText })["messages"]?.array?.last?["content"]?.string ?? ""
        #expect(asked.contains("s1e1: Pilot - A teacher learns bad news.\ns2e1: Seven Thirty-Seven\n") && !asked.contains("Special") && asked.hasSuffix("the desert one"))
        // Too much to say of each: the titles alone.
        let long = (1...200).map { video(1, $0, "E\($0)", String(repeating: "word ", count: 40)) }
        _ = try await search.episodes("q", of: "Long", among: long, choice: choice, key: "k")
        #expect(http.asked.withLock { !$0[1].bodyText.contains("word word") && $0[1].bodyText.contains("s1e200: E200") })
        #expect(try await search.episodes("q", of: "None", among: [], choice: choice, key: "k").isEmpty)
        #expect(http.asked.withLock { $0.count } == 2)
    }

    @Test func rewritesTextsBetweenTheirTags() async {
        let http = Answers { r in r.bodyText.contains("groq-model") ? HTTPResponse(500, "") : said("<r1>Eins\n\nzwei</r1> and <r3>Drei</r3>") }
        let search = AiSearch(http: http, catalogue: http)
        #expect(await search.rewrite(["One\n\ntwo", "Lost", "Three"], "Into German.", choice: AiChoice(settings: nil), key: "k") == ["Eins\n\nzwei", nil, "Drei"])
        #expect(await search.rewrite(["One"], "x", choice: AiChoice(settings: ["aiSearchModel": "groq-model"]), key: "k") == [nil])
    }

    @Test func saysWhatWentWrong() async {
        func why(_ status: Int, _ body: String) async -> AiFailure? {
            let http = Answers { _ in HTTPResponse(status, body) }
            do { _ = try await AiSearch(http: http, catalogue: http).find("x", choice: AiChoice(settings: nil), key: "k"); return nil } catch { return error as? AiFailure }
        }
        #expect(await why(401, #"{"error":{"message":"No auth"}}"#) == AiFailure(.rejected, "No auth"))
        #expect(await why(402, "") == AiFailure(.noCredit))
        #expect(await why(404, "")?.why == .noModel)
        #expect(await why(429, "slow down")?.detail == "slow down")
        #expect(await why(503, "")?.why == .status(503))
        #expect(await why(200, #"{"error":{"code":429,"message":"busy"}}"#)?.why == .busy)
        #expect(await why(200, #"{"choices":[]}"#)?.why == .unusable)
    }

    @Test func keepsOnlyTitlesThatExist() async throws {
        let model = Answers { _ in said(#"[{"title":"Show A","type":"series","season":2,"episode":3,"episodeTitle":"Guess"},{"title":"Made Up"},{"title":"Heat","year":1995,"type":"movie"},{"title":"Heat!","year":1995},{"title":"Leon","year":1994,"type":"movie"}]"#) }
        let cinemeta = Answers { r in
            if r.url.contains("/meta/series/tt9") { return HTTPResponse(200, #"{"meta":{"id":"tt9","type":"series","name":"Show A","videos":[{"id":"tt9:2:3","season":2,"episode":3,"name":"The Real Name"}]}}"#) }
            if r.url.contains("/series/"), r.url.contains("Show%20A") { return HTTPResponse(200, #"{"metas":[{"id":"tt9","type":"series","name":"Show A"}]}"#) }
            if r.url.contains("/movie/"), r.url.contains("Heat") { return HTTPResponse(200, #"{"metas":[{"id":"tt1","type":"movie","name":"Heat","releaseInfo":"1986"},{"id":"tt2","type":"movie","name":"Heat","releaseInfo":"1995"}]}"#) }
            if r.url.contains("/movie/"), r.url.contains("Leon") { return HTTPResponse(200, #"{"metas":[{"id":"tt3","type":"movie","name":"Léon","releaseInfo":"1994"}]}"#) }
            return HTTPResponse(200, #"{"metas":[{"id":"tt5","type":"movie","name":"Something Else"}]}"#)
        }
        let found = try await AiSearch(http: model, catalogue: cinemeta).find("q", choice: AiChoice(settings: nil), key: "k")
        #expect(found.map(\.id) == ["tt9:2:3", "tt2", "tt3"])
        #expect(found[0].episodeTitle == "The Real Name")
    }

    @Test func readsTheWebFirstWhereAsked() async throws {
        let md = """
        ## [An advert](https://duckduckgo.com/y.js?ad=1)
        ## [Heat film](https://duckduckgo.com/l/?uddg=https%3A%2F%2Fen.wikipedia.org%2Fwiki%2FHeat&rut=1)
        ![Image](https://external-content.duckduckgo.com/i.ico)
        [**Heat** is a crime film by Michael Mann](https://en.wikipedia.org/wiki/Heat)
        ## [Short](https://example.org/a)
        """
        #expect(AiSearch.hits(md).map(\.url) == ["https://en.wikipedia.org/wiki/Heat"])
        #expect(AiSearch.hits(md)[0].title == "Heat is a crime film by Michael Mann")
        let http = Answers { r in r.url.contains("duckduckgo") ? HTTPResponse(200, md) : HTTPResponse(200, "# Heat\n![a](b)See [Mann](https://x.org).") }
        let text = await AiSearch(http: http, catalogue: http).context("heat", from: .jina, key: "jk")
        #expect(text == "[1] Heat is a crime film by Michael Mann — https://en.wikipedia.org/wiki/Heat\nHeat\nSee Mann.")
        #expect(http.asked.withLock { $0 }.allSatisfy { $0.headers["Authorization"] == "Bearer jk" })
        let k = Answers { r in r.url.contains("/public") ? HTTPResponse(200, #"{"results":[{"title":"T","url":"https://a.org","snippet":"a\n b"},{"url":"ftp://no"}]}"#) : HTTPResponse(500, "") }
        #expect(await AiSearch(http: k, catalogue: k).context("q", from: .keenable, key: " ") == "[1] T — https://a.org\na b")
        #expect(await AiSearch(http: k, catalogue: k).context("q", from: .keenable, key: "x") == nil)
    }

    @Test func offersOnlyWhatIsStillThere() async {
        let http = Answers { _ in HTTPResponse(200, #"{"data":[{"id":"openai/gpt-4o-mini"},{"id":"other"}]}"#) }
        let s = AiSearch(http: http, catalogue: http)
        #expect(await s.offered(.groq, key: nil) == nil)
        let there = await s.offered(.openRouter, key: "k")
        #expect(AiSearch.kept(AiModel.openRouter, there).map(\.id) == ["openai/gpt-4o-mini"])
        #expect(AiSearch.kept(AiModel.groq, there) == AiModel.groq)
        // OpenRouter's list is open to all: the key stays home.
        #expect(http.asked.withLock { $0 }.allSatisfy { $0.headers.isEmpty })
    }
}
