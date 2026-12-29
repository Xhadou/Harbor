import Foundation

/// The countries a person can say they are in (views/profile/flags.ts).
public enum Countries {
    public static let all = ["US", "CA", "MX", "GB", "IE", "FR", "DE", "ES", "PT", "IT", "NL", "SE", "NO", "FI", "DK", "PL", "UA", "TR", "BR", "AR", "CL", "CO", "JP", "KR", "CN", "IN", "ID", "PH", "AU", "NZ", "ZA", "AE", "SA", "IQ", "EG", "KW", "QA", "BH", "OM", "JO", "LB", "PS", "SY", "YE", "MA", "DZ", "TN", "LY", "SD"]

    /// In the app's own language; what isn't a country's letters stays as it was written.
    public static func name(_ code: String) -> String {
        guard code.count == 2 else { return code }
        return Locale(identifier: Words.current.language).localizedString(forRegionCode: code.uppercased()) ?? code
    }

    public static func flag(_ code: String) -> String? {
        let letters = code.uppercased().unicodeScalars
        guard letters.count == 2, letters.allSatisfy({ (65...90).contains($0.value) }) else { return nil }
        return String(String.UnicodeScalarView(letters.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }))
    }
}
