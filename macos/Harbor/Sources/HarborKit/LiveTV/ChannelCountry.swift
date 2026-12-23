import Foundation

public struct ChannelCountry: Sendable, Hashable, Identifiable {
    public var code: String
    public var name: String
    public var short: String
    public var id: String { code }

    init(_ code: String) { self.code = code; name = CountryWords.names[code] ?? code; short = CountryWords.shorts[code] ?? code }

    /// Its flag as an emoji; nil for what is a region.
    public var flag: String? {
        guard code.utf8.count == 2 else { return nil }
        return String(String.UnicodeScalarView(code.unicodeScalars.compactMap { Unicode.Scalar($0.value - 65 + 0x1F1E6) }))
    }

    private static let separator = JSRegex(#"[|/:►▶▷»>[\]{}()]+"#)
    private static let leading = JSRegex(#"^[\s|/:►▶▷»>\-–—]+"#)
    private static let firstWord = JSRegex(#"^(\S+)\s+(.+)$"#)

    private static func lookup(_ s: String) -> String? {
        let k = String(String.UnicodeScalarView(s.uppercased().unicodeScalars.filter { ($0.value >= 0x41 && $0.value <= 0x5A) || ($0.value >= 0x30 && $0.value <= 0x39) }))
        return CountryWords.codes[k]
    }

    private static func flagCode(_ s: String) -> String? {
        let letters = s.unicodeScalars.prefix(4).compactMap { (0x1F1E6...0x1F1FF).contains($0.value) ? Character(Unicode.Scalar($0.value - 0x1F1E6 + 65)!) : nil }
        return letters.count >= 2 ? CountryWords.codes[String(letters.prefix(2))] : nil
    }

    private static func firstWord(of s: String) -> String { JS.trim(s).split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "" }

    /// The country a group names at its start: "UK | Sports", "🇫🇷 Cinéma" (country-detect.ts).
    public static func of(group: String?) -> ChannelCountry? {
        guard let group = group.given else { return nil }
        if let c = flagCode(group) { return ChannelCountry(c) }
        let h = JSHaystack(group)
        var from = 0, head: String?
        for m in separator.allMatches(h) {
            if head == nil { head = JS.trim(h.string(from..<m.start)).given }
            from = m.end
        }
        head = head ?? JS.trim(h.string(from..<h.count)).given
        let candidates = (head.map { [$0, firstWord(of: $0)] } ?? []) + [firstWord(of: group)]
        return candidates.lazy.compactMap(lookup).first.map(ChannelCountry.init)
    }

    public static func of(_ ch: LiveChannel) -> ChannelCountry? { of(group: ch.group) ?? ofAttribute(ch) }

    private static func ofAttribute(_ ch: LiveChannel) -> ChannelCountry? {
        ch.attrs["tvg-country"].given.flatMap { v in
            lookup(String(v.prefix { !";, \t\n".contains($0) }))
        }.map(ChannelCountry.init)
    }

    /// "UK | Sports" as "Sports".
    public static func strippingPrefix(_ group: String) -> String {
        let h = JSHaystack(group), whole = JS.trim(group)
        if let m = separator.firstMatch(h) {
            let head = h.string(0..<m.start)
            if lookup(head) != nil || flagCode(head) != nil {
                return JS.trim(leading.replacingFirst(in: h.string((m.start + 1)..<h.count), with: "")).given ?? whole
            }
        }
        let t = JSHaystack(whole)
        if let m = firstWord.firstMatch(t), lookup(t.string(m.range(1)!)) != nil { return JS.trim(t.string(m.range(2)!)) }
        return whole
    }

    /// The channels of each country, and the countries with the most first.
    public static func index(_ channels: [LiveChannel]) -> (channels: [String: [LiveChannel]], countries: [(country: ChannelCountry, count: Int)]) {
        var groups: [String: ChannelCountry?] = [:]
        var by: [String: [LiveChannel]] = [:]
        var order: [ChannelCountry] = []
        for ch in channels {
            let g = ch.group ?? ""
            let named: ChannelCountry?
            if let known = groups[g] { named = known } else { named = of(group: ch.group); groups[g] = named }
            guard let c = named ?? ofAttribute(ch) else { continue }
            if by[c.code] == nil { order.append(c) }
            by[c.code, default: []].append(ch)
        }
        return (by, order.map { ($0, by[$0.code]!.count) }.stableSorted { $0.1 > $1.1 })
    }
}

private enum CountryWords {
    static let codes: [String: String] = {
        var out: [String: String] = [:]
        for part in spellings.split(whereSeparator: \.isWhitespace) {
            let kv = part.split(separator: "=")
            for a in kv[1].split(separator: ",") { out[String(a)] = String(kv[0]) }
        }
        return out
    }()
    static let names: [String: String] = [
        "US": "United States", "GB": "United Kingdom", "CA": "Canada", "AU": "Australia", "IE": "Ireland", "NZ": "New Zealand", "FR": "France",
        "DE": "Germany", "ES": "Spain", "IT": "Italy", "PT": "Portugal", "NL": "Netherlands", "BE": "Belgium", "CH": "Switzerland", "AT": "Austria",
        "SE": "Sweden", "NO": "Norway", "DK": "Denmark", "FI": "Finland", "PL": "Poland", "CZ": "Czechia", "SK": "Slovakia", "HU": "Hungary",
        "RO": "Romania", "BG": "Bulgaria", "GR": "Greece", "TR": "Turkey", "RU": "Russia", "UA": "Ukraine", "RS": "Serbia", "HR": "Croatia", "BR": "Brazil",
        "MX": "Mexico", "AR": "Argentina", "CO": "Colombia", "CL": "Chile", "PE": "Peru", "VE": "Venezuela", "IN": "India", "PK": "Pakistan",
        "BD": "Bangladesh", "PH": "Philippines", "ID": "Indonesia", "MY": "Malaysia", "TH": "Thailand", "VN": "Vietnam", "CN": "China", "JP": "Japan",
        "KR": "South Korea", "SA": "Saudi Arabia", "AE": "UAE", "EG": "Egypt", "MA": "Morocco", "IL": "Israel", "ZA": "South Africa", "NG": "Nigeria",
        "DZ": "Algeria", "LATINO": "Latino", "EXYU": "Ex-Yugoslavia", "ARABIC": "Arabic", "NORDIC": "Nordic", "AFRICA": "Africa",
    ]
    static let shorts = ["GB": "UK", "LATINO": "LAT", "EXYU": "YU", "ARABIC": "ARB", "NORDIC": "NOR", "AFRICA": "AFR"]
    /// Each country's code, then every way playlists write it.
    static let spellings = """
        US=US,USA,UNITEDSTATES,AMERICA,AMERICAN GB=UK,GB,UNITEDKINGDOM,ENGLAND,BRITAIN,BRITISH CA=CA,CAN,CANADA,CANADIAN AU=AU,AUS,AUSTRALIA
        IE=IE,IRELAND,IRISH NZ=NZ,NEWZEALAND FR=FR,FRA,FRANCE,FRENCH DE=DE,GER,DEU,GERMANY,GERMAN,DEUTSCHLAND ES=ES,ESP,SPAIN,SPANISH,ESPANA
        IT=IT,ITA,ITALY,ITALIAN,ITALIA PT=PT,POR,PORTUGAL,PORTUGUESE NL=NL,NED,NETHERLANDS,DUTCH,HOLLAND BE=BE,BELGIUM,BELGIE,BELGIQUE
        CH=CH,SWISS,SWITZERLAND AT=AT,AUSTRIA,OSTERREICH SE=SE,SWE,SWEDEN,SWEDISH NO=NO,NOR,NORWAY,NORWEGIAN DK=DK,DEN,DENMARK,DANISH FI=FI,FIN,FINLAND
        PL=PL,POL,POLAND,POLISH,POLSKA CZ=CZ,CZECH,CESKO SK=SK,SLOVAKIA HU=HU,HUN,HUNGARY RO=RO,ROM,ROMANIA,ROMANIAN BG=BG,BULGARIA
        GR=GR,GRE,GREECE,GREEK,HELLAS TR=TR,TUR,TURKEY,TURKISH,TURKIYE RU=RU,RUS,RUSSIA,RUSSIAN UA=UA,UKR,UKRAINE RS=RS,SERBIA,SRBIJA HR=HR,CROATIA,HRVATSKA
        BR=BR,BRA,BRAZIL,BRASIL,BRAZILIAN MX=MX,MEX,MEXICO,MEXICAN AR=ARG,ARGENTINA CO=CO,COL,COLOMBIA CL=CL,CHILE PE=PE,PERU VE=VE,VENEZUELA
        IN=IN,IND,INDIA,INDIAN,HINDI PK=PK,PAK,PAKISTAN BD=BD,BANGLADESH,BANGLA PH=PH,PHIL,PHILIPPINES,FILIPINO ID=ID,INDONESIA MY=MY,MALAYSIA TH=TH,THAILAND
        VN=VN,VIETNAM CN=CN,CHINA,CHINESE JP=JP,JAPAN,JAPANESE KR=KR,KOREA,KOREAN,SOUTHKOREA SA=SA,KSA,SAUDI,SAUDIARABIA AE=AE,UAE,EMIRATES,DUBAI EG=EG,EGYPT
        DZ=DZ,ALGERIA,ALGERIE,ALGERIAN MA=MA,MOROCCO,MAROC IL=IL,ISRAEL ZA=ZA,SOUTHAFRICA NG=NG,NIGERIA LATINO=LATINO,LATIN,LATAM
        EXYU=EXYU,YU,YUGO,YUGOSLAVIA,BALKAN,BALKANS ARABIC=AR,ARABIC,ARAB,ARABIA NORDIC=NORDIC,SCANDINAVIA,SCANDINAVIAN AFRICA=AFRICA,AFRICAN
        """
}
