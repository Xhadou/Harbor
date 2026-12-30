import HarborKit
import SwiftUI

// What the sign-in page asks and says, the same on the Mac and the phone. How it looks is each app's own.

/// Which step of the page is up, and what the keyboard is in.
enum GatePage: Hashable {
    case ask(GateDesk.Place), checking, code(String), key(KeyDesk.At)
}

extension GateDesk {
    func page(_ keys: KeyDesk) -> GatePage {
        switch step {
        case .form: .ask(place)
        case .checking: .checking
        case .code(let code): .code(code)
        case .key: .key(keys.at)
        }
    }

    /// How far in `page` is: a smaller one than before is a way back.
    func depth(_ page: GatePage) -> Int {
        switch page {
        case .ask: trail.count
        case .checking: 20
        case .code: 21
        case .key(let at): at == .ask ? 22 : 23
        }
    }

    /// The steps there are, and which one this is. The recovery key at the end counts as one too.
    var dots: (count: Int, at: Int?) {
        let asks = form.asks, count = asks.count + (form == .signIn ? 0 : 1)
        return switch step {
        case .form: (count, asks.firstIndex(of: ask))
        case .code: (count, count - 1)
        case .checking, .key: (count, nil)
        }
    }
}

extension GateDesk.Place {
    /// The question.
    var title: String {
        switch (form, ask) {
        case (.create, .name): tr("Choose a username")
        case (_, .name): tr("What's your username?")
        case (_, .key): tr("What's your recovery key?")
        case (.signIn, .password): tr("What's your password?")
        case (.create, .password): tr("Choose a password")
        case (.reset, .password): tr("Choose a new password")
        case (_, .again): tr("Enter it again")
        case (_, .agree): tr("One last thing")
        }
    }

    /// The line under it, where a form begins.
    var text: String? {
        guard ask == .name else { return nil }
        return switch form {
        case .signIn: tr("Sign in to pick up where you left off.")
        case .create: tr("Keep your settings and profiles in sync across your devices.")
        case .reset: tr("Enter your username and the recovery key you saved. We'll set a new password and sign you in.")
        }
    }
}

extension RecoveryKeyBlocks {
    init(typed: String) {
        self.init()
        _ = paste(typed)
    }

    /// As it stands in its field.
    var shown: String { blocks.filter { !$0.isEmpty }.joined(separator: "-") }

    /// What `new` becomes in its field: put into its blocks while it grows. Taking a letter off leaves the rest alone.
    static func tidy(_ old: String, _ new: String) -> String {
        new.count > old.count && (new.hasPrefix(old) || new.count > old.count + 1) ? Self(typed: new).shown : new
    }
}

/// What making an account agrees to: the names go in as links, wherever the language puts them (account-terms.tsx).
@MainActor func accountTerms(link font: Font? = nil) -> AttributedString {
    var out = AttributedString(tr("By creating an account you agree to the {terms} and the {privacy}.", ["terms": "{terms}", "privacy": "{privacy}"]))
    for (mark, name, page) in [("{terms}", tr("Terms of Use"), HarborPages.terms), ("{privacy}", tr("Privacy Policy"), HarborPages.privacy)] {
        guard let at = out.range(of: mark) else { continue }
        var link = AttributedString(name)
        link.link = URL(string: page)
        link.underlineStyle = .single
        link.font = font
        out.replaceSubrange(at, with: link)
    }
    return out
}
