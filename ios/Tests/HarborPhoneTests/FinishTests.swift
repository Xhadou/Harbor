import Foundation
import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

/// No word the phone shows speaks of a Mac, a window, a click, a menu bar or a beta, in any language.
/// Off the main actor: reading every word takes seconds, and the other tests wait there.
struct FinishTests {
    /// Keys in files the phone compiles that no screen of the phone says.
    private static let unshown = [
        // The phone has no settings for the player's layout.
        "Click toggles mute. Wheel scrolls volume.",
        // The phone has no hotkeys.
        "Pop the video into a small always-on-top window, or restore it.",
        // The Mac's tip under the pointer on a download.
        "click to cancel",
        // The phone's rows for these carry no line under them.
        "Sets streaming availability and the Now Playing release window. Pick a country and Harbor offers to match the interface, metadata, subtitle, and audio languages to it.",
        "Preferred language for anime titles shown on cards, in the picker, and in your Discord presence.",
    ]

    /// In every language.
    private static let everywhere = #"(?<![a-z])(mac|macos|imac|macbook|beta|menu ?bar)(?![a-z])"#
    /// By language; with word boundaries where the script has them.
    private static let forbidden = [
        "en": #"\b(windows?|click(s|ed|ing)?)\b"#,
        "ar": "نافذ|نوافذ|النقر|انقر|بنقرة|نقرة|شريط القوائم|ماك",
        "de": #"fenster|klick|menüleiste"#,
        "es": #"\bventanas?\b|\bcli(c|car|ca)\b|barra de menús?"#,
        "fr": #"fenêtre|\bcli(c|quer|quez|qué)s?\b|barre des menus"#,
        "hi": "विंडो|क्लिक|मेन्यू ?बार|मेनू ?बार|मैक(?![\\u0900-\\u097F])|बीटा",
        "id": #"\bjendela\b|\b(di)?klik|bilah menu"#,
        "it": #"\bfinestr|\bcli(c|ck|ccare|cca)\b|barra dei menu"#,
        "ja": "ウィンドウ|ウインドウ|クリック|メニューバー|ベータ",
        // 창 alone or before a particle: it also opens words such as 창설 (founding).
        "ko": "(?<![가-힣])창(?=$|[^가-힣]|[을이에은으의])|클릭|메뉴 ?(막대|바)|베타|(?<![가-힣])맥(?![락주])",
        "pl": #"\bok(no|na|nie|nem|nach|nami|ien)\b|\bklik|pas(ek|ku) menu"#,
        "pt": #"\bjanelas?\b|\bcli(que|car|ca)\b|barra de menus?"#,
        "ru": #"\bокн(о|а|е|у|ом|ами|ах)?\b|\bокон\b|\bщ[её]лк|\bклик|строк\w* меню"#,
        "tr": #"\bpencere|\btıkla|menü çubu"#,
        "vi": #"cửa sổ|\bnhấp\b|\bclick\b|thanh menu"#,
        "zh": "窗口|视窗|单击|點擊|菜单栏|测试版",
    ]

    /// Foundation's, which looks behind; Swift's own `Regex` doesn't.
    private static func pattern(_ p: String) throws -> NSRegularExpression { try NSRegularExpression(pattern: p, options: .caseInsensitive) }

    private static var repo: URL { (0..<4).reduce(URL(filePath: #filePath)) { u, _ in u.deletingLastPathComponent() } }

    private static func json(_ path: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: repo.appending(path: path))) as? [String: Any])
    }

