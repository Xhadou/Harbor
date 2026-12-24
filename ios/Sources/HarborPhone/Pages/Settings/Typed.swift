import HarborKit
import SafariServices
import SwiftUI

/// One thing to type: a name, a code, a key, a password. `go` answers with what is wrong with it.
struct Ask: Identifiable {
    let id = UUID()
    var title: String
    var text: String?
    var hint: String
    var start = ""
    var secure = false
    /// An empty one is an answer too.
    var blank = false
    var action = tr("common.save")
    var danger = false
    let go: (String) async -> String?
}

private struct AskSheet: View {
    let ask: Ask
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Group { if ask.secure { SecureField(ask.hint, text: $draft).textContentType(.password) } else { TextField(ask.hint, text: $draft) } }
                        .fieldSide().autocorrectionDisabled().submitLabel(.done).focused($typing).onSubmit(send).disabled(busy)
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if let error { Text(error).foregroundStyle(Theme.danger).transition(.opacity) }
                        if let t = ask.text { Foot(t) }
                    }
                }
                if ask.danger { Section { Button(action: send) { HStack { Line(ask.action, danger: true); if busy { ProgressView() } } }.disabled(!ready) } }
            }
            .settingsList().navigationTitle(ask.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() }.disabled(busy) }
                if !ask.danger {
                    ToolbarItem(placement: .confirmationAction) {
                        if busy { ProgressView() } else { Button(role: .confirm, action: send).accessibilityLabel(ask.action).disabled(!ready) }
                    }
                }
            }
        }
        .presentationDetents(ask.danger || (ask.text?.count ?? 0) > 120 ? [.large] : [.medium, .large]).interactiveDismissDisabled(busy)
        .task { draft = ask.start; typing = true }
    }

    private var ready: Bool { ask.blank || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send() {
        guard !busy, ready else { return }
        busy = true
        withAnimation(Motion.quick) { error = nil }
        Task {
            let why = await ask.go(draft)
            busy = false
            if let why { withAnimation(Motion.quick) { error = why }; System.announce(why) } else { dismiss() }
        }
    }
}

extension View {
    func asks(for ask: Binding<Ask?>) -> some View { sheet(item: ask) { AskSheet(ask: $0) } }
    /// A page that has to be read while Harbor waits for its answer: over the app, not in the browser.
    func shows(page: Binding<OpenPage?>) -> some View { sheet(item: page) { page in SafariOnly(url: page.url) { SafariView(page: page.url).ignoresSafeArea() } } }
}

struct OpenPage: Identifiable {
    let url: URL
    var id: String { url.absoluteString }

    /// Nil where a stand-in takes the calls: a test must not open anybody's real page.
    @MainActor init?(_ url: URL?) {
        guard let url, HarborEnvironment.current["HARBOR_DEV_OUTSIDE"]?.isEmpty != false else { return nil }
        self.url = url
    }

    /// A page to sign in on, with nobody signed in there yet: the last one may have been another profile.
    @MainActor static func signIn(_ url: URL?, forgets: @MainActor () async -> Void = SignInPages.forget) async -> OpenPage? {
        await forgets()
        return OpenPage(url)
    }
}

/// The pages of others shown over the app keep who signed in there, for the whole app.
@MainActor
enum SignInPages {
    static func forget() async {
        #if !targetEnvironment(simulator)
        await SFSafariViewController.DataStore.default.clearWebsiteData()
        #endif
    }
}

/// Safari over the app, on a phone only. In the simulator SafariViewService crashes as it comes, also for the clearing
/// above, and says so over whatever the Mac is showing: there the address stands for the page.
struct SafariOnly<Page: View>: View {
    let url: URL
    @ViewBuilder let page: Page
    var body: some View {
        #if targetEnvironment(simulator)
        Text(verbatim: url.absoluteString).font(.footnote).padding(24)
        #else
        page
        #endif
    }
}

private struct SafariView: UIViewControllerRepresentable {
    let page: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let v = SFSafariViewController(url: page)
        v.preferredControlTintColor = .white
        return v
    }
    func updateUIViewController(_ v: SFSafariViewController, context: Context) {}
}

/// A page only the primary's profile, or one it lets in, may use.
struct Restricted: View {
    let text: String
    @Environment(AppModel.self) private var app
    var body: some View {
        Section { Button { app.switchProfile() } label: { Line(tr("Switch profile")) } } header: { Text(tr("Accessible for primary profile")) } footer: { Foot(text) }
    }
}

/// A page's whole content where the profile may not see it.
struct RestrictedPage: View {
    let title: String
    let text: String
    var body: some View { List { Restricted(text: text) }.settingsList().navigationTitle(title) }
}
