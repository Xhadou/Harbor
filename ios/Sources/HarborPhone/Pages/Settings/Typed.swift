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
        .presentationBackground(Theme.surface).presentationDetents(ask.danger || (ask.text?.count ?? 0) > 120 ? [.large] : [.medium, .large]).interactiveDismissDisabled(busy)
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
}

/// The way to a page to sign in on. Nobody may be signed in there yet, the last one may have been another profile: it
/// opens once that is forgotten, or not at all.
@MainActor
@Observable
final class SignInDoor {
    var page: OpenPage?
    private(set) var busy = false
    private(set) var failed = false
    @ObservationIgnored private let pages: SignInPages
    @ObservationIgnored private let limit: Duration

    init(_ pages: SignInPages = .shared, limit: Duration = .seconds(5)) { self.pages = pages; self.limit = limit }

    func open(_ url: URL?) async {
        guard !busy, let next = OpenPage(url) else { return }
        withAnimation(Motion.quick) { busy = true; failed = false }
        let forgotten = await pages.forget(within: limit)
        withAnimation(Motion.quick) { busy = false; failed = !forgotten }
        guard forgotten else { return System.announce(why) }
        pages.opens()
        page = next
    }

    var why: String { tr("Something went wrong. Try again.") }
}

/// Who signed in on the pages shown over the app: Safari keeps that in one place for all profiles.
@MainActor
final class SignInPages {
    static let shared = SignInPages()
    private let store: any Store
    private let clears: @MainActor () async -> Void
    private var count = 0
    private static let key = "opened"

    /// The store is the phone's own, whoever is signed in to Harbor.
    init(store: any Store = DefaultsStore(prefix: "safari."), clears: @escaping @MainActor () async -> Void = SignInPages.clear) { self.store = store; self.clears = clears }

    /// Said before a page opens, and known after a new start: Safari is asked to forget only where there is something.
    func opens() { count += 1; store.set("true", for: Self.key) }

    func forget() async {
        guard store.string(Self.key) != nil else { return }
        let before = count
        await clears()
        // A page that opened meanwhile leaves something again.
        if count == before { store.remove(Self.key) }
    }

    /// False where Safari doesn't answer in time.
    func forget(within limit: Duration) async -> Bool {
        let (answers, first) = AsyncStream<Bool>.makeStream()
        Task { await forget(); first.yield(true) }
        let end = Task { try? await Task.sleep(for: limit); first.yield(false) }
        defer { end.cancel() }
        for await done in answers { return done }
        return false
    }

    private static func clear() async {
        #if !targetEnvironment(simulator)
        await SFSafariViewController.DataStore.default.clearWebsiteData()
        #endif
    }
}

/// Safari over the app, on a phone only. In the simulator SafariViewService crashes as it comes, also for the clearing
/// above, and says so over whatever the Mac is showing: there the address stands for the page.
struct SafariOnly<Page: View>: View {
    let url: URL
    var pages = SignInPages.shared
    @ViewBuilder let page: Page
    var body: some View {
        // Again as it goes: one still open while a session ends leaves something after the clearing.
        shown.onAppear { pages.opens() }.onDisappear { pages.opens() }
    }

    @ViewBuilder private var shown: some View {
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
