import HarborKit
import SwiftUI

/// A child's daily limit (`CurfewCount`): once it is used up the film ends, and this stands in place of the tabs and of
/// all that lay over them, until a parent's PIN or the next day.
struct CurfewDoor<Tabs: View>: View {
    let app: AppModel
    let count: CurfewCount
    @ViewBuilder let tabs: Tabs
    private let keeper = FilmKeeper.shared

    var body: some View {
        // The film's page turns the phone back first.
        let kid = count.kid, over = count.over, shut = over && !keeper.pageUp
        ZStack {
            if shut, let kid { CurfewPage(kid: kid) { count.unlock(kid) }.transition(.opacity) } else { tabs.transition(.opacity) }
        }
        .animation(Motion.screen, value: shut)
        // Known before anything is drawn: also when the app is started again.
        .onChange(of: kid.map(Curfew.Limit.init), initial: true) { if let kid { count.begin(kid) } }
        .onChange(of: over && app.playback != nil, initial: true) { _, on in if on { app.timeIsUp() } }
        .onChange(of: shut) { _, on in if on { Task { await Way.shared.closeSheets() } } }
    }
}

/// Counts the seconds of a child's day and ends the film at the limit. `Running` holds it beside the model: no page has
/// to be there or be drawn anew, and the film may be in the small window or only heard, with Harbor out of sight.
@MainActor
final class Curfew {
    struct Limit: Equatable {
        let id: String, minutes: Int?
        init(_ kid: Profile) { id = kid.syncId; minutes = kid.curfewMinutes }
    }

    let count: CurfewCount
    private let work: Task<Void, Never>

    init(_ app: AppModel) {
        let count = CurfewCount(app)
        self.count = count
        work = Task {
            var last: Limit?, going: Task<Void, Never>?
            defer { going?.cancel() }
            for await kid in Observations({ count.kid }) where kid.map(Limit.init) != last {
                last = kid.map(Limit.init)
                going?.cancel()
                going = kid.map { kid in Task { await Self.run(count, kid, app) } }
            }
        }
    }

    deinit { work.cancel() }

    private static func run(_ count: CurfewCount, _ kid: Profile, _ app: AppModel) async {
        count.begin(kid)
        while !Task.isCancelled {
            if count.over, app.playback != nil { app.timeIsUp() }
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            count.tick(kid)
        }
    }
}

extension CurfewCount {
    /// As kept, for one who doesn't count along.
    var isUp: Bool { kid.map(begin); return over }
}

extension AppModel {
    /// The film is kept at its place and ends, on its page or in its window; what was being asked goes too.
    func timeIsUp() {
        System.endTyping()
        desk.question = nil
        if center.asksPin || center.asksParent { cancelSettingsPin() }
        leavePlayer?()
        if playback != nil { closePlayer() }
        staysTillSaved()
    }
}

private struct CurfewPage: View {
    let kid: Profile
    let unlock: () -> Void
    @Environment(AppModel.self) private var app
    @State private var wish: Wish?
    /// What the parent's PIN is asked for.
    private enum Wish { case stay, leave }

    var body: some View {
        let guarded = app.hasParentPin(kid)
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if let wish {
                PinPad(profile: kid, title: tr("Parent PIN"), text: wish == .stay ? tr("Ask a grown-up to enter the parent PIN.") : tr("A parent's PIN is needed to leave the kids profile."),
                       cancel: { set(nil) }) { _ in if wish == .stay { unlock() } else { leave() } }.transition(.opacity)
            } else {
                PadPage {
                    VStack(spacing: 32) {
                        GateHead(title: tr("Time's up!"), text: tr("The ship is sailing away. Thanks for watching with Harbor, it's time to listen to your grown-ups."))
                        if !guarded { Text(tr("Ask a grown-up to switch profiles.")).font(.subheadline).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center) }
                        VStack(spacing: 12) {
                            if guarded { MainButton(tr("Keep watching")) { set(.stay) } }
                            Button(tr("Switch profile")) { if guarded { set(.leave) } else { leave() } }.buttonStyle(QuietWords())
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private func leave() {
        app.center.asksParent = true // asked and answered here
        app.switchProfile()
    }

    private func set(_ to: Wish?) { withAnimation(Motion.quick) { wish = to } }
}