    /// The code without what only the Mac compiles.
    private static func phones(_ code: String) -> String {
        var keep: [(here: Bool, known: Bool)] = [], out = ""
        for line in code.split(separator: "\n", omittingEmptySubsequences: false) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("#if ") {
                let mac = t == "#if os(macOS)" || t == "#if canImport(AppKit)", ios = t == "#if os(iOS)" || t == "#if canImport(UIKit)"
                keep.append((!mac, mac || ios))
            } else if t == "#else", let last = keep.last {
                if last.known { keep[keep.count - 1].here.toggle() }
            } else if t == "#endif" {
                _ = keep.popLast()
            } else if !t.hasPrefix("//"), keep.allSatisfy(\.here) {
                out += line + "\n"
            }
        }
        return out
    }

    /// Every word the phone's compiled sources can ask for: what stands in tr and trKey, any other literal that is a
    /// key of the tables (asked for by way of a name), and what the bundled lists bring along.
    private static func keys(_ tables: [String: [String: Any]]) throws -> Set<String> {
        let asked = #/\btr(?:Key)?\(\s*"((?:[^"\\]|\\.)*)"/#, literal = #/"((?:[^"\\\n]|\\.)*)"/#
        var found = Set<String>(), files = 0
        for dir in ["HarborPhone", "HarborKit", "PhonePlayer", "HarborEngine"] {
            let root = repo.appending(path: "ios/Sources/\(dir)").resolvingSymlinksInPath()
            for case let f as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) ?? .init()
            where f.pathExtension == "swift" && f.lastPathComponent != "UpdateInstaller.swift" {
                let code = phones(try String(contentsOf: f, encoding: .utf8))
                files += 1
                for m in code.matches(of: asked) { found.insert(unescaped(m.1)) }
                for m in code.matches(of: literal) where tables["de"]?[unescaped(m.1)] != nil { found.insert(unescaped(m.1)) }
            }
        }
        for list in ["lists", "sports"] {
            for case let w as String in try json("macos/Harbor/Lists/\(list).json")["words"] as? [Any] ?? [] where tables["de"]?[w] != nil { found.insert(w) }
        }
        #expect(files > 300 && found.count > 2000)
        return found
    }

    private static func unescaped(_ s: Substring) -> String {
        String(s).replacing(#/\\u\{([0-9a-fA-F]+)\}/#) { m in UInt32(m.1, radix: 16).flatMap(Unicode.Scalar.init).map { String($0) } ?? "" }
            .replacingOccurrences(of: "\\n", with: "\n").replacing(#/\\(["\\])/#) { String($0.1) }
    }

    @Test func noWordOfThePhonesSpeaksOfTheMac() throws {
        let tables = try Dictionary(uniqueKeysWithValues: (["en"] + Self.forbidden.keys.filter { $0 != "en" }).map { ($0, try Self.json("macos/Harbor/Strings/\($0).json")) })
        let keys = try Self.keys(tables), all = try Self.pattern(Self.everywhere)
        // A guide's step that the phone says in its own words is judged by those.
        let said = keys.subtracting(KeyGuide.onPhone.keys)
        var wrong: [String] = [], needless = Set(Self.unshown)
        for (language, pattern) in Self.forbidden {
            let own = try Self.pattern(pattern)
            for key in said {
                for form in ["", "#one", "#few", "#many"] {
                    // English is its own key where the table says nothing.
                    guard let text = tables[language]?[key + form] as? String ?? (form.isEmpty ? key : nil), [all, own].contains(where: { $0.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }) else { continue }
                    if Self.unshown.contains(key) { needless.remove(key) } else { wrong.append("\(language): \(text)") }
                }
            }
        }
        #expect(wrong.sorted() == [])
        #expect(Self.unshown.filter { !keys.contains($0) } == [], "listed, but no longer used")
        #expect(needless.sorted() == [], "listed, but says nothing forbidden")
    }

    @MainActor @Test func theListedRowsHaveNoLineOnThePhone() {
        let lines = SettingsCatalog.pages.flatMap(\.tabs).flatMap(\.sections).flatMap(\.rows).compactMap(\.desc)
        #expect(lines.filter(Self.unshown.contains) == [])
    }

    @Test func thePhonesWordsForAStepStandForAStepThereIs() {
        let steps = [KeyGuide.tmdb, .tvdb].flatMap(\.steps).flatMap { [$0.title, $0.body] }
        #expect(KeyGuide.onPhone.keys.filter { !steps.contains($0) } == [])
    }
}

/// What is written and drawn the same on every phone.
@MainActor
struct PageLookTests {
    @Test func aShowThatGoesOnHasNoLooseDash() {
        #expect(LineWords.years("2026-") == "2026" && LineWords.years("2011–") == "2011" && LineWords.years("2011-2019") == "2011–2019" && LineWords.years("2011") == "2011")
    }

    /// A paragraph style of one's own breaks by words: a long name lost its end without a sign.
    @Test func aLongPageNameEndsInDots() {
        PageNames.lineUp(on: CGSize(width: 375, height: 812))
        let style = UINavigationBar.appearance().largeTitleTextAttributes?[.paragraphStyle] as? NSParagraphStyle
        #expect(style?.lineBreakMode == .byTruncatingTail && style?.firstLineHeadIndent == 4)
    }

    @Test func allTilesNamesAreOfOneSize() {
        let usual = UIFont.preferredFont(forTextStyle: .callout, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize
        let names = ["Action", "Documentary", "Science Fiction"]
        #expect(KindTile.letters(names, wide: 400, .large) == usual && KindTile.letters([], wide: 100, .large) == usual)
        let small = KindTile.letters(names, wide: 103, .large)
        #expect(small < usual && small >= usual * 0.8)
        #expect(("Documentary" as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: small, weight: .semibold)]).width <= 103 - 16)
        // One word too long for any tile doesn't make the others tiny.
        #expect(KindTile.letters(names + ["Donaudampfschifffahrt"], wide: 103, .large) == usual * 0.8)
    }

    /// Where the words on the big picture are taller, the name on it is under the clock sooner.
    @Test func theSoftEdgeComesAsTheNameReachesTheClock() {
        #expect(abs(heroNames(874, .large) - (heroHeight(874) - 330)) < 4)
        #expect(heroNames(874, .accessibility5) < heroNames(874, .large) - 40)
    }

    @Test func aPictureIsFoundInMemoryAtWhateverSizeItIsThere() async throws {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).pngData { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 300, height: 200)) }
        let url = "data:image/png;base64," + png.base64EncodedString()
        #expect(Art.largest(url) == nil)
        _ = await ImageCache.shared.image(url, pixels: 128)
        #expect(Art.largest(url)?.width == 128)
        _ = await ImageCache.shared.image(url, pixels: 256)
        #expect(Art.largest(url)?.width == 256)
    }
}
